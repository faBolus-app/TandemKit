import Foundation
import TandemBench
import TandemLink
import TandemMessages

/// The serial to check a write against: `PUMP_BENCH_SERIAL` if set, otherwise typed at the prompt.
@MainActor
func serialToCheck(_ s: BenchSession, _ prompt: String) async -> String {
    if let preset = BenchSafetyGate.presetSerial(environment: env) {
        say("  serial \(preset) from PUMP_BENCH_SERIAL; checked against the pump this link reached")
        return preset
    }
    return await s.inbox.prompt(prompt)
}

/// Lines typed during a run: a prompt waiting for one takes it; otherwise it's stamped as a NOTE.
@MainActor
final class LineInbox {
    private var waiting: CheckedContinuation<String, Never>?
    /// Standard input ended (a pipe, no terminal): a prompt gets an empty answer, which refuses.
    private var closed = false

    func close() {
        closed = true
        waiting?.resume(returning: "")
        waiting = nil
    }

    func deliver(_ line: String) {
        if let waiting {
            self.waiting = nil
            transcript.line("typed: \(line)")
            waiting.resume(returning: line)
        } else if !line.isEmpty {
            transcript.line("NOTE: \(line)")
        }
    }

    func prompt(_ text: String) async -> String {
        say("? \(text)")
        if closed {
            say("  standard input is closed, so nothing can be typed: refused")
            return ""
        }
        return await withCheckedContinuation { waiting = $0 }
    }
}

/// The bench bolus log, kept next to the support matrix.
enum BolusLogFile {
    static var url: URL {
        if let path = env["PUMP_BOLUS_LOG"], !path.isEmpty { return URL(fileURLWithPath: path) }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
            ".tandemkit-bench/bench-boluses.json")
    }

    /// Nil, said, when there is a log that can't be read: no bolus goes then, and nothing is written over it.
    static func load() -> BenchBolusLog? {
        var data: Data?
        if FileManager.default.fileExists(atPath: url.path) {
            // A file that is there but can't be opened reads as a log that doesn't decode.
            data = (try? Data(contentsOf: url)) ?? Data()
        }
        guard let log = BenchBolusLog.read(data) else {
            // Printed, not said: `bolus settle` has no transcript.
            print(
                "the bench bolus log at \(url.path) can't be read: check the pump's last bolus, then repair the file or "
                    + "move it away")
            return nil
        }
        return log
    }

    /// Fails loudly: a bolus is never sent unless its entry was written first.
    static func save(_ log: BenchBolusLog) -> Bool {
        guard let stored = load() else { return false }
        let log = log.merging(stored)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(log).write(to: url, options: .atomic)
            return true
        } catch {
            say("couldn't write the bench bolus log at \(url.path): \(error)")
            return false
        }
    }
}

// MARK: UserInteraction

@MainActor
func userInteraction(_ s: BenchSession) async {
    guard await s.whenReady() else { return say("RESULT not sent: the link wasn't ready") }
    if let api = s.identity?.apiVersion, api < .v3 {
        return say("RESULT not sent: API \(s.apiText(api)) is below 3.0 (P1 rejected it with an op-77 and a drop)")
    }
    let typed = await serialToCheck(
        s, "type this pump's serial number (the `ready` line above) to send UserInteraction")
    if let why = BenchSafetyGate.writeRefusal(
        environment: env, typed: typed, pumpSerial: s.identity?.unit.map { Int($0.serialNumber) })
    {
        return say("RESULT not sent: \(why)")
    }
    let result = await s.request(
        UserInteractionRequest(), allowing: UserInteractionRequest().operationRisk, deadline: 60)
    if let r = s.reply(result, as: UserInteractionResponse.self) { say("  status \(r.status)") }
    say("  60 s of notices follow")
    await s.pause(60)
    say("RESULT UserInteraction: \(verdictText(result))")
}

// MARK: Pump clock

