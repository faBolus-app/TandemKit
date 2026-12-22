import Foundation
import TandemMessages

/// Everything the link knows. Per-connection state lives in `connection`, which is replaced on every
/// connect and dropped on every disconnect, so nothing from one connection can leak into the next.
public struct LinkState: Sendable {
    public internal(set) var config: LinkConfiguration
    public internal(set) var phase: LinkPhase = .idle
    public internal(set) var target: PumpTarget?
    public internal(set) var power: BluetoothPower = .unknown
    /// Whether the app is in the foreground. Starts false: an app relaunched in the background may never
    /// be told.
    public internal(set) var appActive = false
    public internal(set) var support = SupportMatrix()
    public internal(set) var ladder = ReconnectLadder()
    public internal(set) var telemetry = ConnectionTelemetry()
    /// Commands past the retry budget for the undefined error code, not sent until they come back. One the
    /// pump answered that way on a link that stayed up sits out the connection, so a read it fumbled (IOB,
    /// the alerts, history) is tried again on the next one. One it answered that way and then dropped the
    /// link after sits out on that pump until `retest`, because each try costs the connection.
    public var sittingOut: Set<MessageKey> { (connection?.sittingOut ?? []).union(sittingOutAfterDrops) }
    /// Undefined-code errors the link dropped after, per command, toward `sittingOutAfterDrops`: the
    /// record of the pump the caller last connected to.
    var undefinedErrorDrops: [MessageKey: Int] {
        get { dropsRecordedOn.flatMap { drops[$0]?.counts } ?? [:] }
        set { updateDrops { $0.counts = newValue } }
    }
    var sittingOutAfterDrops: Set<MessageKey> {
        get { dropsRecordedOn.flatMap { drops[$0]?.sittingOut } ?? [] }
        set { updateDrops { $0.sittingOut = newValue } }
    }
    /// The pump whose drop record applies: the one the caller last connected to. Kept apart from `target`,
    /// which `stop` and a pairing scan clear, so connecting to the same pump again doesn't send it a read
    /// already known to drop its link.
    var dropsRecordedOn: UUID?
    /// Each pump's drop record, so trying another pump (a pairing that fails, a pump of an unsupported
    /// model) doesn't forget the paired one's. Diagnostics-sized: only the `dropRecordsKept` pumps recorded
    /// last are kept, and a pump with nothing recorded takes no slot.
    private(set) var drops: [UUID: DropRecord] = [:]
    private var dropOrder: [UUID] = []
    static let dropRecordsKept = 4

    struct DropRecord: Sendable {
        var counts: [MessageKey: Int] = [:]
        var sittingOut: Set<MessageKey> = []
    }

    private mutating func updateDrops(_ change: (inout DropRecord) -> Void) {
        guard let id = dropsRecordedOn else { return }
        var record = drops[id] ?? DropRecord()
        change(&record)
        dropOrder.removeAll { $0 == id }
        guard !record.counts.isEmpty || !record.sittingOut.isEmpty else {
            drops[id] = nil
            return
        }
        drops[id] = record
        dropOrder.append(id)
        while dropOrder.count > Self.dropRecordsKept { drops[dropOrder.removeFirst()] = nil }
    }
    /// The open connection, from `connected` to its disconnect.
    public internal(set) var connection: Connection?
    /// Peripherals iOS handed back on relaunch, until the target is known and Bluetooth is on.
    var restored: [RestoredPeripheral] = []
    /// When the running reconnect cooldown ends, so a connect issued before then in the background can
    /// carry the rest of it as a start delay. Cleared when the cooldown's timer fires or a connection opens.
    var backoffUntil: LinkTime?
    /// The pending connect out carries a start delay.
    var pendingConnectDelayed = false
    /// The pending connect the link cancelled last. CoreBluetooth may answer that cancel with a
    /// `didFailToConnect`, which isn't the pump failing: the first one for this pump within
    /// `CancelledConnect.answerWindow` isn't counted.
    var cancelledPendingConnect: CancelledConnect?
    /// CoreBluetooth refused a start delay (`CBError.invalidParameters`), so background connects go out
    /// plain, at once, as before the delay was used.
    var startDelayUnsupported = false
    /// A pairing scan was asked for while Bluetooth was off.
    var wantsPairingScan = false
    /// The pumps a pairing scan listed, by their last sighting stronger than the floor, with what each one
    /// advertised. A `discovered` event comes when a pump is new, its signal moved, or its advertised step
    /// changed; read the candidate here for the step.
    public internal(set) var pairingCandidates: [UUID: PairingCandidate] = [:]
    /// The pairing scan's timer was stopped by a pump taking a pairing.
    var pairingTimerStopped = false
    /// The identity from the last connection that reached ready, kept after it closes.
    public internal(set) var lastIdentity: PumpIdentity?

