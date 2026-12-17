import Foundation
import TandemAuth
import TandemBLE
import TandemBench
import TandemLink
import TandemMessages

/// The support matrix, kept between runs like the app keeps it with the pairing.
enum MatrixFile {
    static var url: URL {
        if let path = env["PUMP_SUPPORT_MATRIX"], !path.isEmpty { return URL(fileURLWithPath: path) }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tandemkit-bench/support-matrix.json")
    }

    static func load() -> SupportMatrix {
        guard let data = try? Data(contentsOf: url), let m = try? JSONDecoder().decode(SupportMatrix.self, from: data)
        else { return SupportMatrix() }
        return m
    }

    /// Writes the matrix without losing what another run saved meanwhile (P1 and P2 in two terminals):
    /// this pump's entries come from `matrix`, which holds its forgets as well as its new results; every
    /// other pump's are what the file holds, merged with this run's copy of them.
    static func save(_ matrix: SupportMatrix, unit: PumpUnit?) {
        var merged = load()
        if let unit {
            for key in merged.recorded[unit]?.keys.map({ $0 }) ?? [] { merged.forget(key, on: unit) }
        }
        merged = merged.merging(matrix)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(merged).write(to: url, options: .atomic)
        } catch {
            say("couldn't save the support matrix: \(error)")
        }
    }
}

/// The derived secret of a JPAKE pairing, so a later run resumes from it: a pump out of pairing mode drops a
/// fresh JPAKE. One file per pump, readable by the owner only. It keeps the code it came from, so a new code
/// pairs afresh; delete it to pair again with the same code. It also keeps the model the link identified, so
/// a later run gives the link a stored model to check the pump against, as the app does with its pairing.
enum PairingFile {
    struct Saved: Codable {
        var code: String
        var secret: [UInt8]
        /// nil in a file saved before the harness knew a Mobi, or before the link identified the pump.
        var model: PumpModel?
    }

    static func url(_ id: UUID) -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".tandemkit-bench/pairing-\(id.uuidString).json")
    }

    static func load(_ id: UUID) -> Saved? {
        guard let data = try? Data(contentsOf: url(id)) else { return nil }
        return try? JSONDecoder().decode(Saved.self, from: data)
    }

    static func resume(_ id: UUID, code: String) -> (credentials: PairingCredentials, model: PumpModel?)? {
        guard let saved = load(id), saved.code == code else { return nil }
        return (.jpakeResume(derivedSecret: saved.secret), saved.model)
    }

    static func save(_ id: UUID, code: String, secret: [UInt8], model: PumpModel? = nil) -> Bool {
        let u = url(id)
        guard
            (try? FileManager.default.createDirectory(
                at: u.deletingLastPathComponent(), withIntermediateDirectories: true)) != nil,
            let data = try? JSONEncoder().encode(Saved(code: code, secret: secret, model: model))
        else { return false }
        try? FileManager.default.removeItem(at: u)
        return FileManager.default.createFile(atPath: u.path, contents: data, attributes: [.posixPermissions: 0o600])
    }
}

func credentials(_ code: String) throws -> PairingCredentials {
    switch PairingAuth.detectType(code) {
    case .long16Char: return .legacy(code: try PairingAuth.processPairingCode(code, type: .long16Char))
    case .short6Char: return .jpake(code: try PairingAuth.processPairingCode(code, type: .short6Char))
    }
}

/// One harness run: the link, its events, and the helpers the commands are written with.
@MainActor
final class BenchSession {
    let job: Job
    let transport: RecordingTransport
    let link: PumpConnection
    var target: PumpTarget?
    var jobStarted = false
    /// This run resumes a pairing saved by an earlier one.
    var resuming = false
    /// No `PUMP_PERIPHERAL_ID`: the first pump the scan finds of a model the link connects to is taken.
    var pickingFromScan = false
    /// Forget this pump's recorded result for each command before sending it, so it is probed again.
    var retest = false
    /// The commands already retested this run: each is forgotten once, before its first send, so a
    /// repeated read isn't a fresh probe every time.
    var retested = Set<MessageKey>()

    // What the commands read back.
    var drops = 0
    var identity: PumpIdentity?
    var historyFrames: [(time: Double, frame: HistoryLogStreamResponse)] = []
    var noticeHandler: ((UInt32) -> Void)?
    var reconnects = BenchReconnectLog()
    var commsSuspended = BenchCommsSuspendedLog()
    var requests: BenchRequestRate
    var onFinish: (() -> Void)?
    let inbox = LineInbox()

    init(job: Job) {
        self.job = job
        transport = RecordingTransport(transcript: transcript)
        link = PumpConnection(
            transport: transport, clock: ContinuousLinkClock(), config: BenchLinkSetup.configuration())
        requests = BenchRequestRate(since: 0)
        transport.onRequestWritten = { [weak self] in self?.requests.wrote() }
        if case .dismiss(_, _, let chunk) = job { transport.controlChunk = chunk }
        if case .bolus(_, let options) = job { transport.controlChunk = options.chunk }
        transport.recordPairing = env["PUMP_RECORD_PAIRING"] == "1"
    }