@MainActor
func setTime(_ s: BenchSession, plusFive: Bool) async {
    guard await s.whenReady() else { return say("RESULT not sent: the link wasn't ready") }
    if let bolus = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self),
        bolus.isActive
    {
        return say("RESULT not sent: a bolus is active on the pump")
    }
    say("  Control-IQ should be off for this run: a clock jump moves its schedule")
    let typed = await serialToCheck(s, "type this pump's serial number to set its clock")
    if let why = BenchSafetyGate.writeRefusal(
        environment: env, typed: typed, pumpSerial: s.identity?.unit.map { Int($0.serialNumber) })
    {
        return say("RESULT not sent: \(why)")
    }
    let before = s.reply(await s.request(HistoryLogStatusRequest()), as: HistoryLogStatusResponse.self)
    // Unverified: that ChangeTimeDate's seconds count from the same epoch, in the same zone, as
    // TimeSinceReset's currentTime. The no-op step checks it: its read-back has to match within seconds.
    say("  unverified: ChangeTimeDate is sent in TimeSinceReset's currentTime units; the no-op step checks that")
    guard let base = s.reply(await s.request(TimeSinceResetRequest()), as: TimeSinceResetResponse.self) else {
        return say("RESULT not sent: no clock read")
    }
    let baseAt = s.link.now
    var results: [String] = []
    // Every target is the one base reading moved on by the time since, so "back" restores the pump's
    // own time whatever the +5 min step did (answered, refused, or applied with a reply the link
    // couldn't trust).
    let steps: [(String, Int)] = plusFive ? [("same time", 0), ("+5 min", 300), ("back", 0)] : [("same time", 0)]
    var moved = false
    var restored = true
    for (label, offset) in steps {
        let target = BenchClock.target(pumpTime: base.currentTime, readAt: baseAt, now: s.link.now, offset: offset)
        let request = ChangeTimeDateRequest(tandemEpochTime: target)
        let result = await s.request(request, "ChangeTimeDate(\(label): \(target))", allowing: request.operationRisk)
        if let r = s.reply(result, as: ChangeTimeDateResponse.self) {
            say("  status \(r.status) accepted \(r.accepted)")
        }
        let after = s.reply(await s.request(TimeSinceResetRequest()), as: TimeSinceResetResponse.self)
        say("  pump time after: \(after.map { String($0.currentTime) } ?? "unread") (asked \(target))")
        results.append("\(label): \(verdictText(result))")
        // A reply whose signature didn't verify (a Mobi's may not) isn't the pump's word that the clock moved:
        // then only the clock read back says it did.
        let readBack = after.map { abs(Int64($0.currentTime) - Int64(target)) <= 10 } ?? false
        let answered: Bool
        if case .reply(let reply) = result {
            answered = !reply.unverifiedSignature || readBack
        } else {
            answered = false
        }
        let sent: Bool
        if case .notSent = result { sent = false } else { sent = true }
        if offset != 0, sent {
            moved = true
            restored = false
        }
        if label == "back", answered { restored = true }
        // Stop after the no-op if it didn't answer; never stop between +5 min and back.
        if label == "same time", !answered { break }
    }
    if moved, !restored {
        say("  !!! the pump clock may still be 5 minutes fast: check it on the pump and set it back by hand")
    }
    if let before, let page = await newHistory(s, since: before.lastSequenceNum) {
        results.append("history records since: \(page)")
    }
    say("RESULT " + results.joined(separator: "; "))
}

// MARK: Remote clearing with a history check

@MainActor
func clearCheck(_ s: BenchSession, kind: NotificationKind, id: Int) async {
    func bitmap() async -> UInt64? {
        switch kind {
        case .alert: return s.reply(await s.request(AlertStatusRequest()), as: AlertStatusResponse.self)?.bitmap
        case .alarm: return s.reply(await s.request(AlarmStatusRequest()), as: AlarmStatusResponse.self)?.bitmap
        case .reminder:
            return s.reply(await s.request(ReminderStatusRequest()), as: ReminderStatusResponse.self)?.bitmap
        case .cgmAlert:
            return s.reply(await s.request(CGMAlertStatusRequest()), as: CGMAlertStatusResponse.self)?.bitmap
        case .malfunction:  // unreachable: the CLI offers no malfunction kind (a Mobi's ack is its own write)
            return s.reply(await s.request(MalfunctionStatusRequest()), as: MalfunctionBitmaskStatusResponse.self)?
                .bitmap
        }
    }
    func has(_ map: UInt64?) -> String { map.map { ($0 >> UInt64(id)) & 1 == 1 ? "set" : "clear" } ?? "unread" }
    let start = await bitmap()
    say("  before: bit \(id) \(has(start))")
    let before = s.reply(await s.request(HistoryLogStatusRequest()), as: HistoryLogStatusResponse.self)
    guard let dismiss = DismissNotificationRequest(kind: kind, notificationId: id) else {
        return say("  RESULT not sent: notification id \(id) doesn't fit")
    }
    let result = await s.request(dismiss, "DismissNotification(\(kind), \(id))", allowing: .benign, deadline: 30)
    if let r = s.reply(result, as: DismissNotificationResponse.self) { say("  dismiss status \(r.status)") }
    var seen: [String] = []
    var waited = 0.0
    for at in [2.0, 30, 120] {
        await s.pause(at - waited)
        waited = at
        let line = "\(Int(at)) s: bit \(id) \(has(await bitmap()))"
        say("  " + line)
        seen.append(line)
    }
    let history = before.map { $0.lastSequenceNum }
    let page = history != nil ? await newHistory(s, since: history!) : nil
    say(
        "RESULT dismiss \(verdictText(result)); before \(has(start)); " + seen.joined(separator: ", ")
            + "; history since: \(page ?? "unread")")
}

// MARK: Bolus