    public init(config: LinkConfiguration = LinkConfiguration()) {
        self.config = config
    }

    /// Whether requests can be submitted.
    public var isReady: Bool { phase == .ready }

    /// The hold window of the pump at hand: the open connection's model, else the target's.
    public var holdWindow: Double { config.policy(for: connection?.identity.model ?? target?.model).holdWindow }
}

/// The failures in a row that double the reconnect cooldown: drops (one after the link held included)
/// and failed connects. It resets only after an authenticated hold, or when the caller connects afresh;
/// a rescan never resets it. t:connect resets on every connect instead, which on iOS, where a pending
/// connect doesn't fail, would leave a pump that connects and drops at once retried at the base forever.
public struct ReconnectLadder: Sendable, Equatable {
    /// Failures in a row since the link last held.
    public internal(set) var flaps = 0
    /// Drops of an authenticated link since the link last held, toward `connectionUnstable`. Unlike `flaps`,
    /// failed connects and empty rescans don't count.
    public internal(set) var readyDrops = 0
    /// Whether `connectionUnstable` was reported and not yet followed by `connectionRestored`.
    public internal(set) var reportedUnstable = false
    /// Drops during authentication of a first JPAKE pairing, toward `LinkFailure.pairingDropped`.
    public internal(set) var pairingDrops = 0

    public init() {}
}

struct CancelledConnect: Sendable, Equatable {
    var peripheralID: UUID
    var at: LinkTime
    /// How long after a cancel a connect failure is taken as its answer. Guess: CoreBluetooth answers a
    /// cancel at once if at all, and a bound keeps a cancel it never answers from hiding a later failure.
    static let answerWindow: Double = 5
}

/// One connection's record, opened at `connected` and closed at its disconnect.
public struct ConnectionSpan: Sendable, Equatable {
    public var connectedAt: LinkTime
    public var closedAt: LinkTime
    public var authenticated: Bool
    /// Whether it reached ready and stayed up for the hold window.
    public var held: Bool
    public var reason: DisconnectReason
    /// Flaps in a row after this connection closed.
    public var flapsAfter: Int

    public var duration: Double { closedAt - connectedAt }
}

/// Connection telemetry, kept by the state machine itself so connects and disconnects always pair up
/// and the numbers can be compared (the old counters couldn't: "190 connects" with 14 minutes of
/// uptime and no way to tell why).
public struct ConnectionTelemetry: Sendable, Equatable {
    /// The latest closed connections, oldest first.
    public internal(set) var spans: [ConnectionSpan] = []
    /// Pending connects issued; each ends in a connect, a failed connect, or still pending.
    public internal(set) var connectAttempts = 0
    public internal(set) var failedConnects = 0
    public internal(set) var connects = 0
    public internal(set) var disconnects = 0
    /// Summed from closed spans.
    public internal(set) var closedUptime: Double = 0
    /// When the link last went from ready to down, until it's ready again.
    public internal(set) var downSince: LinkTime?
    /// The last time from a drop to ready again.
    public internal(set) var lastReconnectDuration: Double?

    public init() {}

    /// Uptime including the open connection.
    public func uptime(openSince: LinkTime?, now: LinkTime) -> Double {
        closedUptime + (openSince.map { now - $0 } ?? 0)
    }
}