    func start() {
        requests = BenchRequestRate(since: link.now)
        link.setAppActive(true)  // a command-line tool's timers always run, as in an app's foreground
        Task { @MainActor in
            for await event in link.events { handle(event) }
        }
        if case .scan = job {
            link.scanForPairing()
            return
        }
        let code = env["PUMP_PAIRING_CODE"] ?? ""
        let creds: PairingCredentials
        do {
            creds = try credentials(code)
        } catch {
            say("PUMP_PAIRING_CODE must be a 16-character legacy code or a 6-digit JPAKE code")
            exit(2)
        }
        if let raw = env["PUMP_PERIPHERAL_ID"], let id = UUID(uuidString: raw) {
            var creds = creds
            // The model is the link's to decide on connecting; a pairing saved with one gives it a stored
            // model to check the pump against.
            var model: PumpModel?
            if case .jpake = creds, let saved = PairingFile.resume(id, code: code) {
                creds = saved.credentials
                model = saved.model
                resuming = true
                say(
                    "resuming the pairing saved in \(PairingFile.url(id).path)"
                        + (saved.model.map { " (identified as \($0) then)" } ?? ""))
            }
            connect(PumpTarget(peripheralID: id, model: model, credentials: creds))
        } else {
            target = PumpTarget(peripheralID: UUID(), model: nil, credentials: creds)  // chosen on discovery
            pickingFromScan = true
            link.scanForPairing()
        }
    }

    func connect(_ target: PumpTarget) {
        self.target = target
        say("connecting to \(target.peripheralID)")
        link.connect(to: target, support: MatrixFile.load())
    }

    func handle(_ event: LinkEvent) {
        let now = link.now
        switch event {
        case .phase(let phase):
            say("link: \(phase)")
            if phase == .connecting { reconnects.connecting(at: now) }
            if resuming, case .failed(.pairingDropped) = phase, let id = target?.peripheralID {
                say(
                    "the pump refused the saved pairing: delete \(PairingFile.url(id).path) and pair again in pairing mode"
                )
            }
            if phase == .ready {
                if let line = reconnects.ready(at: now) { say(line) }
                startJobOnce()
            }
        case .discovered(let id, let name, let model, let rssi):
            say("found \(name ?? "?") model=\(model.map { "\($0)" } ?? "?") rssi=\(rssi) id=\(id)")
            say("  " + BenchAdvertisement.describe(link.state.pairingCandidates[id]?.advertisement))
            if case .scan = job { return }
            // The model from the advertised name, as the app keeps it with a pairing; the link checks it
            // against PumpVersion's model number before it is ready.
            if pickingFromScan, let target, BenchLinkSetup.connects(toDiscovered: model) {
                pickingFromScan = false
                connect(PumpTarget(peripheralID: id, model: model, credentials: target.credentials))
            }
        case .paired(let creds):
            target?.credentials = creds
            say("paired (JPAKE); later connections in this run resume from the derived secret")
            if case .jpakeResume(let secret) = creds, let id = target?.peripheralID {
                let saved = PairingFile.save(
                    id, code: env["PUMP_PAIRING_CODE"] ?? "", secret: secret,
                    model: link.state.connection?.identity.model)
                say(
                    saved
                        ? "saved for later runs in \(PairingFile.url(id).path)"
                        : "couldn't save the pairing for later runs")
            }
        case .ready(let identity):
            self.identity = identity
            rememberModel(identity.model)
            say(
                "ready: model=\(identity.model.map { "\($0)" } ?? "?") api=\(apiText(identity.apiVersion)) "
                    + "unit=\(identity.unit.map { "sn \($0.serialNumber) arm \($0.armSoftwareVersion) msp \($0.mspSoftwareVersion)" } ?? "?") "
                    + "dis=\(identity.modelNumber ?? "-")")
            if identity.model == nil {
                say(
                    "  ! the link couldn't identify the model (no name seen, no saved model, and a model number not on "
                        + "record): it treats the pump as a t:slim, sends no model-restricted request, and `suspend` "
                        + "and `resume` refuse")
            }
        case .disconnected(let reason, let span):
            drops += 1
            reconnects.dropped(at: now, upFor: span.duration, held: span.held, reason: "\(reason)")
            say(
                "closed: \(reason) after \(String(format: "%.1f", span.duration)) s, held=\(span.held), flaps=\(span.flapsAfter)"
            )
        case .connectionUnstable(let drops):
            say("connection unstable after \(drops) drops of a ready link")
        case .connectionRestored:
            say("connection restored")
        case .supportMatrixChanged(let matrix):
            MatrixFile.save(matrix, unit: identity?.unit ?? link.state.connection?.identity.unit)
            say("support matrix saved to \(MatrixFile.url.path)")
        case .qualifyingEvents(let events):
            say("notice: \(BenchNoticeBits.describe(events.rawValue))")
            if let line = commsSuspended.record(events.rawValue, at: now) { say("  \(line)") }
            noticeHandler?(events.rawValue)
        case .unsolicited(let reply):
            if let frame = reply.message as? HistoryLogStreamResponse {
                historyFrames.append((now, frame))
                transcript.detail("history frame: \(frame.records.count) record(s), stream \(frame.streamId)")
            } else {
                say(
                    "unsolicited \(type(of: reply.message)) on \(reply.characteristic.name): \(Hex.encode(reply.message.cargo))"
                )
            }
        case .cancelledRequestAnswered(let id, let result):
            say("request \(id), cancelled earlier, was answered: \(describe(result))")
        }
    }