@MainActor
func bolus(_ s: BenchSession, kind: BenchBolusKind, _ o: BolusOptions) async {
    let f = o.flags
    let carbs = o.carbs
    let bg = o.bg
    let noCartridge = o.noCartridge
    let overlap = o.overlap
    let form = f.extendedForm
    let minutes = f.extendedMinutes ?? form.minutes.lowerBound
    let units =
        kind == .extended
        ? String(
            format: "0.05 U now and %.2f U over %d min (%.2f U in all)", Double(form.laterMilliunits) / 1000, minutes,
            Double(form.wholeMilliunits) / 1000)
        : String(format: "%.2f U", Double(o.milliunits) / 1000)
    guard await s.whenReady() else { return say("RESULT not sent: the link wasn't ready") }
    // The early cancel relies on the link writing a cancel while InitiateBolus waits, which only the model's
    // policy does (a Mobi's, as Tandem's Mobi app writes its cancel). On another the cancel would wait its turn.
    if f.cancelBeforeReply, !BenchLinkSetup.configuration().policy(for: s.model).cancelJumpsQueue {
        return say(
            "RESULT not sent: --before-reply needs a pump whose link writes a cancel while a request waits (a Mobi); "
                + "this one's waits its turn")
    }
    guard var log = BolusLogFile.load() else { return say("RESULT not sent: the bolus log can't be read") }
    if let why = log.refusal(now: Date()) { return say("RESULT not sent: \(why)") }
    if kind == .correction, bg <= 0 { return say("RESULT not sent: a correction needs --bg") }
    let reservoir = s.reply(await s.request(InsulinStatusRequest()), as: InsulinStatusResponse.self)
    say("  reservoir: \(reservoir.map { "\($0.currentInsulinAmount) U" } ?? "unread")")
    if let active = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self),
        active.isActive
    {
        return say("RESULT not sent: a bolus is active on the pump")
    }
    say(
        "  \(kind.rawValue): \(units), mask \(kind.mask), \(kind.source)"
            + (o.drop.map { "; the bench drops the link: \($0.rawValue)" } ?? "")
            + (f.releasedId ? "; the permission is released before InitiateBolus" : "")
            + (f.cancelBeforeReply ? "; CancelBolus is written as soon as InitiateBolus's write is out" : "")
            + (noCartridge ? "; no cartridge, so the pump should refuse it" : "; saline only, on no one"))
    let serial = s.identity?.unit.map { Int($0.serialNumber) }
    let typed = await serialToCheck(s, "type this pump's serial number to send one \(units) bench bolus")
    if let why = BenchSafetyGate.bolusRefusal(
        environment: env, typed: typed, pumpSerial: serial, noCartridge: noCartridge,
        reservoirUnits: reservoir?.currentInsulinAmount)
    {
        return say("RESULT not sent: \(why)")
    }
    let history = s.reply(await s.request(HistoryLogStatusRequest()), as: HistoryLogStatusResponse.self)
    let clock = s.reply(await s.request(TimeSinceResetRequest()), as: TimeSinceResetResponse.self)

    let permitResult = await s.request(
        BolusPermissionRequest(), allowing: BolusPermissionRequest().operationRisk, deadline: 60)
    guard let permit = s.reply(permitResult, as: BolusPermissionResponse.self), permit.granted else {
        let why = s.reply(permitResult, as: BolusPermissionResponse.self).map { "nack reason \($0.nackReasonId)" }
        return say("RESULT permission not granted: \(why ?? verdictText(permitResult))")
    }
    // The pump's own bolus id, read as 16 bits, so the release and cancel requests below always build (`!`).
    let id = permit.bolusId
    say("  permission granted, bolus id \(id)")
    if case .reply(let reply) = permitResult, reply.unverifiedSignature {
        say("  ! the grant's signature didn't verify; carrying on, as the bench records whether a Mobi's verify")
    }
    // The permission is ours until the pump takes it with an accepted InitiateBolus, or it's released.
    var held = true
    func release(_ why: String) async {
        guard held else { return }
        held = false
        let r = await s.request(
            BolusPermissionReleaseRequest(bolusID: id)!, allowing: BolusPermissionReleaseRequest().operationRisk)
        say("  released the permission (\(why)): \(verdictText(r))")
    }

    // The entries, with the bytes every pumpX2 capture has (a BG from source REMOTE, 1; the carb entry's third
    // byte 1): the BG first, then the carbs. By default before InitiateBolus, as the app sends them to a t:slim
    // (PumpSession's BolusCommands); with `--entries after`, once InitiateBolus is answered, as Tandem's Mobi
    // app sends them.
    let pumpTime = clock?.pumpTimeSinceReset ?? 0
    let sendsBg = kind == .correction || (kind == .carb || kind == .extended) && bg > 0
    let sendsCarbs = kind == .carb
    func sendEntries() async -> String? {
        if sendsBg {
            // Never a calibration: that would shift the CGM.
            guard
                let entry = RemoteBgEntryRequest(
                    bg: bg, useForCgmCalibration: false, entryTypeId: 0, sourceId: 1,
                    pumpTimeSecondsSinceBoot: pumpTime,
                    bolusId: id)
            else { return "RemoteBgEntry not built: BG \(bg) or bolus id \(id) doesn't fit" }
            let r = await s.request(entry, allowing: .benign)
            if s.reply(r, as: RemoteBgEntryResponse.self)?.status != 0 { return "RemoteBgEntry \(verdictText(r))" }
        }
        if sendsCarbs {
            guard
                let entry = RemoteCarbEntryRequest(
                    carbs: carbs, unknown: 1, pumpTimeSecondsSinceBoot: pumpTime, bolusId: id)
            else { return "RemoteCarbEntry not built: \(carbs) g or bolus id \(id) doesn't fit" }
            let r = await s.request(entry, allowing: .benign)
            if s.reply(r, as: RemoteCarbEntryResponse.self)?.status != 0 { return "RemoteCarbEntry \(verdictText(r))" }
        }
        return nil
    }
    if f.entriesAfter, !sendsBg, !sendsCarbs {
        say("  --entries after, but this bolus has no entry to send (an extended bolus sends a BG entry with --bg)")
    }
    if !f.entriesAfter, sendsBg || sendsCarbs {
        if s.model == .mobi {
            say("  the BG and carb entries go before InitiateBolus (the t:slim order); `--entries after` sends Mobi's")
        }
        if let why = await sendEntries() {
            await release("an entry wasn't accepted")
            return say("RESULT not sent: \(why)")
        }
    }

    // InitiateBolus with a permission already released: the release's own answer has to say it was released,
    // or the permission may still be held and this would be an ordinary bolus that says nothing.
    if f.releasedId {
        let r = await s.request(
            BolusPermissionReleaseRequest(bolusID: id)!, "BolusPermissionRelease (before InitiateBolus)",
            allowing: BolusPermissionReleaseRequest().operationRisk)
        if case .notSent = r {
            await release("the release before InitiateBolus wasn't sent")
            return say("RESULT not sent: the release \(verdictText(r)); InitiateBolus not sent")
        }
        held = false
        guard case .reply(let reply) = r, let released = reply.message as? BolusPermissionReleaseResponse,
            released.status == 0, !reply.unverifiedSignature
        else {
            return say(
                "RESULT not sent: the release \(verdictText(r))"
                    + (s.reply(r, as: BolusPermissionReleaseResponse.self).map { ", status \($0.status)" } ?? "")
                    + ", not a verified status 0, so the permission may still be held; InitiateBolus not sent")
        }
        say("  the pump released permission \(id); InitiateBolus goes with that released id")
    }

    let request: InitiateBolusRequest
    do {
        request = try kind.request(
            bolusId: id, carbs: carbs, bg: bg, milliunits: o.milliunits, extendedMinutes: minutes, extendedForm: form)
    } catch {
        await release("the request couldn't be built")
        return say("RESULT not sent: \(error)")
    }
    // The entry is written before the bolus goes out, so a crash or restart can't send another.
    // The log names the extended form, so a 0.25 U two-hour bolus isn't read as the 0.10 U default.
    let logged = kind == .extended && form != .short ? "\(kind.rawValue) \(form.rawValue)" : kind.rawValue
    log.entries.append(BenchBolusLog.Entry(date: Date(), serial: serial ?? 0, kind: logged, bolusId: id))
    guard BolusLogFile.save(log) else {
        await release("the bolus log couldn't be written")
        return say("RESULT not sent: the bolus log couldn't be written")
    }
    say("  InitiateBolus cargo \(Hex.encode(request.cargo))")
    let sentAt = s.link.now
    let dropsAtSend = s.drops
    if o.drop == .sent { s.transport.dropAfterNextControlWrite = true }
    if o.drop == .beforeReply { s.transport.dropOnReplyToNextControlWrite = true }
    // The early cancel goes the moment InitiateBolus's write is handed to CoreBluetooth; the link writes it
    // while InitiateBolus still waits for its reply.
    var earlyCancel: Task<(RequestResult, Double), Never>?
    var cancelWrittenAt: Double?
    if f.cancelBeforeReply {
        s.transport.onControlWritten = { opCode in
            if opCode == CancelBolusRequest.props.opCode, cancelWrittenAt == nil { cancelWrittenAt = s.link.now }
            guard opCode == InitiateBolusRequest.props.opCode, earlyCancel == nil else { return }
            earlyCancel = Task { @MainActor in
                let r = await s.request(
                    CancelBolusRequest(bolusId: id)!, "CancelBolus (before InitiateBolus's reply)",
                    allowing: CancelBolusRequest().operationRisk)
                return (r, s.link.now)
            }
        }
    }
    let initiate = await s.request(request, "InitiateBolus(\(kind.rawValue))", allowing: .delivery, deadline: 60)
    let initiateAt = s.link.now
    // Never left armed for a later write: a refusal before the write went out leaves them set.
    s.transport.dropAfterNextControlWrite = false
    s.transport.dropOnReplyToNextControlWrite = false
    s.transport.stopWithholding()
    say(String(format: "  reply after %.2f s", initiateAt - sentAt))
    var outcome: String?
    // A `sent` or `before-reply` drop happens once the write is out: the reply then never comes, or came first.
    var dropping = false
    if o.drop == .sent || o.drop == .beforeReply {
        switch initiate {
        case .reply, .unknown: dropping = true
        case .pumpError, .notSent: break
        }
    }
    var releaseReason: String?
    switch initiate {
    case .reply(let reply):
        let r = reply.message as? InitiateBolusResponse
        say("  status \(r?.status ?? -1) id \(r?.bolusId ?? -1) statusType \(r?.statusTypeId ?? -1)")
        if r?.status != 0, reply.unverifiedSignature {
            // Not the pump's word: another app on the pump could have sent it. Neither refused nor accepted,
            // so the permission isn't released and the bolus is followed and settled from the pump's records.
            say(
                "  !!! a refusal whose signature didn't verify: the outcome is unknown until the pump's status settles it"
            )
            held = false
        } else if r?.status != 0 {
            outcome = "refused: status \(r?.status ?? -1)"
            releaseReason = "the pump refused the bolus"
        } else {
            held = false  // the pump took the permission with the bolus
            if o.drop == .accepted {
                s.transport.dropNow()
                dropping = true
            }
        }
    case .pumpError(let e):
        outcome = "op-77 error \(e.errorCodeId)"
        releaseReason = "op-77"
    case .notSent(let why):
        outcome = "not sent: \(why)"
        releaseReason = "not sent"
    case .unknown(let why):
        held = false
        say("  !!! outcome unknown (\(why)): check the pump's status and history before anything else")
    }
    if let earlyCancel {
        let (c, at) = await earlyCancel.value
        s.transport.onControlWritten = nil
        let before = cancelWrittenAt.map { $0 < initiateAt }
        say(
            "  EARLY CANCEL "
                + (before.map {
                    $0
                        ? "written before InitiateBolus was answered"
                        : "written only after InitiateBolus was answered: not an early cancel; run it again"
                } ?? "write not seen"))
        await reportEarlyCancel(s, cancel: c, cancelAt: at, initiateAt: initiateAt, sentAt: sentAt, id: id)
    } else if f.cancelBeforeReply {
        s.transport.onControlWritten = nil
        say("  the early cancel wasn't sent: InitiateBolus's write was never seen")
    }
    // Tandem's Mobi app sends the entries once InitiateBolus is answered, accepted or not. Not after an unknown
    // outcome: the app also sends them after a timeout, but here they would go out on a later connection.
    if f.entriesAfter {
        switch initiate {
        case .reply, .pumpError:
            if s.drops != dropsAtSend {
                say("  the entries weren't sent: the link dropped after InitiateBolus, so they'd go on a later one")
            } else if let why = await sendEntries() {
                say("  after InitiateBolus: \(why) (the bolus is already decided)")
            }
        case .unknown, .notSent:
            say("  the entries weren't sent: InitiateBolus has no answer")
        }
    }
    if let releaseReason { await release(releaseReason) }
    if outcome == nil, kind == .cancel, !f.cancelBeforeReply {
        if o.onceDelivering { await waitUntilDelivering(s, id: id) }
        let drops = s.drops
        if overlap { await holdAStatusRead(s) }
        let c = await s.request(CancelBolusRequest(bolusId: id)!, allowing: CancelBolusRequest().operationRisk)
        if let r = s.reply(c, as: CancelBolusResponse.self) {
            say("  cancel status \(r.statusId) id \(r.bolusId) reason \(r.reasonId)")
        }
        if overlap { await reportOverlap(s, cancel: c, dropsBefore: drops) }
    }
    if dropping {
        // The link can still read as ready for a moment after the cancel; wait until it has seen the drop.
        let until = s.link.now + 10
        while s.drops == dropsAtSend, s.link.now < until { await s.pause(0.25) }
        if s.drops == dropsAtSend { say("  the link didn't drop within 10 s") }
        let back = await s.whenReady(timeout: 180)
        say(back ? "  the link is back after the drop" : "  the link didn't come back within 180 s")
        // A dose above 0.05 U went only because it is stopped: with no screen on a Mobi, the bench does it, and
        // keeps waiting for the link to do it.
        if let drop = o.drop, drop.cancelsOnReconnect, o.milliunits > BenchBolusKind.milliunits {
            var ready = back
            if !ready {
                say(
                    "  !!! bolus \(id) (\(units)) may be running and a Mobi can't stop it from the pump: waiting up to "
                        + "10 more minutes for the link to cancel it")
                ready = await s.whenReady(timeout: 600)
            }
            if ready {
                await cancelIfRunning(s, id: id, why: "after the drop")
            } else {
                say("  !!! the link never came back: bolus \(id) wasn't cancelled; it may deliver all \(units)")
            }
        }
    }
    if kind == .extended, outcome == nil, case .reply(let reply) = initiate,
        (reply.message as? InitiateBolusResponse)?.status == 0
    {
        await followExtended(s, id: id, minutes: minutes, cancelAfter: f.cancelAfterSeconds)
    } else {
        let followFor: Double = o.milliunits > BenchBolusKind.milliunits ? 300 : 120
        if outcome == nil, case .reply = initiate {
            outcome = await follow(s, id: id, limit: followFor)
        } else if outcome == nil, dropping, case .unknown = initiate {
            // Shown, never settled from: an unknown outcome is settled by hand, from the pump's history.
            let seen = await follow(s, id: id, limit: followFor)
            say("  after the drop the pump's status says: \(seen ?? "nothing that settles bolus \(id)")")
        }
    }
    await lastBolus(s)
    if let history, let page = await newHistory(s, since: history.lastSequenceNum) { say("  history since: \(page)") }
    if kind == .extended, outcome == nil || outcome?.hasPrefix("ended") == true {
        // An extended bolus has a now part and a later part, and which history records end it isn't on record
        // for the harness to read: it is settled by hand, once the pump's history shows both parts ended.
        return say(
            "RESULT bolus \(id) extended: outcome not settled; check the pump's history for both parts, then "
                + "`bolus settle`")
    }
    // The pump's own record settles it, as in the app: a bolus cancelled before it starts never shows as
    // active, and LastBolusStatus keeps naming the bolus before it, but its BolusCompleted record is there.
    if outcome == nil, let ended = completedInHistory(s, id: id) {
        say("  settled from the pump's history: \(ended)")
        outcome = ended
    }
    if let outcome {
        _ = log.settleLast(outcome)
        _ = BolusLogFile.save(log)
        say("RESULT bolus \(id) \(kind.rawValue): \(outcome)")
    } else {
        say("RESULT bolus \(id) \(kind.rawValue): outcome not settled; check the pump, then `bolus settle`")
    }
}