/// The open connection.
public struct Connection: Sendable {
    public internal(set) var peripheralID: UUID
    public internal(set) var connectedAt: LinkTime
    public internal(set) var identity: PumpIdentity
    /// Characteristics the pump service exposes. Optional ones may be missing on old firmware.
    public internal(set) var present: Set<Characteristic> = []
    /// Subscriptions the pump confirmed.
    public internal(set) var subscribed: Set<Characteristic> = []
    /// Present characteristics whose first subscription failed; requests on them are refused.
    public internal(set) var unavailable: Set<Characteristic> = []
    var reassembly: [Characteristic: PacketReassembler] = [:]
    /// Next transaction id. pumpx2 starts every connection at 0.
    var nextTxId: UInt8 = 0
    /// Set once the handshake confirms the pairing.
    var authKey: [UInt8]?
    public internal(set) var authenticatedAt: LinkTime?
    public internal(set) var readyAt: LinkTime?
    /// Set when the hold window passed while ready.
    public internal(set) var heldAt: LinkTime?
    public internal(set) var clock: PumpClock?
    /// The handshake reads still to send, in order.
    var handshake: [any Message] = []
    /// Requests waiting to go out, oldest first.
    var queue: [Pending] = []
    var inFlight: InFlight?
    /// A cancel written while `inFlight` still waits for its reply, on a pump whose policy has a cancel
    /// jump the queue.
    var jumpedInFlight: InFlight?
    /// The pump asked for requests to wait (a notice with bit 19), on a pump whose policy honours it:
    /// nothing more is written until a notice without the bit. Per connection, so a disconnect ends it;
    /// authenticating ends it too.
    public internal(set) var requestsPaused = false
    /// Nothing is sent before this, after an op-77 (`errorSettleWindow`).
    var settleUntil: LinkTime?
    /// The op-77s whose verdicts wait, oldest first, so a drop inside the window can be tied to each one
    /// still in its own. Two at most: with a cancel out beside another request, both can draw one.
    var settlingErrors: [ErrorReply] = []
    /// Set when a probe on this connection drew an op-77; untested reads are refused after that.
    public internal(set) var probingStopped = false
    /// Undefined-code errors per command on this connection with the link staying up, toward `sittingOut`.
    var undefinedErrors: [MessageKey: Int] = [:]
    public internal(set) var sittingOut: Set<MessageKey> = []
    /// Adopted from state restoration rather than connected by this process.
    public internal(set) var adoptedFromRestore = false
    /// A dropped subscription being restored.
    var resubscribing: Set<Characteristic> = []
    /// A qualifying-events notice came while a signed write was on the wire, so its clear waits for the
    /// wire to free.
    var qualifyingEventsClearOwed = false
}

/// A request waiting to go out.
struct Pending: Sendable {
    var request: LinkRequest
    /// Untested on this pump: it goes alone, after the link held (a probe for a read).
    var untested: Bool
    var attemptsLeft: Int
    /// Waits for the link to hold before it goes: an untested command, and a developer write whatever this app
    /// has recorded about it. Unlike `untested`, it changes nothing about how a reply counts as evidence.
    var waitsForHold: Bool
    /// The op-77 an earlier attempt drew, for a queued retry.
    var previousError: ErrorResponse?
}

/// The one request on the wire.
struct InFlight: Sendable {
    /// nil for a handshake read.
    var pending: Pending?
    var message: any Message
    var txId: UInt8
    /// The pump time estimated when it was sent, for the signed-reply freshness check.
    var pumpTimeAtSend: Double?
    /// The caller cancelled it after it went out: its reply is awaited only to keep the slot busy, so a
    /// late reply can't be taken for the next request's.
    var orphaned = false

    var characteristic: Characteristic { message.characteristic }
}

/// An op-77 reply whose verdict waits for the settle window, because a drop inside it changes what the
/// reply means.
struct ErrorReply: Sendable {
    var key: MessageKey
    var error: ErrorResponse
    var pending: Pending?
    var untested: Bool
    var signed: Bool
    /// When this op-77's own settle window ends: a drop before it is the pump's answer to it.
    var settleUntil: LinkTime
    /// Whether this op-77 is evidence about the command (`key`). A malfunction acknowledgement shares
    /// DismissNotification's opcode with the kinds a Mobi is on record taking; its refusal is its own answer
    /// and never marks the command unsupported or makes it sit out. Nor does one to a request
    /// that stops insulin: the next is always sent.
    var countsForCommand = true
}
