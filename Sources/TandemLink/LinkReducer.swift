import Foundation
import TandemMessages

/// The connection state machine: a pure transition function. It owns every piece of link state
/// (`LinkState`); the driver only performs the effects and feeds back what happened.
///
/// The connection lifecycle follows pumpx2's `TandemBluetoothHandler` and `TandemPump`: discover the
/// pump service, subscribe to the characteristics the pump has (skipping missing ones),
/// authenticate, then send only ApiVersion, PumpVersion and TimeSinceReset. What pumpx2 doesn't
/// have is written here from the pump facts: the request queue with one request in flight and txId
/// matching, the op-77 classification, careful probing, the reconnect ladder and
/// the telemetry.
public enum LinkReducer {
    /// Applies `input` at `now`. The state comes back changed, with the effects to perform in order.
    /// `date` is the wall-clock time, used only to stamp support evidence for people reading it.
    public static func reduce(_ state: LinkState, _ input: LinkInput, now: LinkTime, date: Date)
        -> (LinkState, [LinkEffect])
    {
        let step = Step(state: state, now: now, date: date)
        step.apply(input)
        return (step.state, step.effects)
    }

    /// The reads sent after authenticating, in order (pumpx2 `TandemPump.onPumpConnected`).
    static func handshakeReads() -> [any Message] {
        [ApiVersionRequest(), PumpVersionRequest(), TimeSinceResetRequest()]
    }

    /// Characteristics a connection can't work without: authentication and status replies. The rest
    /// may be missing on older firmware.
    static let requiredCharacteristics: Set<Characteristic> = [.authorization, .currentStatus]
}

/// One transition in progress. A class, so the transition's inputs (`now`, `date`, `config`) are
/// constants that can be read while `state` is being changed.
private final class Step {
    var state: LinkState
    let now: LinkTime
    let date: Date
    let config: LinkConfiguration
    var effects: [LinkEffect] = []

    init(state: LinkState, now: LinkTime, date: Date) {
        self.state = state
        self.now = now
        self.date = date
        self.config = state.config
    }

    func apply(_ input: LinkInput) {
        let caughtUp = catchUp()
        switch input {
        case .connect(let target, let matrix): connect(target, matrix)
        case .scanForPairing: scanForPairing()
        case .stop: stop()
        case .appActive(let active): appActive(active)
        case .submit(let request): submit(request)
        case .cancel(let id): cancel(id)
        case .retest(let key): retest(key)
        case .power(let power): powerChanged(power)
        case .restored(let peripherals):
            // iOS relaunches into the background for this.
            state.restored = peripherals
            state.appActive = false
        case .discovered(let id, let name, let rssi, let data): discovered(id, name, rssi, data)
        case .peripheralUnavailable(let id): peripheralUnavailable(id)
        case .connected(let id, let name): connected(id, name)
        case .connectFailed(let id, let error): connectFailed(id, error)
        case .disconnected(let id, let error): disconnected(id, error)
        case .characteristicsDiscovered(let present): characteristicsDiscovered(present)
        case .subscription(let characteristic, let isNotifying, let failed):
            subscription(characteristic, isNotifying: isNotifying, failed: failed)
        case .deviceInformation(let modelNumber): state.connection?.identity.modelNumber = modelNumber
        case .servicesInvalidated:
            if state.connection != nil { dropped(.servicesInvalidated, exempt: false, cancel: true) }
        case .notified(let characteristic, let bytes): notified(characteristic, bytes)
        case .writeFailed(let characteristic, let txId): writeFailed(characteristic, txId: txId)
        case .authenticationRequest(let message): authenticationRequest(message)
        case .authenticated(let key, let derivedSecret): authenticated(key: key, derivedSecret: derivedSecret)
        case .authenticationFailed(let rejected): authenticationFailed(rejected: rejected)
        case .timerFired(let timer): timerFired(timer)
        case .backgroundTimeEnding: backgroundTimeEnding()
        }
        // The wire a caught-up window freed is used only now, after the input. Sent before it, a queued
        // request would go out ahead of a disconnect, stop or cancel that then tears it down: reported
        // unknown, which for a signed write blocks boluses until it's settled.
        if caughtUp, state.phase == .ready { dispatch() }
    }

    /// Timers don't fire while iOS has the app suspended. A settle window or hold window that ended
    /// while suspended is applied first, as of when it ended, so what happened after it (a drop an hour
    /// later) isn't read as happening inside it. Nothing is sent here; returns whether a window ended.
    func catchUp() -> Bool {
        var ended = false
        if let until = state.connection?.settleUntil, until <= now {
            settleWindowPassed(dispatching: false)
            ended = true
        }
        if state.phase == .ready, let connection = state.connection, connection.heldAt == nil,
            let readyAt = connection.readyAt, now - readyAt >= policy.holdWindow
        {
            holdReached(at: readyAt + policy.holdWindow, dispatching: false)
            ended = true
        }
        return ended
    }

    // MARK: Effects

    func emit(_ event: LinkEvent) { effects.append(.emit(event)) }
    func transport(_ command: TransportCommand) { effects.append(.transport(command)) }
    func startTimer(_ timer: LinkTimer, after seconds: Double) {
        effects.append(.startTimer(timer, after: seconds))
    }
    func cancelTimer(_ timer: LinkTimer) { effects.append(.cancelTimer(timer)) }

    func setPhase(_ phase: LinkPhase) {
        guard phase != state.phase else { return }
        state.phase = phase
        emit(.phase(phase))
    }

    func complete(_ id: RequestID, _ result: RequestResult) {
        cancelTimer(.request(id))
        effects.append(.complete(id, result))
    }

    /// The policy for the pump at hand: the open connection's model, else the target's.
    var policy: ModelLinkPolicy { config.policy(for: state.connection?.identity.model ?? state.target?.model) }

    // MARK: Caller

    func connect(_ target: PumpTarget, _ matrix: SupportMatrix) {
        state.wantsPairingScan = false
        if let model = target.model, let failure = refusal(of: target.credentials, for: model) {
            stopEverything(reason: .requested)
            state.target = target
            state.support = matrix
            state.dropsRecordedOn = target.peripheralID
            setPhase(.failed(failure))
            return
        }
        // Already connected or reconnecting to this pump: take the new credentials, keep the link and the
        // ladder, and merge the caller's matrix into the one the link has been recording (either may be
        // newer), so calling connect again can't skip the backoff or forget a rejected command.
        if state.target?.peripheralID == target.peripheralID {
            switch state.phase {
            case .idle, .failed, .scanning(forPairing: true): break
            default:
                state.target = target
                state.support = state.support.merging(matrix)
                return
            }
        }
        stopEverything(reason: .requested)
        // What another pump did with a command says nothing about this one: each keeps its own record.
        state.dropsRecordedOn = target.peripheralID
        state.target = target
        state.support = matrix
        state.ladder = ReconnectLadder()
        startConnecting()
    }

    /// Why the link won't connect to a `model` pump with these credentials, before a byte is sent: a model
    /// the release doesn't connect to, or a pairing scheme the model doesn't take (a Mobi has no legacy
    /// pairing, so its app never sends a 16-character code).
    func refusal(of credentials: PairingCredentials, for model: PumpModel) -> LinkFailure? {
        if !config.supportedModels.contains(model) { return .unsupportedModel(model) }
        if !config.policy(for: model).pairingSchemes.contains(credentials.scheme) {
            return .pairingSchemeNotAllowed(model)
        }
        return nil
    }

    func scanForPairing() {
        stopEverything(reason: .requested)
        state.target = nil
        state.ladder = ReconnectLadder()
        state.wantsPairingScan = true
        guard state.power == .poweredOn else {
            setPhase(.waitingForBluetooth)
            return
        }
        transport(.scan(repeats: true))
        startTimer(.scan, after: config.pairingScanTimeout)
        setPhase(.scanning(forPairing: true))
    }

    func stop() {
        stopEverything(reason: .requested)
        state.target = nil
        state.wantsPairingScan = false
        setPhase(.idle)
    }