/// What the early cancel showed: which reply came first, whether the link held 3 s on, and whether the
/// bolus was still pending or running, in which case a plain cancel goes at once.
@MainActor
func reportEarlyCancel(
    _ s: BenchSession, cancel: RequestResult, cancelAt: Double, initiateAt: Double, sentAt: Double, id: Int
) async {
    let drops = s.drops
    say(
        String(
            format: "  EARLY CANCEL InitiateBolus answered after %.2f s, CancelBolus after %.2f s", initiateAt - sentAt,
            cancelAt - sentAt) + " (the txIds and packets are in the transcript)")
    if let r = s.reply(cancel, as: CancelBolusResponse.self) {
        say("  EARLY CANCEL status \(r.statusId) id \(r.bolusId) reason \(r.reasonId)")
    } else {
        say("  EARLY CANCEL \(verdictText(cancel))")
    }
    await s.pause(3)
    say("  EARLY CANCEL link 3 s on: \(s.drops == drops && s.link.state.phase == .ready ? "held" : "DROPPED")")
    if await s.whenReady(timeout: 60) { await cancelIfRunning(s, id: id, why: "the fallback after the early cancel") }
}

/// Cancels bolus `id` if the pump reports it pending or running.
@MainActor
func cancelIfRunning(_ s: BenchSession, id: Int, why: String) async {
    guard let status = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self)
    else { return say("  !!! the bolus status didn't answer (\(why)): check the pump and cancel by hand if it runs") }
    guard status.isActive, status.bolusId == id else {
        return say("  bolus \(id) isn't pending or running (\(why)): status \(status.statusId) id \(status.bolusId)")
    }
    let c = await s.request(
        CancelBolusRequest(bolusId: id)!, "CancelBolus (\(why))", allowing: CancelBolusRequest().operationRisk)
    if let r = s.reply(c, as: CancelBolusResponse.self) {
        say("  cancel (\(why)) status \(r.statusId) id \(r.bolusId) reason \(r.reasonId)")
    }
}

