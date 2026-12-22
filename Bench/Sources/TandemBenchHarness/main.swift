import Foundation
import TandemBench
import TandemLink
import TandemMessages

// TandemBenchHarness: the bench CLI against a real pump, on the same `PumpConnection` the app uses.
//
// SAFETY: experimental software in development; not FDA-cleared. Bench pumps only.
//
// The read commands send reads only. `dismiss` and `clearcheck` send one DismissNotification;
// `userinteraction` sends UserInteraction and `settime` ChangeTimeDate (on a t:slim the BenchWrites trait's
// one extra write); `suspend` and `resume` send SuspendPumping or ResumePumping to a Mobi; `bolus` sends one
// 0.05 U InitiateBolus (an extended one 0.05 U now and 0.05 U later), saline only or to a pump with no
// cartridge. Each write asks for the pump's serial number first, and each is allowed for that one call.
// The link connects to a t:slim X2 or a Mobi and
// identifies which (the harness turns the Mobi on; the library leaves it off). Every request goes through
// the link's gates (the support matrix, careful probing, the identified model's signed-write table), and
// each run writes a transcript: every line printed, plus every packet in both directions (authorization
// frames redacted unless PUMP_RECORD_PAIRING=1).

setbuf(stdout, nil)  // live output when piped to `tee`