    /// Closes the connection, stops scanning and cancels the ladder's timers.
    func stopEverything(reason: DisconnectReason) {
        if let id = state.connection?.peripheralID {
            closeConnection(reason)
            transport(.cancelConnection(id))
        } else if state.phase == .connecting, let id = state.target?.peripheralID {
            transport(.cancelConnection(id))  // the pending connect, a delayed one included
            state.cancelledPendingConnect = CancelledConnect(peripheralID: id, at: now)
        }
        if case .scanning = state.phase { transport(.stopScan) }
        cancelTimer(.scan)
        cancelTimer(.backoff)
        state.backoffUntil = nil
        state.pendingConnectDelayed = false
        state.pairingCandidates = [:]
        state.pairingTimerStopped = false
    }

    func appActive(_ active: Bool) {
        state.appActive = active
        guard active, state.phase == .connecting, let id = state.target?.peripheralID else { return }
        if state.pendingConnectDelayed, let until = state.backoffUntil, until > now {
            // Back in the foreground, the cooldown is waited out by the link's own timer, as every
            // foreground cooldown is: the delayed connect is cancelled and the timer runs for what is left.
            // Reissuing a plain connect instead isn't known to cut the system's delay short. A delay already
            // over leaves a pending connect like any other, reissued below.
            cancelPendingConnect(id)
            return waitCooldown(until: until)
        }
        state.pendingConnectDelayed = false
        // A pending connect can be lost with no callback; reissuing it is harmless (the old client's
        // watchdog existed for a link that otherwise stayed down until a force quit).
        transport(.connect(id))
    }

    /// Cancels the delayed pending connect out for `id`.
    func cancelPendingConnect(_ id: UUID) {
        transport(.cancelPendingConnect(id))
        state.pendingConnectDelayed = false
        state.cancelledPendingConnect = CancelledConnect(peripheralID: id, at: now)
    }

    func retest(_ key: MessageKey) {
        state.connection?.sittingOut.remove(key)
        state.connection?.undefinedErrors[key] = nil
        state.sittingOutAfterDrops.remove(key)
        state.undefinedErrorDrops[key] = nil
        guard let unit = state.connection?.identity.unit ?? state.lastIdentity?.unit else { return }
        state.support.forget(key, on: unit)
        emit(.supportMatrixChanged(state.support))
    }

    // MARK: Requests

    /// Whether the signed-write table lets `message` go to a pump of one of `models`, and in a DEBUG build
    /// with `LinkConfiguration.allowsDeveloperWrites` on, a developer write to a Mobi too.
    func allowsWrite(_ message: some Message, onAnyOf models: [PumpModel]) -> Bool {
        #if DEBUG
        SupportMatrix.isAllowedSignedWrite(
            message, onAnyOf: models, allowingDeveloperWrites: config.allowsDeveloperWrites)
        #else
        SupportMatrix.isAllowedSignedWrite(message, onAnyOf: models)
        #endif
    }

    func allowsWrite(_ message: some Message, on model: PumpModel?) -> Bool {
        #if DEBUG
        SupportMatrix.isAllowedSignedWrite(message, on: model, allowingDeveloperWrites: config.allowsDeveloperWrites)
        #else
        SupportMatrix.isAllowedSignedWrite(message, on: model)
        #endif
    }

    func submit(_ request: LinkRequest) {
        // Refusals that hold on any link come first, so a call that can never be sent isn't reported
        // as merely not ready.
        let message = request.message
        if message.operationRisk > request.allowing {
            return complete(request.id, .notSent(.writeBlocked(message.operationRisk)))
        }
        // A developer write needs a grant of exactly `.destructive`: the `.delivery` grant every bolus carries
        // ranks higher, and must not send a factory reset.
        if SupportMatrix.developerWrites.contains(request.key), request.allowing != .destructive {
            return complete(request.id, .notSent(.writeBlocked(.destructive)))
        }
        if !allowsWrite(message, onAnyOf: PumpModel.allCases) {
            return complete(request.id, .notSent(.signedWriteNotAllowed))
        }
        if message.props.responseOpCode == nil {
            return complete(request.id, .notSent(.encodingFailed))
        }
        guard state.phase == .ready, let connection = state.connection else {
            return complete(request.id, .notSent(.notReady))
        }
        let identity = connection.identity
        if !allowsWrite(message, on: identity.model) {
            return complete(request.id, .notSent(.signedWriteNotAllowed))
        }
        #if DEBUG
        if !SupportMatrix.meetsDeveloperWriteChecks(
            message, apiVersion: identity.apiVersion, serialNumber: identity.unit?.serialNumber)
        {
            return complete(request.id, .notSent(.unsupported))
        }
        #endif
        if let devices = message.props.supportedDevices {
            guard let model = identity.model else { return complete(request.id, .notSent(.identityUnknown)) }
            if !devices.contains(model) { return complete(request.id, .notSent(.unsupported)) }
        }
        if config.policy(for: identity.model).refuses(message) {
            return complete(request.id, .notSent(.unsupported))
        }
        if !connection.present.contains(message.characteristic)
            || connection.unavailable.contains(message.characteristic)
        {
            return complete(request.id, .notSent(.characteristicUnavailable))
        }
        let key = request.key
        let stops = alwaysSent(message)
        if !stops, state.sittingOut.contains(key) { return complete(request.id, .notSent(.sittingOut)) }
        // The matrix decides, not the API version: a minApi above the pump's version leaves the
        // read untested, so it's probed once instead of never sent.
        let entry = state.support.entry(
            for: key, unit: identity.unit, model: identity.model, apiVersion: identity.apiVersion)
        if !stops, entry.status == .unsupported { return complete(request.id, .notSent(.unsupported)) }
        let untested = entry.status == .untested
        if untested, !message.signed, connection.probingStopped {
            return complete(request.id, .notSent(.probeStopped))
        }
        // A developer write always waits for the link to hold, as an untested write does, whatever this app has
        // recorded about it: one answer must not let the next go in the burst after connecting. A request that
        // stops insulin goes at once, tried on this pump before or not, except behind an InitiateBolus that waits
        // itself: it must never reach the pump ahead of the bolus it is meant to stop.
        let waitsForHold =
            stops
            ? connection.queue.contains { $0.waitsForHold && $0.request.message is InitiateBolusRequest }
            : untested || SupportMatrix.developerWrites.contains(key)
        let pending = Pending(
            request: request, untested: untested, attemptsLeft: message.signed ? 0 : config.readRetries,
            waitsForHold: waitsForHold)
        if jumpsQueue(message) {
            state.connection?.queue.insert(pending, at: 0)
        } else {
            state.connection?.queue.append(pending)
        }
        dispatch()
    }

    /// Whether `message` goes ahead of everything waiting, and is written even while another request
    /// waits for its reply: a bolus cancel on a pump whose policy says so.
    func jumpsQueue(_ message: any Message) -> Bool {
        policy.cancelJumpsQueue && message is CancelBolusRequest
    }

    /// A request that stops insulin, a bolus cancel or a suspend, is always sent, whatever the pump answered to
    /// earlier ones: an op-77 answers that request only, and never marks the command unsupported or makes it sit
    /// out, nor does such a mark recorded by an earlier version hold one back. The most a refused one can cost is a
    /// connection; one never sent leaves insulin going in that the user asked to stop, and a pump with no screen of
    /// its own has no other way to stop it. Which pumps take a suspend at all is still the signed-write table's.
    func alwaysSent(_ message: any Message) -> Bool { Self.stopsInsulin(MessageKey(message)) }

    static func stopsInsulin(_ key: MessageKey) -> Bool {
        key == MessageKey(CancelBolusRequest.self) || key == MessageKey(SuspendPumpingRequest.self)
    }

    func cancel(_ id: RequestID) {
        guard var connection = state.connection else { return }
        if let index = connection.queue.firstIndex(where: { $0.request.id == id }) {
            let pending = connection.queue.remove(at: index)
            state.connection = connection
            return finish(pending, notSent: .cancelled)
        }
        if let inFlight = connection.inFlight, inFlight.pending?.request.id == id, !inFlight.orphaned {
            // It's on the wire: keep the slot busy until its reply or deadline, so a late reply can't be
            // taken for the next request's.
            state.connection?.inFlight?.orphaned = true
            effects.append(.complete(id, .unknown(.cancelled)))
            return
        }
        if let jumped = connection.jumpedInFlight, jumped.pending?.request.id == id, !jumped.orphaned {
            state.connection?.jumpedInFlight?.orphaned = true
            effects.append(.complete(id, .unknown(.cancelled)))
            return
        }
        if let index = connection.settlingErrors.firstIndex(where: { $0.pending?.request.id == id }) {
            let reply = connection.settlingErrors[index]
            state.connection?.settlingErrors[index].pending = nil
            complete(id, .pumpError(reply.error))
        }
    }