/// Follows an extended bolus: its now part (CurrentBolusStatus) and its later part (ExtendedBolusStatus),
/// printed when either changes, until the duration and two minutes have passed. With `cancelAfter`, one
/// CancelBolus that many seconds after the pump accepted it, then two more minutes. Nothing here settles it.
@MainActor
func followExtended(_ s: BenchSession, id: Int, minutes: Int, cancelAfter: Double?) async {
    let start = s.link.now
    var end = start + Double(minutes * 60) + 120
    var cancelled = false
    var last = ""
    while s.link.now < end {
        if let after = cancelAfter, !cancelled, s.link.now - start >= after {
            cancelled = true
            let c = await s.request(
                CancelBolusRequest(bolusId: id)!, "CancelBolus (extended, after \(Int(after)) s)",
                allowing: CancelBolusRequest().operationRisk)
            if let r = s.reply(c, as: CancelBolusResponse.self) {
                say("  cancel status \(r.statusId) id \(r.bolusId) reason \(r.reasonId)")
            }
            end = min(end, s.link.now + 120)
        }
        let now = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self)
        let later = s.reply(await s.request(ExtendedBolusStatusRequest()), as: ExtendedBolusStatusResponse.self)
        let line =
            "now part: "
            + (now.map { "status \($0.statusId) id \($0.bolusId) requested \($0.requestedVolume) mU" } ?? "unread")
            + "; later part: "
            + (later.map {
                "status \($0.bolusStatus) id \($0.bolusId) requested \($0.requestedVolume) mU duration \($0.duration) "
                    + "source \($0.bolusSource)"
            } ?? "unread")
        if line != last {
            last = line
            say(String(format: "  %.0f s: ", s.link.now - start) + line)
        }
        // Every 10 s for a short bolus, every 30 s over two hours, so a long one doesn't flood the link; it
        // still wakes in time for the cancel.
        let interval: Double = minutes > 30 ? 30 : 10
        let wait =
            cancelAfter.map { cancelled ? interval : max(1, min(interval, $0 - (s.link.now - start))) } ?? interval
        await s.pause(wait)
    }
}