let usage = """
    TandemBenchHarness <command>  (no command: serialization self-check, no Bluetooth)

      scan                      list pumps in pairing range, each with its manufacturer data (the pump-type
                                nibble and a Mobi's pairing step)
      api                       the API version and the pump's software versions
      features [all|legacy|N..] the feature sets: main (0), control (2) and Dexcom (4) by default;
                                `all` adds 5, 6, 3 and 1; N reads only those indices; `legacy` also
                                reads PumpFeaturesV1 (always read below API 2.5)
      history [status|anchor|oldest|cap..]
                                the log's oldest and newest SNs, which end of a page startLog names
                                (anchor, oldest), and whether a page of 251-255 is cut at 250 (cap).
                                Default: status anchor oldest
      snapshot [samples] [seconds]
                                the bolus-calculator snapshot byte by byte (bytes 0, 13, 24, 25, 37), and
                                where the CGM reading and its timestamp sit in it; default 1 sample, 300 s
      cgm [minutes]             the home-screen icons (CGM alert, basal, bolus, Control-IQ state), the EGV
                                status and the CGM session, once a minute (0 = once)
      therapy [minutes]         CurrentBasalStatus (byte 8 bit by bit), the temp rate (TempRateStatus on a
                                Mobi, TempRate on a t:slim), both IOB reads and the active profile's values,
                                once a minute (0 = once)
      lastbolus                 LastBolusStatus forms C (0xBA), B and A
      statusreads               InsulinStatus (byte 2, the fill status), HomeScreenMirror, CurrentActiveIdpValues
                                and CurrentBatteryV2, once each, and the reminders, alerts, alarms and CGM
                                alerts showing (the id dismiss takes)
      monitor [--poll S|off] [--battery S] [--minutes M]
                                hold the link (the 24 h hold check, range edge, battery); reads the app's
                                status set every S seconds (default 60), or with `off` only the battery
                                every --battery seconds (default 1800); logs every drop and reconnect
      notices [minutes]         hold the link with no status reads and log every pump notice (bit 19);
                                same as monitor --poll off; default 60 minutes
      dismiss [--chunk 18] <reminder|alert|alarm|cgm> <id>
                                dismiss one pump notification; --chunk re-cuts the control write's
                                packets at that size (the chunk-size check)

    Bench writes and the bench bolus (each checks the pump's serial number before it
                                sends: typed, or PUMP_BENCH_SERIAL if set):
      userinteraction           one UserInteractionRequest (API 3.0 and up), then 60 s of notices;
                                needs PUMP_BENCH_WRITES=1
      settime [--plus5]         set the pump clock to its own time (a no-op), then with --plus5 +5 min and
                                back; reads it back and the history; needs PUMP_BENCH_WRITES=1
      clearcheck <reminder|alert|alarm|cgm> <id 0-63>
                                dismiss one notification, read its bit at 2, 30 and 120 s and the history
      bolus <units|carb|correction|cancel|extended> [--units U] [--carbs G] [--bg MGDL] [--no-cartridge]
                                [--chunk 18]
                                one bolus, 0.05 U; --units up to 1 U for cancel, --drop accepted or
                                --drop before-reply; --bg 20-600: saline only (PUMP_SALINE_ATTESTED=1, on no
                                one), or --no-cartridge (PUMP_NO_CARTRIDGE_ATTESTED=1) for the pump's refusal;
                                at most 12 an hour, logged in ~/.tandemkit-bench/bench-boluses.json
                                (PUMP_BOLUS_LOG)
                                --entries before|after: the BG and carb entries before InitiateBolus (the
                                t:slim order, the default) or once it is answered (Tandem's Mobi app's order)
                                --overlap (cancel only): write the cancel while a CurrentBolusStatus read
                                still waits for its reply, as Mobi does (bench step 15)
                                --once-delivering (cancel only): cancel once the pump reports the bolus
                                delivering (status 1) rather than as soon as it accepts it
                                --before-reply (cancel only, a Mobi): CancelBolus written as soon as
                                InitiateBolus's write is out, before its reply; a plain cancel follows if the
                                bolus is still pending or running
                                --drop sent|accepted|before-reply: the bench drops the link once the
                                InitiateBolus write is out, once the pump accepts it, or on the first packet of
                                its reply (which the link never sees); then reconnects, cancels a bolus above
                                0.05 U that still runs, and follows it
                                --released-id (units only): the permission is released first, then
                                InitiateBolus goes with the released id
      bolus extended [--minutes M] [--bg MGDL] [--cancel-after S] [--entries before|after]
                                0.05 U now and 0.05 U later over M minutes (15-30, Tandem's Mobi app's
                                bounds for 0.05 U; default 15), Tandem's captured form; --cancel-after cancels
                                it S seconds after the pump accepts it; settled by hand (`bolus settle`)
      bolus extended --two-hours [--bg MGDL] [--cancel-after S] [--entries before|after]
                                the two-hour step only: 0.05 U now and 0.2 U later over 120 minutes, 0.25 U
                                in all (0.2 U is the smallest later part Tandem's Mobi app offers for 2 h)
      permission [seconds]      one BolusPermission held for that long (default 120) and released, with no
                                bolus: whether the pump revokes it (notice bit 31), and why
                                (BolusPermissionChangeReason); needs PUMP_BENCH_WRITES=1
      suspend                   a Mobi: one SuspendPumping, with the basal read before and after; needs
                                PUMP_BENCH_WRITES=1 and no bolus active
      resume                    a Mobi: one ResumePumping, the same; needs PUMP_BENCH_WRITES=1 and
                                PUMP_SALINE_ATTESTED=1 (the basal starts again)
      bolus settle [note]       mark the last unsettled bench bolus settled after checking the pump

      --retest                  (any command) forget this pump's recorded result for each command
                                before sending it, so it is probed again

    Environment: PUMP_PAIRING_CODE (required to connect), PUMP_PERIPHERAL_ID, PUMP_SUPPORT_MATRIX
    (default ~/.tandemkit-bench/support-matrix.json), PUMP_TRANSCRIPT_DIR (default
    ~/.tandemkit-bench/transcripts), PUMP_PACKETS=1 (print packets too, not only in the transcript),
    PUMP_RECORD_PAIRING=1 (keep the pairing exchange in the transcript; see the README before sharing it).
    Type a line and Enter during a run to stamp a note into the transcript.
    """

var args = Array(CommandLine.arguments.dropFirst())
let env = ProcessInfo.processInfo.environment
let retestFlag = args.contains("--retest")
args.removeAll { $0 == "--retest" }

func serializationSelfCheck() {
    print("TandemBenchHarness — serialization self-check (no Bluetooth)")
    if let packets = try? Packetize.packetize(ApiVersionRequest(), txId: 0) {
        print("  ApiVersionRequest(txId=0): \(packets.map { Hex.encode($0.build()) })")
    }
}

func fail(_ message: String) -> Never {
    print(message)
    print(usage)
    exit(2)
}

func notificationKind(_ name: String) -> NotificationKind? {
    switch name {
    case "reminder": return .reminder
    case "alert": return .alert
    case "alarm": return .alarm
    case "cgm": return .cgmAlert
    default: return nil
    }
}

/// `--name value` from `rest`, removed from it.
func option(_ name: String, in rest: inout [String]) -> String? {
    guard let i = rest.firstIndex(of: name) else { return nil }
    guard i + 1 < rest.count else { fail("\(name) needs a value") }
    let value = rest[i + 1]
    rest.removeSubrange(i...(i + 1))
    return value
}