    /// Sends the next request if the wire is free.
    func dispatch() {
        guard let wire = state.connection, wire.settleUntil == nil else { return }
        if state.phase == .handshaking {
            if wire.inFlight == nil { sendNextHandshakeRead() }
            return
        }
        guard state.phase == .ready else { return }
        guard wire.inFlight == nil else { return dispatchJumpingCancel() }
        // Two requests are out only while a cancel written ahead of one waits; nothing else joins them.
        guard wire.jumpedInFlight == nil else { return }
        if wire.qualifyingEventsClearOwed { clearQualifyingEvents() }
        refuseQueuedThatBecameUnsendable()
        // The pump asked for requests to wait (bit 19): nothing more is written, a cancel included,
        // until a notice without the bit.
        guard let connection = state.connection, !connection.requestsPaused else { return }
        let held = connection.heldAt != nil
        for index in connection.queue.indices {
            let pending = connection.queue[index]
            guard connection.subscribed.contains(pending.request.message.characteristic) else { continue }
            // Untested commands go alone, only after the link held, and never in the post-pairing burst.
            if pending.waitsForHold && !held { continue }
            state.connection?.queue.remove(at: index)
            send(pending)
            return
        }
    }

    /// A cancel at the head of the queue goes out while the request ahead of it still waits for its reply,
    /// in its own slot, as Tandem's Mobi app writes it. Only one such cancel is out at a time.
    func dispatchJumpingCancel() {
        guard policy.cancelJumpsQueue, state.connection?.jumpedInFlight == nil else { return }
        refuseQueuedThatBecameUnsendable()
        guard let connection = state.connection, !connection.requestsPaused,
            let pending = connection.queue.first, jumpsQueue(pending.request.message),
            connection.subscribed.contains(pending.request.message.characteristic),
            !pending.waitsForHold || connection.heldAt != nil
        else { return }
        state.connection?.queue.removeFirst()
        send(pending, jumping: true)
    }

    /// While a request waited, its command may have been recorded unsupported or started sitting out
    /// (another request for it drew an op-77). It's refused then, so it never reaches the pump.
    func refuseQueuedThatBecameUnsendable() {
        guard let connection = state.connection else { return }
        let identity = connection.identity
        var refused: [RequestID: NotSentReason] = [:]
        for pending in connection.queue {
            let key = pending.request.key
            if connection.unavailable.contains(pending.request.message.characteristic) {
                refused[pending.request.id] = .characteristicUnavailable
            } else if alwaysSent(pending.request.message) {
                continue
            } else if state.sittingOut.contains(key) {
                refused[pending.request.id] = .sittingOut
            } else if state.support.entry(
                for: key, unit: identity.unit, model: identity.model, apiVersion: identity.apiVersion
            ).status == .unsupported {
                refused[pending.request.id] = .unsupported
            }
        }
        guard !refused.isEmpty else { return }
        state.connection?.queue = connection.queue.filter { refused[$0.request.id] == nil }
        for pending in connection.queue {
            if let reason = refused[pending.request.id] { finish(pending, notSent: reason) }
        }
    }

    func send(_ pending: Pending, jumping: Bool = false) {
        guard let connection = state.connection else { return }
        let message = pending.request.message
        let txId = connection.nextTxId
        let packets: [Packet]
        do {
            packets = try Packetize.packetize(
                message, authenticationKey: connection.authKey ?? [], txId: txId,
                pumpTimeSinceReset: connection.clock?.pumpTime ?? 0,
                actionsAffectingInsulinDeliveryEnabled: pending.request.allowing >= .delivery)
        } catch {
            complete(pending.request.id, .notSent(.encodingFailed))
            dispatch()
            return
        }
        state.connection?.nextTxId = txId &+ 1
        let inFlight = InFlight(
            pending: pending, message: message, txId: txId, pumpTimeAtSend: connection.clock?.estimate(at: now))
        if jumping {
            state.connection?.jumpedInFlight = inFlight
        } else {
            state.connection?.inFlight = inFlight
        }
        // The deadline runs from here. Waiting in the queue is bounded by whatever it waits on: the
        // request ahead (its own deadline), the settle window, the hold, or a subscription coming back,
        // except the bit-19 pause on a pump whose policy honours it, which has no limit (owner, as Tandem's
        // Mobi app): a caller that can't wait forever bounds the request itself and cancels it.
        startTimer(.request(pending.request.id), after: pending.request.deadline)
        transport(.write(message.characteristic, packets.map { $0.build() }))
    }

    func sendNextHandshakeRead() {
        guard var connection = state.connection, connection.inFlight == nil else { return }
        guard !connection.handshake.isEmpty else {
            switch identify(connection.identity, stored: state.target?.model, config: config) {
            case .failure(let failure): return reject(connection.peripheralID, failure)
            case .success(let identity): state.connection?.identity = identity
            }
            // The handshake's reads just answered on this unit, so they are supported here: a later
            // TimeSinceReset (read before every signed write) is never an untested probe that an
            // unrelated op-77 could stop.
            for read in LinkReducer.handshakeReads() where !isRecordedSupported(MessageKey(read)) {
                recordEvidence(.supported, for: MessageKey(read), note: "answered in the handshake")
            }
            return becomeReady()
        }
        let message = connection.handshake.removeFirst()
        let txId = connection.nextTxId
        guard let packets = try? Packetize.packetize(message, txId: txId) else {
            return failHandshake()
        }
        connection.nextTxId = txId &+ 1
        connection.inFlight = InFlight(pending: nil, message: message, txId: txId, pumpTimeAtSend: nil)
        state.connection = connection
        transport(.write(message.characteristic, packets.map { $0.build() }))
    }

    // MARK: Bluetooth

    func powerChanged(_ power: BluetoothPower) {
        state.power = power
        guard power == .poweredOn else {
            // didDisconnect doesn't reliably follow a power-off, so the connection closes here.
            if state.connection != nil { closeConnection(.bluetoothUnavailable(power)) }
            // Any state but unknown (which only comes before the first update) ends the links iOS kept,
            // and resetting, unauthorized and unsupported invalidate the peripheral objects as well.
            if power != .unknown { state.restored = [] }
            // A delayed connect the system still held could start once Bluetooth is back, at a time the
            // link no longer expects; coming back on connects afresh.
            if state.pendingConnectDelayed, state.phase == .connecting, let id = state.target?.peripheralID {
                cancelPendingConnect(id)
            }
            cancelTimer(.backoff)
            state.backoffUntil = nil
            if case .scanning = state.phase { cancelTimer(.scan) }
            switch state.phase {
            case .idle, .failed: break
            default: setPhase(.waitingForBluetooth)
            }
            return
        }
        guard state.phase == .waitingForBluetooth else { return }
        if state.target != nil {
            startConnecting()
        } else if state.wantsPairingScan {
            scanForPairing()
        } else {
            setPhase(.idle)
        }
    }

    /// Issues the pending connect for the target, or adopts a connection iOS restored.
    func startConnecting() {
        cancelTimer(.backoff)
        guard let target = state.target else { return setPhase(.idle) }
        guard state.power == .poweredOn else { return setPhase(.waitingForBluetooth) }
        let restored = state.restored.first { $0.peripheralID == target.peripheralID }
        for other in state.restored where other.peripheralID != target.peripheralID {
            transport(.cancelConnection(other.peripheralID))
        }
        state.restored = []
        if let restored, restored.isConnected {
            // The link survived the app's termination; rediscover and authenticate on it. Unverified on a
            // pump: pumpx2 notes a pump drops a link that sends a CentralChallenge after it already
            // authenticated, so a drop before ready here isn't counted as a flap.
            setPhase(.connecting)
            connected(restored.peripheralID, restored.name)
            state.connection?.adoptedFromRestore = true
            return
        }
        issueConnect(target.peripheralID)
        state.telemetry.connectAttempts += 1
        setPhase(.connecting)
    }