    /// Keeps the identified model with a saved pairing that doesn't have it yet, so the next run's link has a
    /// stored model to check the pump against. A saved model is never changed: the link refuses a pump
    /// that disagrees with it before the link is ready.
    func rememberModel(_ model: PumpModel?) {
        guard let model, let id = target?.peripheralID, let saved = PairingFile.load(id), saved.model == nil else {
            return
        }
        if PairingFile.save(id, code: saved.code, secret: saved.secret, model: model) {
            say("the saved pairing now records the pump as \(model)")
        }
    }

    func startJobOnce() {
        guard !jobStarted else { return }
        jobStarted = true
        Task { @MainActor in
            await runJob(self)
            finish(code: 0)
        }
    }

    /// The final summary, then exit. Ctrl-C comes here too.
    func finish(code: Int32) {
        onFinish?()
        say(reconnects.summary.joined(separator: "\n  "))
        say(commsSuspended.summary.joined(separator: "\n  "))
        if let rate = requests.perHour(at: link.now) {
            say(String(format: "requests written: %d (%.0f an hour)", requests.writes, rate))
        }
        report()
        if let url = transcript.url { say("transcript: \(url.path)") }
        link.stop()
        transcript.close()
        exit(code)
    }

    // MARK: Helpers the commands use

    /// The model the link identified on this connection, nil until it has.
    var model: PumpModel? { identity?.model ?? link.state.connection?.identity.model }

    func apiText(_ api: ApiVersion?) -> String { api.map { "\($0.major).\($0.minor)" } ?? "?" }

    /// Waits until the link is ready, up to `timeout` seconds.
    func whenReady(timeout: Double = 120) async -> Bool {
        let until = link.now + timeout
        while link.state.phase != .ready {
            // `failed` doesn't come back by itself.
            switch link.state.phase {
            case .failed: return false
            default: break
            }
            if link.now > until { return false }
            try? await Task.sleep(for: .milliseconds(250))
        }
        return true
    }

    /// Sends one request through the link's gates and prints its reply cargo, raw. Returns the result
    /// for the command to decode.
    @discardableResult
    func request(
        _ message: any Message, _ label: String? = nil, allowing: OperationRisk = .read, deadline: Double = 10
    ) async -> RequestResult {
        let name = label ?? "\(type(of: message))"
        guard await whenReady() else {
            say("\(name): the link wasn't ready within 120 s; not sent")
            return .notSent(.notReady)
        }
        if retest, retested.insert(MessageKey(message)).inserted { link.retest(MessageKey(message)) }
        let before = drops
        transcript.detail("send \(name) cargo [\(message.cargo.count)] \(Hex.encode(message.cargo))")
        let result = await link.send(message, allowing: allowing, deadline: deadline)
        say("\(name) -> \(describe(result))")
        if drops != before { say("  the link dropped while \(name) was out") }
        if case .pumpError(let error) = result, error.errorCodeId == 6 {
            // One opcode is one matrix entry: every PumpFeaturesV2 index and every history count share it.
            say(
                "  the link now records this command as unsupported on this pump, for every argument and "
                    + "every later run; add --retest to send it again")
        }
        return result
    }

    /// The reply's message, or nil (the line above already said why).
    func reply<T: Message>(_ result: RequestResult, as: T.Type) -> T? {
        guard case .reply(let reply) = result else { return nil }
        return reply.message as? T
    }

    func describe(_ result: RequestResult) -> String {
        switch result {
        case .reply(let reply):
            return "\(type(of: reply.message)) [\(reply.message.cargo.count)] \(Hex.encode(reply.message.cargo))"
                + (BenchSignature.note(reply).map { "; \($0)" } ?? "")
        case .pumpError(let error):
            let name = error.errorCodeId == 6 ? " (BAD_OPCODE)" : ""
            return "op-77 request=\(error.requestCodeId) error=\(error.errorCodeId)\(name)"
        case .notSent(let reason): return "not sent: \(reason)"
        case .unknown(let reason): return "unknown: \(reason)"
        }
    }

    func report() {
        let t = link.state.telemetry
        let open = link.state.connection?.connectedAt
        let up = t.uptime(openSince: open, now: link.now)
        say(
            "telemetry: connects=\(t.connects) disconnects=\(t.disconnects) uptime=\(Int(up)) s "
                + "open=\(open == nil ? "no" : "yes") last-reconnect=\(t.lastReconnectDuration.map { "\(Int($0)) s" } ?? "-") "
                + "flaps=\(link.state.ladder.flaps)")
        for span in t.spans.suffix(5) {
            say("  span \(String(format: "%.1f", span.duration)) s held=\(span.held) reason=\(span.reason)")
        }
    }

    /// Waits between steps; the link's events are handled meanwhile.
    func pause(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }
}