/// Waits, at most 40 s, for the pump to report bolus `id` delivering (status 1), so a cancel lands after
/// insulin has started to move. The cancel goes either way: a bolus never seen delivering is still stopped.
@MainActor
func waitUntilDelivering(_ s: BenchSession, id: Int) async {
    let start = s.link.now
    while s.link.now - start < 40 {
        if let status = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self) {
            if status.bolusId == id, status.statusId == 1 {
                return say(String(format: "  delivering after %.1f s; cancelling now", s.link.now - start))
            }
            // Right after the accept the pump may not list the bolus yet; after 3 s, not listing it means it ended.
            if !status.isActive, status.bolusId != id, s.link.now - start > 3 {
                return say("  the pump no longer reports bolus \(id); cancelling anyway")
            }
        }
        await s.pause(0.5)
    }
    say("  bolus \(id) wasn't reported delivering within 40 s; cancelling anyway")
}

/// The cancel-overlap check (bench step 15): a CurrentBolusStatus read whose write the transport holds
/// back. The link gives up on it after 2 s and sends the cancel; the held read goes out just before the
/// cancel's write, so the pump has it outstanding when the cancel arrives, as when Mobi writes a cancel.
@MainActor
func holdAStatusRead(_ s: BenchSession) async {
    s.transport.hold.hold(next: .currentStatus)
    _ = await s.request(CurrentBolusStatusRequest(), "CurrentBolusStatus (held back)", deadline: 2)
    if s.transport.hold.heldTxId == nil {
        s.transport.hold.clear()
        say("  OVERLAP not tried: the status read's write wasn't seen; the cancel goes on its own")
    }
}