    /// Issues the pending connect: plain, or in the background with a cooldown still running, with the
    /// rest of the cooldown as a start delay. Suspended, the link's own timer can't wait it out, and a
    /// connect at once let a pump that drops every connection loop connect, authenticate and drop, draining
    /// the phone and the pump. Unverified on a phone: that bluetoothd holds the delay while the app is
    /// suspended. LoopKit's G7SensorKit and OmnipodKit report it from the field; Apple documents only the
    /// key. If it doesn't, the connect goes out sooner, as it did before, never not at all.
    func issueConnect(_ id: UUID) {
        if let delay = backgroundStartDelay() {
            transport(.delayedConnect(id, startDelay: delay))
            state.pendingConnectDelayed = true
        } else {
            transport(.connect(id))
            state.pendingConnectDelayed = false
        }
    }

    /// The start delay for a connect issued now: what is left of the cooldown, rounded up to whole seconds
    /// and at least one, in the background only. nil in the foreground, where the link's timer waits.
    func backgroundStartDelay() -> Int? {
        guard !state.appActive, !state.startDelayUnsupported, let until = state.backoffUntil else { return nil }
        let remaining = until - now
        guard remaining > 0 else { return nil }
        return max(1, Int(remaining.rounded(.up)))
    }

    /// Background time ended, or none was given, during a cooldown: the connect goes out now, delayed by
    /// the rest of the cooldown (`issueConnect`).
    func backgroundTimeEnding() {
        guard state.phase == .backingOff, !state.appActive else { return }
        startConnecting()
    }

    func discovered(_ id: UUID, _ name: String?, _ rssi: Int, _ manufacturerData: [UInt8]?) {
        switch state.phase {
        case .scanning(forPairing: true):
            // Mobi ignores a weak sighting: a pump already listed keeps its last strong one.
            guard rssi > config.pairingRSSIFloor else { return }
            let previous = state.pairingCandidates[id]
            let listed = previous?.listedRSSI
            // A packet with no manufacturer data says nothing about the step: keep the last one heard.
            let advertisement =
                manufacturerData == nil
                ? previous?.advertisement ?? PumpAdvertisement(manufacturerData: nil)
                : PumpAdvertisement(manufacturerData: manufacturerData)
            // Every advertisement comes; the owner hears of a pump when it's new, its signal moved, or what it
            // advertises about pairing changed (a Mobi going from the pad to ready for its code).
            let moved = listed.map { abs($0 - rssi) >= config.pairingRSSIStep } ?? true
            let stepChanged =
                previous.map { $0.advertisement.typeAndStateByte != advertisement.typeAndStateByte } ?? false
            let report = moved || stepChanged
            // A packet without the name (a scan response) can carry the step change: report the name heard last.
            let known = name ?? previous?.name
            state.pairingCandidates[id] = PairingCandidate(
                rssi: rssi, listedRSSI: report ? rssi : listed ?? rssi, name: known, advertisement: advertisement)
            if report {
                emit(.discovered(peripheralID: id, name: known, model: pumpModel(advertisedName: known), rssi: rssi))
            }
            // Mobi's pump timer stops only once the strongest pump in range takes a pairing; a pump found
            // that doesn't leaves it running.
            if !state.pairingTimerStopped,
                let strongest = state.pairingCandidates.values.max(by: { $0.rssi < $1.rssi }),
                strongest.registration == .acceptingConnections
            {
                state.pairingTimerStopped = true
                cancelTimer(.scan)
            }
        case .scanning(forPairing: false) where id == state.target?.peripheralID:
            transport(.stopScan)
            cancelTimer(.scan)
            startConnecting()
        default:
            break
        }
    }

    func peripheralUnavailable(_ id: UUID) {
        guard state.phase == .connecting, id == state.target?.peripheralID else { return }
        state.pendingConnectDelayed = false  // it never went out; the rescan's connect keeps the cooldown
        transport(.scan(repeats: false))
        startTimer(.scan, after: config.scanTimeout)
        setPhase(.scanning(forPairing: false))
    }

    func connected(_ id: UUID, _ name: String?) {
        if state.target == nil, let index = state.restored.firstIndex(where: { $0.peripheralID == id }) {
            // A restored pending connect completed before the app named its target (the event iOS
            // relaunched it for): keep it for the target to adopt.
            state.restored[index].isConnected = true
            if name != nil { state.restored[index].name = name }
            return
        }
        guard let target = state.target, id == target.peripheralID, state.connection == nil else {
            if state.connection?.peripheralID != id { transport(.cancelConnection(id)) }
            return
        }
        switch state.phase {
        case .connecting, .backingOff, .scanning(forPairing: false): break
        default:
            // A late completion after the link stopped or gave up: don't let it contradict that.
            transport(.cancelConnection(id))
            return
        }
        if case .scanning = state.phase { transport(.stopScan) }
        cancelTimer(.scan)
        cancelTimer(.backoff)
        state.backoffUntil = nil
        state.pendingConnectDelayed = false
        state.cancelledPendingConnect = nil
        let seen = pumpModel(advertisedName: name)
        state.connection = Connection(
            peripheralID: id, connectedAt: now,
            identity: PumpIdentity(model: seen ?? target.model, advertisedName: name))
        state.telemetry.connects += 1
        if let seen, let stored = target.model, seen != stored {
            return reject(id, .identityMismatch(stored: stored, seen: seen))
        }
        if let model = seen ?? target.model, let failure = refusal(of: target.credentials, for: model) {
            return reject(id, failure)
        }
        setPhase(.discovering)
        startTimer(.establishment, after: config.establishmentTimeout)
        transport(.discover(id))
        transport(.readDeviceInformation)
    }

    func reject(_ id: UUID, _ failure: LinkFailure) {
        closeConnection(.identityRejected)
        transport(.cancelConnection(id))
        setPhase(.failed(failure))
    }

    /// A delayed connect stays in `connecting`, so its failure lands here too.
    func connectFailed(_ id: UUID, _ error: BluetoothError?) {
        // A failure answering the link's own cancel, in whatever phase it lands; one that doesn't come in
        // time is no longer expected.
        var answersCancel = false
        if let cancelled = state.cancelledPendingConnect, cancelled.peripheralID == id {
            state.cancelledPendingConnect = nil
            answersCancel = now - cancelled.at <= CancelledConnect.answerWindow
        }
        guard id == state.target?.peripheralID, state.connection == nil, state.phase == .connecting else { return }
        if state.pendingConnectDelayed, error == BluetoothError(domain: "CBErrorDomain", code: 1) {
            // invalidParameters for a whole-second start delay: this system doesn't take the option. The
            // pump didn't fail, so no flap and no cooldown; from now on background connects go out plain.
            state.startDelayUnsupported = true
            return issueConnect(id)
        }
        if answersCancel {
            // Whether CoreBluetooth answers a cancel this way is unverified; if this was the new connect
            // failing instead, the connect is issued again (harmless if it's still pending), so there's
            // always one out.
            return issueConnect(id)
        }
        state.telemetry.failedConnects += 1
        state.pendingConnectDelayed = false
        flap(base: config.cooldownAfterFailedConnect)
    }