func number(_ text: String, _ what: String) -> Double {
    guard let n = Double(text), n >= 0 else { fail("\(what) must be a number, not \(text)") }
    return n
}

func parseJob(_ command: String, _ rest: [String]) -> Job {
    var rest = rest
    switch command {
    case "scan":
        return .scan
    case "api":
        return .api
    case "lastbolus":
        return .lastBolus
    case "statusreads":
        return .statusReads
    case "features":
        var sets: [BenchFeatureSet] = []
        var legacy = false
        for a in rest {
            if a == "all" {
                sets += BenchFeatureSet.defaultOrder + BenchFeatureSet.extraOrder
            } else if a == "legacy" {
                legacy = true
            } else if let n = Int(a), let set = BenchFeatureSet(rawValue: n) {
                sets.append(set)
            } else {
                fail("features: unknown argument \(a)")
            }
        }
        if sets.isEmpty { sets = BenchFeatureSet.defaultOrder }
        var seen = Set<Int>()
        return .features(sets: sets.filter { seen.insert($0.rawValue).inserted }, legacy: legacy)
    case "history":
        let steps = rest.map { a -> HistoryStep in
            guard let step = HistoryStep(rawValue: a) else { fail("history: unknown step \(a)") }
            return step
        }
        return .history(steps.isEmpty ? [.status, .anchor, .oldest] : steps)
    case "snapshot":
        let samples = rest.first.map { Int(number($0, "samples")) } ?? 1
        let interval = rest.count > 1 ? number(rest[1], "seconds") : 300
        return .snapshot(samples: samples, interval: interval)
    case "cgm":
        return .cgm(minutes: rest.first.map { number($0, "minutes") } ?? 0)
    case "therapy":
        return .therapy(minutes: rest.first.map { number($0, "minutes") } ?? 0)
    case "permission":
        let seconds = rest.first.map { number($0, "seconds") } ?? 120
        if !(10...900).contains(seconds) { fail("permission: seconds must be 10 to 900") }
        return .permission(seconds: seconds)
    case "monitor":
        let pollText = option("--poll", in: &rest)
        let poll: Double? = pollText == "off" ? nil : pollText.map { number($0, "--poll") } ?? 60
        let battery = option("--battery", in: &rest).map { number($0, "--battery") } ?? 1800
        let minutes = option("--minutes", in: &rest).map { number($0, "--minutes") }
        if let extra = rest.first { fail("monitor: unknown argument \(extra)") }
        return .monitor(poll: poll, battery: battery, minutes: minutes)
    case "notices":
        return .monitor(poll: nil, battery: 1800, minutes: rest.first.map { number($0, "minutes") } ?? 60)
    case "userinteraction":
        return .userInteraction
    case "suspend", "resume":
        if let extra = rest.first { fail("\(command): unknown argument \(extra)") }
        return .pumping(suspend: command == "suspend")
    case "settime":
        if let extra = rest.first(where: { $0 != "--plus5" }) { fail("settime: unknown argument \(extra)") }
        return .setTime(plusFive: rest.contains("--plus5"))
    case "clearcheck":
        guard rest.count == 2, let k = notificationKind(rest[0]), let id = Int(rest[1]), (0...63).contains(id) else {
            fail("usage: clearcheck <reminder|alert|alarm|cgm> <notification id>")
        }
        return .clearCheck(k, id)
    case "bolus":
        let carbs = option("--carbs", in: &rest).map { Int(number($0, "--carbs")) } ?? 1
        let bg = option("--bg", in: &rest).map { Int(number($0, "--bg")) } ?? 0
        let chunk = option("--chunk", in: &rest).map { Int(number($0, "--chunk")) }
        let unitsText = option("--units", in: &rest)
        let dropText = option("--drop", in: &rest)
        let entriesText = option("--entries", in: &rest)
        let minutesText = option("--minutes", in: &rest)
        let cancelAfterText = option("--cancel-after", in: &rest)
        let switches = [
            "--no-cartridge", "--overlap", "--once-delivering", "--released-id", "--before-reply", "--two-hours"
        ]
        let on = Set(rest.filter { switches.contains($0) })
        rest.removeAll { switches.contains($0) }
        guard rest.count == 1, let kind = BenchBolusKind(rawValue: rest[0]) else {
            fail(
                "usage: bolus <units|carb|correction|cancel|extended> [--units U] [--carbs G] [--bg MGDL]"
                    + " [--no-cartridge] [--chunk 18] [--overlap] [--once-delivering] [--before-reply]"
                    + " [--drop sent|accepted|before-reply] [--entries before|after] [--released-id]"
                    + " [--minutes M] [--two-hours] [--cancel-after S]")
        }
        if let chunk, !(1...40).contains(chunk) { fail("--chunk must be 1 to 40") }
        if !(0...300).contains(carbs) { fail("--carbs must be 0 to 300") }
        // 20-600 is the meter range a t:slim takes on its own screen; outside 40-400 is guess 28's question.
        if bg != 0, !(20...600).contains(bg) { fail("--bg must be 20 to 600") }
        var flags = BenchBolusFlags(kind: kind)
        flags.noCartridge = on.contains("--no-cartridge")
        flags.overlap = on.contains("--overlap")
        flags.onceDelivering = on.contains("--once-delivering")
        flags.releasedId = on.contains("--released-id")
        flags.cancelBeforeReply = on.contains("--before-reply")
        if on.contains("--two-hours") { flags.extendedForm = .twoHours }
        if let unitsText {
            guard let mu = BenchBolusKind.milliunits(forUnits: number(unitsText, "--units")) else {
                fail("--units must be 0.05 to 1 in steps of 0.05")
            }
            flags.milliunits = mu
        }
        if let dropText {
            guard let drop = BenchDrop(rawValue: dropText) else {
                fail("--drop must be sent, accepted or before-reply")
            }
            flags.drop = drop
        }
        if let entriesText {
            guard entriesText == "before" || entriesText == "after" else { fail("--entries must be before or after") }
            flags.entriesAfter = entriesText == "after"
        }
        flags.extendedMinutes = minutesText.map { Int(number($0, "--minutes")) }
        flags.cancelAfterSeconds = cancelAfterText.map { number($0, "--cancel-after") }
        if let why = flags.conflict() { fail(why) }
        return .bolus(kind, BolusOptions(flags: flags, carbs: carbs, bg: bg, chunk: chunk))
    case "dismiss":
        let chunk = option("--chunk", in: &rest).map { Int(number($0, "--chunk")) }
        guard rest.count == 2, let k = notificationKind(rest[0]), let id = Int(rest[1]), (0...63).contains(id) else {
            fail("usage: dismiss [--chunk 18] <reminder|alert|alarm|cgm> <notification id>")
        }
        if let chunk, !(1...40).contains(chunk) { fail("--chunk must be 1 to 40") }
        return .dismiss(k, id, chunk: chunk)
    default:
        fail("unknown command: \(command)")
    }
}