/// What the pump did with the overlap: whether it answered the held read and the cancel, and kept the link.
@MainActor
func reportOverlap(_ s: BenchSession, cancel: RequestResult, dropsBefore: Int) async {
    // The check ends here whatever happened: a status write still held (the cancel never went out) must
    // not go out ahead of a later control write.
    defer { s.transport.hold.clear() }
    guard let txId = s.transport.hold.heldTxId, let sent = s.transport.heldSentAt else {
        if s.transport.hold.heldTxId != nil {
            say(
                "  OVERLAP not tried: the cancel wasn't written (\(verdictText(cancel))); the held status read is dropped"
            )
        }
        return
    }
    await s.pause(3)
    let dropped = s.drops != dropsBefore
    let replied = s.transport.heldAnswerOpCode == CurrentBolusStatusRequest.props.responseOpCode
    let answered = s.transport.heldAnsweredAt.map {
        String(format: "answered after %.2f s", $0.timeIntervalSince(sent))
            + (replied ? "" : ", but not with its reply (opcode \(s.transport.heldAnswerOpCode ?? 0))")
    }
    say("  OVERLAP held status read (txId \(txId)): \(answered ?? "not answered within 3 s")")
    say("  OVERLAP cancel: \(verdictText(cancel)); link \(dropped ? "DROPPED" : "held")")
    // A cancel reply whose signature didn't verify (a Mobi's may not) isn't proof the pump answered the cancel.
    var verified = false
    if case .reply(let reply) = cancel, reply.message is CancelBolusResponse { verified = !reply.unverifiedSignature }
    if case .reply(let reply) = cancel, reply.unverifiedSignature {
        say("  OVERLAP the cancel's reply didn't verify, so it doesn't count as the pump's answer")
    }
    let passed = replied && verified && !dropped
    say(
        "  OVERLAP "
            + (passed
                ? "PASSED: both answered and the link held (step 2 can be built)"
                : "FAILED: the cancel waits for the request ahead on a t:slim (kept for Mobi)"))
}

/// Follows the bolus every 2 s until the pump no longer reports it, up to `limit` seconds. The outcome is
/// what the pump's status said; nil when it was still active at the end.
@MainActor
func follow(_ s: BenchSession, id: Int, limit: Double = 120) async -> String? {
    var last = -1
    var seen = false
    let start = s.link.now
    let end = start + limit
    while s.link.now < end {
        guard let status = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self)
        else {
            await s.pause(2)
            continue
        }
        if status.statusId != last {
            last = status.statusId
            say(
                "  CurrentBolusStatus: status \(status.statusId) id \(status.bolusId) requested \(status.requestedVolume) mU"
            )
        }
        // Ended only once the pump has shown this bolus: active, or by its id. A status that names
        // neither (the bolus not started yet) isn't an end; after 20 s of that it stays unsettled.
        if status.isActive || status.bolusId == id { seen = true }
        if !status.isActive, seen {
            return "ended (status \(status.statusId)); see LastBolusStatus and history below"
        }
        if !seen, s.link.now - start > 20 {
            say("  the pump never showed bolus \(id) as active; its outcome stays unsettled")
            return nil
        }
        await s.pause(2)
    }
    return nil
}

/// Every history record after `since`, by type, asked top-anchored (pumpX2's capture) and at most 30.
@MainActor
func newHistory(_ s: BenchSession, since: UInt32) async -> String? {
    guard let status = s.reply(await s.request(HistoryLogStatusRequest()), as: HistoryLogStatusResponse.self) else {
        return nil
    }
    let last = status.lastSequenceNum
    guard last > since else { return "none" }
    let count = Int(min(last - since, 30))
    guard let page = await historyPage(s, start: last, count: count) else { return nil }
    var types: [String] = []
    for (_, frame) in s.historyFrames {
        for event in frame.events { types.append("\(type(of: event))") }
    }
    return "\(page.received.count) record(s): " + types.joined(separator: ", ")
}

/// How bolus `id` ended by its BolusCompleted record in the history just read, or nil if it isn't there.
@MainActor
func completedInHistory(_ s: BenchSession, id: Int) -> String? {
    BenchBolusLog.outcomeFromHistory(bolusId: id, events: s.historyFrames.flatMap { $0.frame.events })
}

func verdictText(_ r: RequestResult) -> String {
    switch r {
    case .reply: return "answered"
    case .pumpError(let e): return "op-77 error \(e.errorCodeId)"
    case .notSent(let why): return "not sent (\(why))"
    case .unknown(let why): return "unknown (\(why))"
    }
}

// MARK: Bolus permission, held and released with no bolus