    func disconnected(_ id: UUID, _ error: BluetoothError?) {
        if let index = state.restored.firstIndex(where: { $0.peripheralID == id }) {
            state.restored[index].isConnected = false  // never adopt a link that's gone
        }
        guard let connection = state.connection, connection.peripheralID == id else { return }
        var reason = DisconnectReason.linkLost(error)
        var exempt = false
        let settling = connection.settlingErrors
        state.connection?.settlingErrors = []
        for errorReply in settling where errorReply.settleUntil <= now {
            // An earlier op-77 whose own window passed before a later one's did: the link stayed up
            // through it.
            if let retry = resolve(errorReply) { finish(retry, notSent: .connectionLost) }
        }
        // A drop inside the settle window is the pump's answer to each op-77 still in its own window. Two
        // can be when a cancel was out beside another request; tying the drop to only one would let a
        // read that makes the pump drop the link cost another connection before it's held back.
        // One that would mark any other command unsupported records nothing about a request that stops insulin, but
        // the drop after it is still the pump's answer: counted as instability, each try would double the wait to reconnect while the
        // bolus the user is trying to stop goes on.
        var answered: (errorReply: ErrorReply, unsupported: Bool)?
        for errorReply in settling where errorReply.settleUntil > now {
            let code = errorReply.error.errorCodeId
            let refusesCommand = code == 6 || (code == 0 && errorReply.untested)
            let unsupported = errorReply.countsForCommand && refusesCommand
            if !errorReply.countsForCommand {
                // Its own answer only: nothing recorded about the command.
            } else if unsupported {
                recordEvidence(
                    code == 6 ? .unsupported : .droppedAfterError, for: errorReply.key,
                    note: "op-77 code \(code), then a link drop")
            } else if code == 0 {
                countUndefinedError(errorReply.key, droppedLink: true)
            }
            if let pending = errorReply.pending { complete(pending.request.id, .pumpError(errorReply.error)) }
            // The span names one: an unsupported command if any (the drop is its answer, so it isn't
            // counted as instability), else the latest.
            let answersDrop = unsupported || (refusesCommand && Self.stopsInsulin(errorReply.key))
            if answersDrop || answered?.unsupported != true { answered = (errorReply, answersDrop) }
        }
        if let answered {
            let key = answered.errorReply.key
            let code = answered.errorReply.error.errorCodeId
            reason =
                answered.unsupported
                ? .afterUnsupportedRequest(key, errorCode: code) : .afterErrorReply(key, errorCode: code)
            exempt = answered.unsupported
        }
        dropped(reason, exempt: exempt, cancel: false)
    }

    /// The connection is gone (or being cancelled). Every drop waits out a cooldown before the next
    /// pending connect, a drop after the link held included, as t:connect waits after a connection
    /// error:
    /// - a drop the pump gave as its answer to an unsupported request waits the base and isn't counted;
    /// - a restored link that drops before it is set up again reconnects at once (pumpx2: a pump drops a
    ///   link that authenticates again on top of an authenticated one);
    /// - anything else counts as a failure, so the wait doubles with each one in a row.
    func dropped(_ reason: DisconnectReason, exempt: Bool, cancel: Bool) {
        guard let connection = state.connection else { return }
        let restoredSetup = connection.adoptedFromRestore && connection.readyAt == nil
        if cancel { transport(.cancelConnection(connection.peripheralID)) }
        // On a first JPAKE pairing, a drop during authentication is how the pump answers a wrong code, as
        // Mobi reads it. One is retried, in case it was the radio; a second ends the pairing.
        if state.phase == .authenticating, case .jpake = state.target?.credentials {
            state.ladder.pairingDrops += 1
            if state.ladder.pairingDrops >= config.pairingDropsToFail {
                closeConnection(reason)
                setPhase(.failed(.pairingDropped))
                return
            }
        }
        let base = cooldownBase(reason)
        if !exempt && !restoredSetup { state.ladder.flaps += 1 }
        if !exempt && connection.readyAt != nil { state.ladder.readyDrops += 1 }
        closeConnection(reason)
        // After the close, so the report follows the drop that made it.
        if state.ladder.readyDrops >= config.unstableAfterDrops && !state.ladder.reportedUnstable {
            state.ladder.reportedUnstable = true
            emit(.connectionUnstable(drops: state.ladder.readyDrops))
        }
        if restoredSetup {
            startConnecting()
        } else if !exempt, connection.readyAt != nil, state.ladder.flaps == 1,
            config.policy(for: connection.identity.model).reconnectsAtOnceAfterDrop
        {
            // The first drop since the link held reconnects with no wait; another before it holds
            // climbs the ladder from here.
            startConnecting()
        } else {
            coolDown(base: base, failuresBefore: exempt ? 0 : state.ladder.flaps - 1)
        }
    }

    /// A connect that failed, or a rescan that found nothing.
    func flap(base: Double) {
        state.ladder.flaps += 1
        coolDown(base: base, failuresBefore: state.ladder.flaps - 1)
    }

    /// The base wait for a drop's error. Android's codes, which t:connect's bases are for, don't exist on
    /// iOS; a supervision timeout is the one both name.
    func cooldownBase(_ reason: DisconnectReason) -> Double {
        if case .linkLost(let error?) = reason, error.domain == "CBErrorDomain", error.code == 6 {
            return config.cooldownAfterTimeout
        }
        return config.cooldown
    }

    /// Waits `base` doubled for each failure before this one, up to the cap, then issues the pending
    /// connect. In the background the driver keeps the timer running with background time; if iOS ends it
    /// first, or gives none, the connect goes out then with the rest of the wait as its start delay
    /// (`backgroundTimeEnding`).
    func coolDown(base: Double, failuresBefore: Int) {
        let doubled = base * pow(2, Double(min(max(failuresBefore, 0), 30)))
        waitCooldown(until: now + min(doubled, config.cooldownCap))
    }

    /// Backs off until `until`, when the timer issues the pending connect. `backoffUntil` is kept with
    /// the timer so a connect issued early, in the background, can carry the rest as a start delay.
    func waitCooldown(until: LinkTime) {
        state.backoffUntil = until
        startTimer(.backoff, after: until - now)
        setPhase(.backingOff)
    }

    /// Closes the open connection: every queued request fails, the one on the wire becomes unknown, its
    /// timers stop, and the span is recorded.
    func closeConnection(_ reason: DisconnectReason) {
        guard let connection = state.connection else { return }
        state.connection = nil
        for pending in connection.queue { finish(pending, notSent: .connectionLost) }
        for inFlight in [connection.inFlight, connection.jumpedInFlight].compactMap({ $0 }) {
            guard let pending = inFlight.pending else { continue }
            if inFlight.orphaned {
                cancelTimer(.request(pending.request.id))
            } else {
                complete(pending.request.id, .unknown(.connectionLost))
            }
        }
        for errorReply in connection.settlingErrors {
            if let pending = errorReply.pending { complete(pending.request.id, .pumpError(errorReply.error)) }
        }
        for timer in [LinkTimer.establishment, .hold, .settle, .resubscribe] { cancelTimer(timer) }
        if state.phase == .authenticating { effects.append(.endAuthentication) }
        let span = ConnectionSpan(
            connectedAt: connection.connectedAt, closedAt: now, authenticated: connection.authenticatedAt != nil,
            held: connection.heldAt != nil, reason: reason, flapsAfter: state.ladder.flaps)
        state.telemetry.record(span, kept: config.spansKept, wasReady: connection.readyAt != nil)
        emit(.disconnected(reason, span))
    }

    // MARK: Setup

    func characteristicsDiscovered(_ present: Set<Characteristic>) {
        guard state.phase == .discovering, state.connection != nil else { return }
        state.connection?.present = present
        guard LinkReducer.requiredCharacteristics.isSubset(of: present) else {
            return dropped(.setupFailed, exempt: false, cancel: true)
        }
        for characteristic in ServiceUUID.notificationCharacteristics where present.contains(characteristic) {
            transport(.subscribe(characteristic))
        }
    }

    func subscription(_ characteristic: Characteristic, isNotifying: Bool, failed: Bool) {
        guard let connection = state.connection else { return }
        if failed && !connection.subscribed.contains(characteristic) {
            // Failing while being restored: the resubscribe deadline decides.
            guard !connection.resubscribing.contains(characteristic) else { return }
            // A first subscription that fails: a required one ends setup; an optional one isn't waited
            // for, and requests on it are refused rather than left waiting for a reply channel.
            if state.phase == .discovering, LinkReducer.requiredCharacteristics.contains(characteristic) {
                return dropped(.setupFailed, exempt: false, cancel: true)
            }
            state.connection?.unavailable.insert(characteristic)
            return dispatch()
        }
        if failed || !isNotifying {
            // A live subscription that reports a failure or stops notifying is a dead reply channel.
            state.connection?.subscribed.remove(characteristic)
            guard state.phase != .discovering, connection.subscribed.contains(characteristic) else { return }
            // A subscription can drop while the link stays up, with no disconnect. Re-subscribe, and
            // give up on the connection if it doesn't come back.
            if connection.resubscribing.isEmpty { startTimer(.resubscribe, after: config.establishmentTimeout) }
            state.connection?.resubscribing.insert(characteristic)
            transport(.subscribe(characteristic))
            return
        }
        state.connection?.subscribed.insert(characteristic)
        state.connection?.unavailable.remove(characteristic)
        if state.connection?.resubscribing.remove(characteristic) != nil,
            state.connection?.resubscribing.isEmpty == true
        {
            cancelTimer(.resubscribe)
        }
        if state.phase == .discovering,
            LinkReducer.requiredCharacteristics.isSubset(of: state.connection?.subscribed ?? []),
            let credentials = state.target?.credentials
        {
            state.connection?.requestsPaused = false
            setPhase(.authenticating)
            effects.append(.startAuthentication(credentials))
        }
        dispatch()
    }