guard let command = args.first else {
    serializationSelfCheck()
    exit(0)
}
if command == "help" || command == "--help" {
    print(usage)
    exit(0)
}

// `bolus settle` needs no pump: it marks the last unsettled bench bolus as checked.
if command == "bolus", args.dropFirst().first == "settle" {
    guard var log = BolusLogFile.load() else { exit(1) }
    let note = args.dropFirst(2).joined(separator: " ")
    guard log.settleLast("settled by hand" + (note.isEmpty ? "" : ": \(note)")), BolusLogFile.save(log) else {
        print("no unsettled bench bolus in \(BolusLogFile.url.path)")
        exit(1)
    }
    print("settled: \(log.entries.last(where: { $0.outcome != nil }).map { "\($0.bolusId) \($0.kind)" } ?? "?")")
    exit(0)
}

let job = parseJob(command, Array(args.dropFirst()))
let transcript = Transcript(command: command, environment: env)

func say(_ line: String) { transcript.line(line) }

say("TandemBenchHarness \(CommandLine.arguments.dropFirst().joined(separator: " "))")
say("support matrix: \(MatrixFile.url.path); transcript: \(transcript.url?.path ?? "none")")

let bench = MainActor.assumeIsolated { BenchSession(job: job) }
MainActor.assumeIsolated {
    bench.retest = retestFlag
    bench.start()
}

// Ctrl-C ends the run with its summary and closes the transcript.
signal(SIGINT, SIG_IGN)
let interrupt = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
interrupt.setEventHandler { MainActor.assumeIsolated { bench.finish(code: 0) } }
interrupt.resume()

// A line typed during a run answers a waiting prompt, or is stamped into the transcript as a note.
Thread.detachNewThread {
    while let line = readLine() {
        let text = line.trimmingCharacters(in: .whitespaces)
        Task { @MainActor in bench.inbox.deliver(text) }
    }
    Task { @MainActor in bench.inbox.close() }
}

RunLoop.main.run()