/// Guess 37: does the pump take back a granted permission (notice bit 31), when it lapses or when its own
/// bolus screen opens? This sends BolusPermission and BolusPermissionRelease and nothing else: no carb or
/// BG entry and no InitiateBolus, so nothing can be delivered, whatever is in the cartridge.
@MainActor
func permission(_ s: BenchSession, seconds: Double) async {
    guard await s.whenReady() else { return say("RESULT not sent: the link wasn't ready") }
    if let active = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self),
        active.isActive
    {
        return say("RESULT not sent: a bolus is active on the pump")
    }
    say("  one BolusPermission, held \(Int(seconds)) s, then released; no bolus is sent")
    let typed = await serialToCheck(s, "type this pump's serial number to ask for a bolus permission")
    if let why = BenchSafetyGate.writeRefusal(
        environment: env, typed: typed, pumpSerial: s.identity?.unit.map { Int($0.serialNumber) })
    {
        return say("RESULT not sent: \(why)")
    }
    var revokedAt: Double?
    var reasonPending = false
    let start = s.link.now
    s.noticeHandler = { raw in
        guard raw & (1 << 31) != 0 else { return }
        reasonPending = true
        if revokedAt == nil { revokedAt = s.link.now }
    }
    defer { s.noticeHandler = nil }
    let permitResult = await s.request(
        BolusPermissionRequest(), allowing: BolusPermissionRequest().operationRisk, deadline: 60)
    if case .unknown = permitResult {
        return say(
            "RESULT permission outcome unknown: the pump may hold a permission until it lapses. Check the "
                + "pump's bolus screen opens before anything else")
    }
    guard let permit = s.reply(permitResult, as: BolusPermissionResponse.self), permit.granted else {
        let why = s.reply(permitResult, as: BolusPermissionResponse.self).map { "nack reason \($0.nackReasonId)" }
        return say("RESULT permission not granted: \(why ?? verdictText(permitResult))")
    }
    let dropsBefore = s.drops
    say("  permission granted, bolus id \(permit.bolusId). To test the pump's own bolus screen, open it now and")
    say("  type a NOTE when you do; otherwise leave the pump alone")
    if case .reply(let reply) = permitResult, reply.unverifiedSignature {
        say("  ! the grant's signature didn't verify: whether the pump holds this permission isn't certain")
    }
    var reasons: [String] = []
    let until = s.link.now + seconds
    while s.link.now < until, revokedAt == nil { await s.pause(1) }
    if let revokedAt { say(String(format: "  bit 31 arrived %.1f s after the request", revokedAt - start)) }
    // Why the pump changed the permission, as Tandem's Mobi app asks on each bit 31. An unsigned read; on a
    // pump that hasn't answered it before it's a careful probe.
    if reasonPending {
        reasonPending = false
        let result = await s.request(
            BolusPermissionChangeReasonRequest(bolusId: permit.bolusId), "BolusPermissionChangeReason")
        if let r = s.reply(result, as: BolusPermissionChangeReasonResponse.self) {
            say("  change reason: " + BenchPermissionChange.line(r))
            reasons.append("reason \(r.lastChangeReasonId) \(BenchPermissionChange.reasonName(r.lastChangeReasonId))")
        } else {
            reasons.append("reason \(verdictText(result))")
        }
    }
    let r = await s.request(
        BolusPermissionReleaseRequest(bolusID: permit.bolusId)!, allowing: BolusPermissionReleaseRequest().operationRisk
    )
    let releaseStatus = s.reply(r, as: BolusPermissionReleaseResponse.self).map { " status \($0.status)" } ?? ""
    say("  release: \(verdictText(r))\(releaseStatus)")
    await s.pause(5)
    say(
        "RESULT permission: "
            + (revokedAt.map { String(format: "revoked (bit 31) after %.1f s", $0 - start) }
                ?? "not revoked in \(Int(seconds)) s")
            + (reasons.isEmpty ? "" : " (\(reasons.joined(separator: ", ")))")
            + "; release \(verdictText(r))\(releaseStatus); link drops while held: \(s.drops - dropsBefore)")
}

// MARK: Suspend and resume (a Mobi)

/// One SuspendPumping or ResumePumping, with CurrentBasalStatus before and after: whether the basal byte's
/// bits follow the suspend, and the rate goes to 0 and back. A Mobi only: its signed-write table has both
/// (a real Mobi is on record taking them), a t:slim's doesn't, and the link refuses them there anyway.
@MainActor
func pumping(_ s: BenchSession, suspend: Bool) async {
    let name = suspend ? "SuspendPumping" : "ResumePumping"
    guard await s.whenReady() else { return say("RESULT not sent: the link wasn't ready") }
    func basal(_ when: String) async {
        if let b = s.reply(await s.request(CurrentBasalStatusRequest()), as: CurrentBasalStatusResponse.self) {
            say(
                "  basal \(when): current \(b.currentBasalRate) mU/h; \(BenchBasalBits.describe(b.basalModifiedBitmask))"
            )
        }
    }
    await basal("before")
    let active = s.reply(await s.request(CurrentBolusStatusRequest()), as: CurrentBolusStatusResponse.self)
    let typed = await serialToCheck(s, "type this pump's serial number to send \(name)")
    let serial = s.identity?.unit.map { Int($0.serialNumber) }
    let refusal =
        suspend
        ? BenchSafetyGate.suspendRefusal(
            environment: env, typed: typed, pumpSerial: serial, model: s.model, bolusActive: active?.isActive)
        : BenchSafetyGate.resumeRefusal(environment: env, typed: typed, pumpSerial: serial, model: s.model)
    if let refusal { return say("RESULT not sent: \(refusal)") }
    let request: any Message = suspend ? SuspendPumpingRequest() : ResumePumpingRequest()
    let result = await s.request(request, name, allowing: request.operationRisk, deadline: 30)
    let status =
        suspend
        ? s.reply(result, as: SuspendPumpingResponse.self)?.status
        : s.reply(result, as: ResumePumpingResponse.self)?.status
    if let status { say("  status \(status)") }
    await s.pause(5)
    await basal("5 s after")
    if suspend, case .reply = result {
        say("  the pump stays suspended until `resume` (or Tandem's app); a long suspend raises its resume alarm")
    }
    say("RESULT \(name): \(verdictText(result))\(status.map { ", status \($0)" } ?? "")")
}