    /// Writes a request the authenticator sends. Only an unsigned request on the authorization characteristic
    /// goes; anything else ends the authentication, so this path can't carry another command.
    func authenticationRequest(_ message: any Message) {
        guard state.phase == .authenticating, let connection = state.connection else { return }
        guard message.characteristic == .authorization, !message.signed, message.props.type == .request else {
            return authenticationFailed(rejected: false)
        }
        let txId = connection.nextTxId
        guard let packets = try? Packetize.packetize(message, txId: txId) else {
            return authenticationFailed(rejected: false)
        }
        state.connection?.nextTxId = txId &+ 1
        transport(.write(message.characteristic, packets.map { $0.build() }))
    }

    func authenticated(key: [UInt8], derivedSecret: [UInt8]?) {
        guard state.phase == .authenticating, state.connection != nil else { return }
        effects.append(.endAuthentication)
        state.connection?.authKey = key
        state.connection?.authenticatedAt = now
        if let derivedSecret, case .jpake = state.target?.credentials {
            state.target?.credentials = .jpakeResume(derivedSecret: derivedSecret)
            emit(.paired(.jpakeResume(derivedSecret: derivedSecret)))
        }
        state.connection?.handshake = LinkReducer.handshakeReads()
        setPhase(.handshaking)
        sendNextHandshakeRead()
    }

    func authenticationFailed(rejected: Bool) {
        guard state.phase == .authenticating, let id = state.connection?.peripheralID else { return }
        if rejected {
            closeConnection(.authenticationFailed(rejected: true))
            transport(.cancelConnection(id))
            setPhase(.failed(.authenticationRejected))
        } else {
            dropped(.authenticationFailed(rejected: false), exempt: false, cancel: true)
        }
    }

    func failHandshake() {
        dropped(.handshakeFailed, exempt: false, cancel: true)
    }

    func becomeReady() {
        guard let connection = state.connection else { return }
        state.connection?.readyAt = now
        state.lastIdentity = connection.identity
        cancelTimer(.establishment)
        // An optional characteristic whose first subscription iOS never answered is neither subscribed nor
        // unavailable, so a request on it would be taken and never sent: `dispatch` waits for the
        // subscription, and a request's deadline starts only when it goes out. A stuck control request
        // would hold up everything behind it, a cancel included. By now the writes issued after the
        // subscriptions (authentication, the handshake) have been answered, so one still unanswered is
        // taken as unavailable and requests on it are refused; a confirmation that comes later makes it
        // available again.
        let unanswered = connection.present.filter {
            ServiceUUID.notificationCharacteristics.contains($0) && !connection.subscribed.contains($0)
                && !connection.resubscribing.contains($0)
        }
        state.connection?.unavailable.formUnion(unanswered)
        // Asked once more, so a subscription whose first request was lost can still come back.
        for characteristic in ServiceUUID.notificationCharacteristics where unanswered.contains(characteristic) {
            transport(.subscribe(characteristic))
        }
        startTimer(.hold, after: policy.holdWindow)
        state.telemetry.becameReady(at: now)
        setPhase(.ready)
        emit(.ready(connection.identity))
        // Notices that came during the handshake weren't cleared, and the pump may still hold bits from
        // the last connection: t:connect clears once right after authenticating.
        clearQualifyingEvents()
        dispatch()
    }

    /// Writes zero to the qualifying-events characteristic, as t:connect does after each notice it
    /// handles. Never while a signed write is on the wire: the clear is owed then, and goes as soon as the
    /// write's reply, failure or deadline frees it (`dispatch`), so a bit the pump keeps set until cleared
    /// can't hide the next notice of its kind.
    func clearQualifyingEvents() {
        guard let connection = state.connection, state.phase == .ready,
            connection.present.contains(.qualifyingEvents)
        else { return }
        if connection.inFlight?.message.signed == true || connection.jumpedInFlight?.message.signed == true {
            state.connection?.qualifyingEventsClearOwed = true
            return
        }
        state.connection?.qualifyingEventsClearOwed = false
        transport(.write(.qualifyingEvents, [[0, 0, 0, 0]]))
    }

    // MARK: Inbound

    func notified(_ characteristic: Characteristic, _ bytes: [UInt8]) {
        guard let connection = state.connection else { return }
        if characteristic == .qualifyingEvents {
            // A raw 4-byte bitmap, not a framed message (upstream `QualifyingEvent.fromRawBtBytes`).
            let events = QualifyingEvent.decode(bytes)
            guard !events.isEmpty else { return }
            emit(.qualifyingEvents(events))
            // Bit 19 pauses the queue until the next notice without it, as Tandem's Mobi app does.
            var resumed = false
            if policy.pausesOnBit19 {
                let paused = events.contains(.pumpCommunicationsSuspended)
                resumed = connection.requestsPaused && !paused
                state.connection?.requestsPaused = paused
            }
            // Cleared once the link is ready (before that only the handshake's writes go out; becoming
            // ready clears what came meanwhile).
            clearQualifyingEvents()
            if resumed { dispatch() }
            return
        }
        var reassembler = connection.reassembly[characteristic] ?? PacketReassembler()
        let frame = reassembler.ingest(bytes)
        state.connection?.reassembly[characteristic] = reassembler
        if let frame { received(frame, on: characteristic) }
    }

    func received(_ frame: [UInt8], on characteristic: Characteristic) {
        guard let connection = state.connection, frame.count >= 2 else { return }
        if characteristic == .authorization, state.phase == .authenticating {
            effects.append(.authenticationFrame(frame))
            return
        }
        if let inFlight = connection.inFlight, matches(frame, on: characteristic, inFlight) {
            state.connection?.inFlight = nil
            return replied(frame, on: characteristic, inFlight)
        }
        if let jumped = connection.jumpedInFlight, matches(frame, on: characteristic, jumped) {
            state.connection?.jumpedInFlight = nil
            return replied(frame, on: characteristic, jumped)
        }
        if let parsed = parse(frame, on: characteristic) {
            emit(.unsolicited(reply(parsed, on: characteristic)))
        }
    }

    /// Whether `frame` answers the request on the wire: same characteristic, the expected reply or an
    /// op-77, and the echoed txId. The txId is required even when the model is unknown: after a timeout
    /// frees the slot, a late reply (an authenticated op-77 above all) must not answer the next request.
    /// On iOS every app subscribed to the pump gets its replies, so on a pump whose policy says so an
    /// op-77 must also name this request's opcode in its first byte. A t:slim echoes the txId; that a Mobi
    /// does is the bytes jwoglom's driver matches on.
    func matches(_ frame: [UInt8], on characteristic: Characteristic, _ inFlight: InFlight) -> Bool {
        guard characteristic == inFlight.characteristic, frame[1] == inFlight.txId else { return false }
        let opCode = frame[0]
        if opCode == inFlight.message.props.responseOpCode { return true }
        guard opCode == ErrorResponse.props.opCode else { return false }
        guard policy.errorNamesRequest else { return true }
        return frame.count > 3 && frame[3] == inFlight.message.opCode
    }

    /// Parses a frame, verifying a signed reply's trailer as the pump's policy requires.
    func parse(_ frame: [UInt8], on characteristic: Characteristic) -> ResponseParser.Parsed? {
        try? ResponseParser.parse(
            frame: frame, characteristic: characteristic, authenticationKey: state.connection?.authKey ?? [],
            requireSignature: policy.requiresSignedReplies)
    }

    /// The reply for `inFlight`, as its own message when its opcode is shared (`SharedOpcodeRequest`).
    func reply(_ parsed: ResponseParser.Parsed, on characteristic: Characteristic, _ inFlight: InFlight? = nil)
        -> LinkReply
    {
        var message = parsed.message
        if let inFlight, let shared = type(of: inFlight.message) as? any SharedOpcodeRequest.Type {
            message = shared.ownReply(from: message)
        }
        return LinkReply(
            characteristic: characteristic, txId: parsed.txId, message: message,
            signedPumpTime: parsed.signedPumpTime, unverifiedSignature: parsed.unverifiedSignature)
    }

    func replied(_ frame: [UInt8], on characteristic: Characteristic, _ inFlight: InFlight) {
        let parsed = parse(frame, on: characteristic)
        guard let pending = inFlight.pending else { return handshakeReplied(parsed) }
        if inFlight.orphaned {
            // Its caller is gone, but what the reply means for the pump (probing, a drop to come) isn't,
            // and an authenticated answer to a cancelled signed write is the one definite outcome.
            let late: RequestResult
            if let parsed, !(parsed.message is UnverifiedErrorResponse), isFreshEnough(parsed, inFlight) {
                followClockChange(parsed, inFlight)
                if let error = parsed.message as? ErrorResponse {
                    late = .pumpError(error)
                    settle(after: error, pending: nil, untested: pending.untested, inFlight)
                } else {
                    late = .reply(reply(parsed, on: characteristic, inFlight))
                }
            } else {
                late = .unknown(.invalidReply)
            }
            emit(.cancelledRequestAnswered(pending.request.id, late))
            return dispatch()
        }
        let id = pending.request.id
        guard let parsed else {
            complete(id, .unknown(.invalidReply))
            return dispatch()
        }
        if let unverified = parsed.message as? UnverifiedErrorResponse {
            // Anyone on the link can write a CRC-valid frame; this isn't a refusal.
            complete(id, .unknown(.unverifiedError(unverified.reason)))
            startSettleWindow()
            return
        }
        // A replayed signed reply must never pass for a fresh one: an old op-77 taken as this write's refusal
        // could hide a bolus that went. A t:slim at API 4.0 refuses some signed writes (ChangeTimeDate,
        // DismissNotification) with an authentic op-77 whose trailer time is hours off its clock (the
        // DismissNotification one also carried error code 0); that lands here too, so the write's outcome
        // stays unknown, and the pump's history (a TIPS error record) is what says why.
        if !isFreshEnough(parsed, inFlight) {
            complete(id, .unknown(.staleSignedReply))
            return dispatch()
        }
        if let error = parsed.message as? ErrorResponse {
            cancelTimer(.request(id))
            return settle(after: error, pending: pending, untested: pending.untested, inFlight)
        }
        if let time = parsed.message as? TimeSinceResetResponse {
            state.connection?.clock = PumpClock(pumpTime: time.currentTime, receivedAt: now)
        }
        followClockChange(parsed, inFlight)
        if pending.untested || !isRecordedSupported(pending.request.key) {
            recordEvidence(.supported, for: pending.request.key, note: "answered")
        }
        complete(id, .reply(reply(parsed, on: characteristic, inFlight)))
        dispatch()
    }

    func handshakeReplied(_ parsed: ResponseParser.Parsed?) {
        guard let message = parsed?.message else { return failHandshake() }
        switch message {
        case let api as ApiVersionResponse:
            state.connection?.identity.apiVersion = ApiVersion(major: api.majorVersion, minor: api.minorVersion)
        case let version as PumpVersionResponse:
            state.connection?.identity.unit = PumpUnit(version)
            state.connection?.identity.reportedModelNumber = version.modelNum
        case let time as TimeSinceResetResponse:
            state.connection?.clock = PumpClock(pumpTime: time.currentTime, receivedAt: now)
        default:
            return failHandshake()  // an op-77 or anything else: the link can't be trusted to be set up
        }
        sendNextHandshakeRead()
    }

    /// Whether a reply to `inFlight` passes the freshness check: always for an unsigned request, and for a
    /// signed one when its trailer verified and its time fits. A trailer that didn't verify reaches here
    /// only on a pump whose policy doesn't require it (a Mobi): its time can't be trusted, so it isn't read,
    /// and the reply is marked unverified instead.
    func isFreshEnough(_ parsed: ResponseParser.Parsed, _ inFlight: InFlight) -> Bool {
        guard inFlight.message.signed else { return true }
        if parsed.unverifiedSignature { return true }
        return isFresh(parsed.signedPumpTime, inFlight)
    }

    /// A verified signed reply carries the pump's own time (pumpx2's captures show it a few seconds
    /// after the request's stamp). One older than the request, or newer than the pump can be now, is
    /// not this request's reply: a replay after txIds wrap would be. Upstream doesn't check this.
    func isFresh(_ signedPumpTime: UInt32?, _ inFlight: InFlight) -> Bool {
        guard let replyTime = signedPumpTime.map(Double.init), let atSend = inFlight.pumpTimeAtSend,
            let clock = state.connection?.clock
        else { return false }
        let slack = config.signedReplyClockSlack
        if replyTime >= atSend - slack && replyTime <= clock.estimate(at: now) + slack { return true }
        // A clock change answers from the clock it set: Tandem's Mobi app's capture has the reply's trailer
        // time equal to the time it sent. So it is fresh from the time asked for, plus what has passed since.
        guard let change = inFlight.message as? ChangeTimeDateRequest else { return false }
        let asked = Double(change.tandemEpochTime)
        return replyTime >= asked - slack && replyTime <= asked + (clock.estimate(at: now) - atSend) + slack
    }

    /// After the pump takes a clock change, its replies are stamped from the new clock, and requests are
    /// signed with the clock last read: follow it, or every later signed reply reads as stale (a time zone
    /// change moves it by hours). A verified reply's own time is the new clock. An unverified one's time
    /// can't be trusted, so the clock follows the time asked for: if that reply was forged, later replies
    /// read as stale and their outcomes unknown, never the other way round.
    func followClockChange(_ parsed: ResponseParser.Parsed, _ inFlight: InFlight) {
        guard let change = inFlight.message as? ChangeTimeDateRequest,
            let reply = parsed.message as? ChangeTimeDateResponse, reply.accepted,
            let clock = state.connection?.clock, let atSend = inFlight.pumpTimeAtSend
        else { return }
        let newTime: Double
        if !parsed.unverifiedSignature, let signed = parsed.signedPumpTime {
            newTime = Double(signed)
        } else {
            newTime = Double(change.tandemEpochTime) + max(0, clock.estimate(at: now) - atSend)
        }
        state.connection?.clock = PumpClock(pumpTime: UInt32(clamping: Int64(newTime.rounded(.down))), receivedAt: now)
    }

    // MARK: op-77

    /// Holds an op-77's verdict for the settle window: nothing else is sent, and a drop inside it is the
    /// pump's answer to this error.
    func settle(after error: ErrorResponse, pending: Pending?, untested: Bool, _ inFlight: InFlight) {
        if untested && !inFlight.message.signed { stopProbing() }
        // With a cancel out beside another request, both can draw an op-77 inside one window. The earlier
        // one keeps waiting beside this one, so a drop inside its window still answers it.
        state.connection?.settlingErrors.append(
            ErrorReply(
                key: MessageKey(inFlight.message), error: error, pending: pending, untested: untested,
                signed: inFlight.message.signed, settleUntil: now + config.errorSettleWindow,
                countsForCommand: !SupportMatrix.isMalfunctionAcknowledgement(inFlight.message)
                    && !alwaysSent(inFlight.message)))
        startSettleWindow()
    }

    func startSettleWindow() {
        state.connection?.settleUntil = now + config.errorSettleWindow
        startTimer(.settle, after: config.errorSettleWindow)
    }

    /// The first probe that draws an op-77 ends probing on this connection (owner, 2026-10-31); untested
    /// reads still queued are refused.
    func stopProbing() {
        guard let connection = state.connection, !connection.probingStopped else { return }
        state.connection?.probingStopped = true
        let stopped = connection.queue.filter { $0.untested && !$0.request.message.signed }
        state.connection?.queue.removeAll { $0.untested && !$0.request.message.signed }
        for pending in stopped { complete(pending.request.id, .notSent(.probeStopped)) }
    }

    /// The settle window passed with the link up: classify the op-77, then send what waits, unless the
    /// caller sends it itself (`catchUp`).
    func settleWindowPassed(dispatching: Bool = true) {
        state.connection?.settleUntil = nil
        cancelTimer(.settle)
        let settling = state.connection?.settlingErrors ?? []
        state.connection?.settlingErrors = []
        // Oldest first, and a retry goes ahead of what was already queued, in the order the errors came.
        let retries = settling.compactMap { resolve($0) }
        state.connection?.queue.insert(contentsOf: retries, at: 0)
        if dispatching { dispatch() }
    }

    /// Classifies an op-77 whose verdict waited with the link up: BAD_OPCODE records the command
    /// unsupported, and the undefined code counts toward sitting out. Returns the request again when it's a
    /// read with attempts left, for the caller to queue; otherwise its request gets the error.
    func resolve(_ errorReply: ErrorReply) -> Pending? {
        let code = errorReply.error.errorCodeId
        var retry: Pending?
        switch code {
        case _ where !errorReply.countsForCommand:
            break  // a malfunction acknowledgement's, or one that stops insulin: its own answer only
        case 6:
            // BAD_OPCODE: the pump says the command isn't there.
            recordEvidence(.unsupported, for: errorReply.key, note: "op-77 BAD_OPCODE")
        case 0:
            // Undefined (P1 answers this way): ambiguous without a drop. A bounded retry, then the
            // command sits out the rest of the connection.
            if countUndefinedError(errorReply.key) { retry = retryable(errorReply) }
        default:
            // Transient (CRC, txId, buffer, auth): a bounded retry for a read.
            retry = retryable(errorReply)
        }
        if retry == nil, let pending = errorReply.pending {
            complete(pending.request.id, .pumpError(errorReply.error))
        }
        return retry
    }

    /// The request again, if it may be retried: a supported read with attempts left. A probe isn't: the
    /// first op-77 a probe draws ends probing on the connection, its own retry included.
    func retryable(_ errorReply: ErrorReply) -> Pending? {
        guard !errorReply.signed, !errorReply.untested, var pending = errorReply.pending, pending.attemptsLeft > 0
        else { return nil }
        pending.attemptsLeft -= 1
        pending.previousError = errorReply.error
        return pending
    }

    /// Ends a request that never went out this time. One that went out before and drew an op-77 (a
    /// queued retry) reports that answer instead, since it did reach the pump.
    func finish(_ pending: Pending, notSent reason: NotSentReason) {
        if let previous = pending.previousError {
            complete(pending.request.id, .pumpError(previous))
        } else {
            complete(pending.request.id, .notSent(reason))
        }
    }

    /// Counts an undefined-code error for `key`; returns whether it's still within the retry budget.
    /// Past it, the command sits out: the connection when the link stayed up, and until `retest` or
    /// another pump when the link dropped after it (otherwise a read the pump answers that way and drops
    /// after would cost every connection, and the link would never hold).
    @discardableResult
    func countUndefinedError(_ key: MessageKey, droppedLink: Bool = false) -> Bool {
        if droppedLink {
            let count = (state.undefinedErrorDrops[key] ?? 0) + 1
            state.undefinedErrorDrops[key] = count
            guard count > config.readRetries else { return true }
            state.sittingOutAfterDrops.insert(key)
            return false
        }
        guard state.connection != nil else { return false }
        let count = (state.connection?.undefinedErrors[key] ?? 0) + 1
        state.connection?.undefinedErrors[key] = count
        guard count > config.readRetries else { return true }
        state.connection?.sittingOut.insert(key)
        return false
    }

    func isRecordedSupported(_ key: MessageKey) -> Bool {
        guard let identity = state.connection?.identity else { return true }
        let entry = state.support.entry(
            for: key, unit: identity.unit, model: identity.model, apiVersion: identity.apiVersion)
        return entry.status == .supported
    }

    func recordEvidence(_ result: SupportEvidence.Result, for key: MessageKey, note: String) {
        guard let unit = state.connection?.identity.unit else { return }
        state.support.record(result, for: key, on: unit, note: note, at: date)
        emit(.supportMatrixChanged(state.support))
    }

    // MARK: Failures and timers

    /// A write the pump didn't acknowledge. A request of several packets can report several failures,
    /// so it's matched by txId: a later failure of the same request mustn't land on the next one.
    func writeFailed(_ characteristic: Characteristic, txId: UInt8?) {
        guard let connection = state.connection else { return }
        if state.phase == .authenticating, characteristic == .authorization {
            return authenticationFailed(rejected: false)
        }
        // A failure that names no txId can't be told apart between two requests out on one characteristic,
        // so it ends both: their outcome is unknown either way.
        var failed: [InFlight] = []
        if let jumped = connection.jumpedInFlight, jumped.characteristic == characteristic,
            txId == nil || txId == jumped.txId
        {
            state.connection?.jumpedInFlight = nil
            failed.append(jumped)
        }
        if let inFlight = connection.inFlight, inFlight.characteristic == characteristic,
            txId == nil || txId == inFlight.txId
        {
            state.connection?.inFlight = nil
            guard inFlight.pending != nil else { return failHandshake() }
            failed.append(inFlight)
        }
        guard !failed.isEmpty else { return }
        for inFlight in failed where !inFlight.orphaned {
            if let pending = inFlight.pending { complete(pending.request.id, .unknown(.writeFailed)) }
        }
        dispatch()
    }

    func timerFired(_ timer: LinkTimer) {
        switch timer {
        case .backoff:
            guard state.phase == .backingOff else { return }
            state.backoffUntil = nil  // waited out
            startConnecting()
        case .scan:
            guard case .scanning(let forPairing) = state.phase else { return }
            transport(.stopScan)
            if forPairing {
                state.wantsPairingScan = false
                state.pairingCandidates = [:]
                state.pairingTimerStopped = false
                setPhase(.failed(.pumpNotFound))
            } else {
                flap(base: config.cooldown)  // a rescan never resets the ladder
            }
        case .establishment:
            switch state.phase {
            case .discovering, .authenticating, .handshaking:
                dropped(.establishmentTimedOut, exempt: false, cancel: true)
            default: break
            }
        case .hold:
            holdReached(at: now)
        case .settle:
            if state.connection?.settleUntil != nil { settleWindowPassed() }
        case .resubscribe:
            guard let lost = state.connection?.resubscribing.first else { return }
            dropped(.subscriptionLost(lost), exempt: false, cancel: true)
        case .request(let id):
            requestDeadline(id)
        }
    }

    /// The link stayed ready for the hold window: it held. The ladder resets only here (an
    /// authenticated hold), and probes may run.
    func holdReached(at time: LinkTime, dispatching: Bool = true) {
        guard state.phase == .ready, state.connection?.heldAt == nil else { return }
        cancelTimer(.hold)
        state.connection?.heldAt = time
        state.ladder.flaps = 0
        state.ladder.readyDrops = 0
        if state.ladder.reportedUnstable {
            state.ladder.reportedUnstable = false
            emit(.connectionRestored)
        }
        if dispatching { dispatch() }
    }

    func requestDeadline(_ id: RequestID) {
        guard let connection = state.connection else { return }
        if let inFlight = connection.inFlight, inFlight.pending?.request.id == id {
            state.connection?.inFlight = nil
            if !inFlight.orphaned { effects.append(.complete(id, .unknown(.timedOut))) }
            dispatch()
        } else if let jumped = connection.jumpedInFlight, jumped.pending?.request.id == id {
            state.connection?.jumpedInFlight = nil
            if !jumped.orphaned { effects.append(.complete(id, .unknown(.timedOut))) }
            dispatch()
        }
    }
}

extension ConnectionTelemetry {
    mutating func record(_ span: ConnectionSpan, kept: Int, wasReady: Bool) {
        spans.append(span)
        if spans.count > kept { spans.removeFirst(spans.count - kept) }
        disconnects += 1
        closedUptime += span.duration
        if wasReady { downSince = span.closedAt }
    }

    mutating func becameReady(at now: LinkTime) {
        if let downSince { lastReconnectDuration = now - downSince }
        downSince = nil
    }
}
