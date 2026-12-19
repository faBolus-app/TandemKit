import Foundation
import TandemMessages

// The connection state machine's vocabulary. `LinkReducer.reduce(_:_:)` turns a `LinkState` and a
// `LinkInput` into a new state and `[LinkEffect]`; nothing here imports CoreBluetooth, so every
// transition runs in a plain unit test. `PumpConnection` (TandemBLE) performs the effects.
//
// Each number with no pump observation behind it says "guess".

/// Seconds on a monotonic clock that keeps counting while the phone sleeps (`ContinuousClock`). Only
/// differences between two values mean anything.
public typealias LinkTime = Double

// MARK: Configuration

/// Timings and limits. Every default is either copied from the old client or marked a guess.
public struct LinkConfiguration: Sendable, Equatable {
    /// The wait before reconnecting after a drop or a failed connect, as t:connect waits: a base set by
    /// the error, doubled for each failure in a row before it (`ReconnectLadder.flaps`), up to
    /// `cooldownCap`. Reconnecting never stops. t:connect's bases are for Android's error codes; these are
    /// CoreBluetooth's nearest (`LinkReducer`'s cooldown base), a guess until a range-edge bench.
    public var cooldown: Double = 1
    /// The base after a supervision timeout (`CBError.connectionTimeout`), the drop at the edge of range:
    /// t:connect's for Android's link-layer timeout.
    public var cooldownAfterTimeout: Double = 3
    /// The base after a connect that failed (`didFailToConnect`): t:connect's for Android's generic
    /// error, which is how a connect fails there.
    public var cooldownAfterFailedConnect: Double = 10
    public var cooldownCap: Double = 30
    /// Drops of an authenticated link, in a row with no hold between, before `connectionUnstable` is reported.
    /// A connect that fails or a rescan that finds nothing isn't one: that's a pump out of reach, which the
    /// caller already tells from the link being down, not a link that keeps coming back and going. Guess.
    public var unstableAfterDrops = 3
    /// Drops during authentication of a first JPAKE pairing that end it as `pairingDropped`: one retry for
    /// the radio, then the code is taken as wrong. Guess, from Mobi taking one drop there as a wrong code.
    public var pairingDropsToFail = 2
    /// From `connected` to ready (services, subscriptions, authentication, handshake). The old
    /// client's establishment bound.
    public var establishmentTimeout: Double = 30
    /// How long a scan for a known pump runs before it counts as a flap (the old client's bound).
    public var scanTimeout: Double = 30
    /// A pairing scan stops and fails as `pumpNotFound` after this long, pumps listed or not, unless the
    /// strongest pump found advertises that it is accepting connections first (Mobi's pump timer). Only
    /// then does the scan run on until it is stopped or a pump is picked.
    public var pairingScanTimeout: Double = 120
    /// A pump this weak or weaker isn't listed for pairing (Mobi and t:connect: -75 dBm). CoreBluetooth's
    /// 127, signal unknown, passes, as Mobi's does.
    public var pairingRSSIFloor = -75
    /// A listed pump is reported again when its signal moves by this many dB, not on every advertisement.
    public var pairingRSSIStep = 5
    /// After an op-77 reply nothing else is sent for this long, so a drop that follows can be tied to
    /// the reply. On P1 the drop came about 90 ms after the error; 1 s is a guess with margin.
    public var errorSettleWindow: Double = 1
    /// Extra attempts for a read answered with a transient op-77 or the undefined code. Guess.
    public var readRetries = 1
    /// How far a verified signed reply's pump time may sit outside the pump time estimated from the
    /// last TimeSinceReset read plus the phone's elapsed time. Guess: the pump stamps whole seconds and
    /// the two clocks drift by far less than this over a connection.
    public var signedReplyClockSlack: Double = 10
    /// Models the release connects to. The t:slim X2 only by default: the app turns the Mobi on.
    public var supportedModels: Set<PumpModel> = [.tslim]
    /// What differs by model: pairing, reconnecting, holding, the request queue, reply checks and the API
    /// window. A pump whose model isn't known yet (no name seen, none stored) gets the t:slim's, which is
    /// how every pump was treated before a Mobi was.
    public var policies: [PumpModel: ModelLinkPolicy] = [.tslim: .tslim, .mobi: .mobi]
    /// Closed connections kept in telemetry.
    public var spansKept = 50
    #if DEBUG
    /// DEBUG builds only, off by default: whether the link sends Tandem's Mobi app's developer-menu writes
    /// (`SupportMatrix.developerWrites`: FactoryResetB, ActivateShelfMode, SendTipsControlGenericTest) to a Mobi,
    /// in the form and under the checks Tandem's app uses. Each still needs a grant of exactly `.destructive` per
    /// call. A release build has no such setting and refuses all three. CreateHistoryLog is never sent
    /// (`SupportMatrix.unframedWrites`).
    public var allowsDeveloperWrites = false
    #endif

    public init() {}

    /// The policy for `model`, the t:slim's for a pump whose model isn't known.
    public func policy(for model: PumpModel?) -> ModelLinkPolicy {
        model.flatMap { policies[$0] } ?? policies[.tslim] ?? .tslim
    }

    /// The t:slim's hold window, where it lived before the policy was per model. `LinkState.holdWindow` is the
    /// one for the pump at hand.
    public var holdWindow: Double { policy(for: .tslim).holdWindow }
}

/// How the link treats one model. The t:slim's is what the link did before it knew a Mobi; the Mobi's
/// follows Tandem's Mobi app and the records of real Mobis, and says "guess" where neither settles it.
public struct ModelLinkPolicy: Sendable, Equatable {
    /// The pairing schemes the model takes. A Mobi has only J-PAKE: its app has no legacy client.
    public var pairingSchemes: Set<PairingScheme>
    /// What the pump reports in PumpVersion. Any other model's number refuses the connection.
    public var modelNumber: UInt32
    /// Whether a model number not on record refuses the connection too. The t:slim's doesn't, so a t:slim
    /// whose firmware reports a number nobody has captured still connects as before; only a Mobi's number
    /// on it refuses.
    public var requiresModelNumber: Bool
    /// The API versions the link connects to, nil for any. Tandem's Mobi app refuses a Mobi outside
    /// 3.8 up to below 4.0 (owner, for connecting and delivering); nothing limits a t:slim.
    public var apiWindow: Range<ApiVersion>?
    /// How long an authenticated, handshaken link must stay up before it counts as held: the ladder
    /// resets, so a later drop waits only its base cooldown, and probes may run.
    public var holdWindow: Double
    /// Whether the first drop of a ready link since it last held reconnects at once, with no cooldown.
    /// Later drops in a row, failed connects and empty rescans still climb the ladder, so a pump that
    /// drops every connection can't loop connect, authenticate and drop with no wait.
    public var reconnectsAtOnceAfterDrop: Bool
    /// Whether a notice with bit 19 (`QualifyingEvent.pumpCommunicationsSuspended`) pauses
    /// every request not yet written, a cancel included, with no time limit, until the next notice
    /// without it. The pause ends on a disconnect and on authenticating. Requests already written run on.
    public var pausesOnBit19: Bool
    /// Whether a bolus cancel goes to the head of the queue and is written while another request still
    /// waits for its reply, instead of waiting its turn.
    public var cancelJumpsQueue: Bool
    /// Whether an op-77 answers the request on the wire only when its first byte names that request's
    /// opcode. A t:slim at API 2.5 answered op-77 with a zero there, so the t:slim's doesn't.
    public var errorNamesRequest: Bool
    /// Whether a signed reply must carry a trailer that verifies under the session key. With it off, a
    /// reply whose HMAC doesn't verify is still taken, marked unverified (one with no trailer, or on a link
    /// with no key, still isn't), and an op-77 that doesn't verify is still never a refusal; one that
    /// verifies is checked for freshness as before.
    public var requiresSignedReplies: Bool
    /// Commands never sent to the model, though its message tags allow them: the model gives the opcode
    /// another meaning. A request for one ends `notSent(.unsupported)`.
    public var refused: Set<MessageKey> = []
    /// The model's own request on a key in `refused`: a request of exactly this type there is the model's
    /// meaning of the opcode, and is sent.
    public var ownMeaning: [MessageKey: ObjectIdentifier] = [:]

    /// Whether the link never sends `message` to this model.
    public func refuses(_ message: any Message) -> Bool {
        let key = MessageKey(message)
        return refused.contains(key) && ownMeaning[key] != ObjectIdentifier(type(of: message))
    }

    public init(
        pairingSchemes: Set<PairingScheme>, modelNumber: UInt32, requiresModelNumber: Bool,
        apiWindow: Range<ApiVersion>?, holdWindow: Double, reconnectsAtOnceAfterDrop: Bool, pausesOnBit19: Bool,
        cancelJumpsQueue: Bool, errorNamesRequest: Bool, requiresSignedReplies: Bool, refused: Set<MessageKey> = [],
        ownMeaning: [MessageKey: ObjectIdentifier] = [:]
    ) {
        self.pairingSchemes = pairingSchemes
        self.modelNumber = modelNumber
        self.requiresModelNumber = requiresModelNumber
        self.apiWindow = apiWindow
        self.holdWindow = holdWindow
        self.reconnectsAtOnceAfterDrop = reconnectsAtOnceAfterDrop
        self.pausesOnBit19 = pausesOnBit19
        self.cancelJumpsQueue = cancelJumpsQueue
        self.errorNamesRequest = errorNamesRequest
        self.requiresSignedReplies = requiresSignedReplies
        self.refused = refused
        self.ownMeaning = ownMeaning
    }

    /// The t:slim X2: the link as it was before it knew a Mobi.
    public static let tslim = ModelLinkPolicy(
        pairingSchemes: [.legacy, .jpake], modelNumber: PumpModel.tslim.modelNumber, requiresModelNumber: false,
        apiWindow: nil,
        // Guess: well past P1's drop 2.0 s after pairing, so that drop stays a flap.
        holdWindow: 10,
        // t:connect's ladder after every drop (owner).
        reconnectsAtOnceAfterDrop: false,
        // t:connect only logs bit 19 (owner: ignored on a t:slim).
        pausesOnBit19: false,
        // A cancel waits behind an unanswered request, as t:connect's does (owner).
        cancelJumpsQueue: false,
        errorNamesRequest: false, requiresSignedReplies: true)

    /// The Tandem Mobi.
    public static let mobi = ModelLinkPolicy(
        pairingSchemes: [.jpake], modelNumber: PumpModel.mobi.modelNumber, requiresModelNumber: true,
        apiWindow: ApiVersion.mobi_v3_8..<ApiVersion.v4,
        // Guess, until an iOS soak: past the ~15 s at which pumpX2 records a Mobi renegotiating its link
        // on Android, so a drop there isn't taken for a link that held.
        holdWindow: 20,
        // As jwoglom's driver does on iOS (owner). Bounding it to the first drop in a row is ours.
        reconnectsAtOnceAfterDrop: true,
        // Exactly as Tandem's Mobi app (owner). What sets bit 19 on a Mobi, and for how long, is unrecorded.
        pausesOnBit19: true,
        // As Tandem's Mobi app writes its TerminateBolus at the head of its queue (owner). What a Mobi does
        // with two control requests outstanding is unrecorded.
        cancelJumpsQueue: true,
        // Guess, as jwoglom's driver matches it: no Mobi op-77 is on record.
        errorNamesRequest: true,
        // Guess: nobody has verified a Mobi reply's signature (Tandem's Mobi app and jwoglom's driver
        // don't check them), so a Mobi runs without the check until a bench shows they verify.
        requiresSignedReplies: false,
        // Op 116 is the saved G7 code to pumpX2 and the snooze settings to Tandem's Mobi app; pumpX2's one
        // vector reads either way. The Mobi's own read there, the snooze settings, is sent.
        refused: [MessageKey(GetSavedG7PairingCodeRequest.self)],
        ownMeaning: [MessageKey(SnoozeSettingsRequest.self): ObjectIdentifier(SnoozeSettingsRequest.self)])
}

/// How a pairing authenticates.
public enum PairingScheme: Sendable, Hashable {
    /// The 16-character code.
    case legacy
    /// The 6-digit code, and a resume from its derived secret.
    case jpake
}

// MARK: Pairing and identity

/// How the link authenticates, held with the pairing by the caller.
public enum PairingCredentials: Sendable, Equatable {
    /// Legacy pairing with the 16-character code. It has no resume: every connection runs the
    /// full challenge again, silently.
    case legacy(code: String)
    /// A first JPAKE pairing with the 6-digit code. On success the link reports the derived secret
    /// (`LinkEvent.paired`), and later connections use `jpakeResume`.
    case jpake(code: String)
    /// A JPAKE reconnect from the stored derived secret (rounds 3 and 4 only).
    case jpakeResume(derivedSecret: [UInt8])

    public var scheme: PairingScheme {
        switch self {
        case .legacy: .legacy
        case .jpake, .jpakeResume: .jpake
        }
    }
}

/// The pump the link is kept up with. Stored with the pairing, because a restored or retrieved
/// reconnect has no advertisement to read the model from.
public struct PumpTarget: Sendable, Equatable {
    public var peripheralID: UUID
    /// The model from the advertised name prefix when the pump was paired; nil if it was never seen.
    public var model: PumpModel?
    public var credentials: PairingCredentials

    public init(peripheralID: UUID, model: PumpModel?, credentials: PairingCredentials) {
        self.peripheralID = peripheralID
        self.model = model
        self.credentials = credentials
    }
}

/// The model from a Bluetooth name, by the prefixes pumpx2 uses. Never from the API version.
public func pumpModel(advertisedName name: String?) -> PumpModel? {
    guard let name else { return nil }
    if name.hasPrefix("tslim X2") { return .tslim }
    if name.hasPrefix("Tandem Mobi") { return .mobi }
    return nil
}

/// Whether an advertising pump takes a new pairing, from Tandem's manufacturer data (company ID 0x059D):
/// format byte 0 = 0, then the authentication method, then the pump type in the high nibble and this
/// state in the low one, as both Tandem apps read it. A Mobi advertises it; nothing shows a t:slim X2
/// does (both apps take a t:slim with no data as one with no state), so for one it is usually nil.
public enum PumpRegistrationState: UInt8, Sendable, Equatable {
    /// NONE in both apps; not `none`, which would read as `Optional.none` beside an optional state.
    case noState = 0
    case acceptingConnections = 1
    case registered = 2
    case notAcceptingConnections = 5
    case readyToPair = 7

    /// The state in CoreBluetooth's manufacturer data, or nil when it isn't Tandem's or names no state.
    public init?(manufacturerData data: [UInt8]?) {
        guard let data, data.count >= 5, data[0] == 0x9D, data[1] == 0x05, data[2] == 0 else { return nil }
        self.init(rawValue: data[4] & 0x0F)
    }
}

/// The pairing step a Mobi advertises in the byte that holds the pump type and registration state: byte 4 of
/// Tandem's manufacturer data (`PumpAdvertisement.typeAndStateByte`), the last byte of the five that
/// jwoglom/TandemKit reads it from (it takes the last byte, whatever the length). jwoglom/TandemKit's onboarding, which pairs real Mobis, waits for 0x12
/// before it asks for the code, and its field logs record both values. Tandem's app names the low nibble
/// 1 ACCEPTING_CONNECTIONS and 2 REGISTERED (`PumpRegistrationState`); the names here follow what the pump
/// is doing when it advertises them, as jwoglom's driver records it.
public enum MobiPairingStep: UInt8, Sendable, Equatable {
    /// On the charging pad, before the double-press.
    case onChargingPad = 0x11
    /// After the double-press: ready for the pairing code.
    case readyForCode = 0x12
}

/// What a pump advertised, as the link last heard it.
public struct PumpAdvertisement: Sendable, Equatable {
    /// CoreBluetooth's manufacturer data, company ID first; nil when no advertisement carried any.
    public var manufacturerData: [UInt8]?

    public init(manufacturerData: [UInt8]?) { self.manufacturerData = manufacturerData }

    /// The registration state in Tandem's layout.
    public var registration: PumpRegistrationState? { PumpRegistrationState(manufacturerData: manufacturerData) }

    /// The byte with the pump type and registration state, in Tandem's layout (company 0x059D, format 0).
    public var typeAndStateByte: UInt8? {
        guard let data = manufacturerData, data.count >= 5, data[0] == 0x9D, data[1] == 0x05, data[2] == 0
        else { return nil }
        return data[4]
    }

    /// The Mobi pairing step, when that byte is one of the two on record.
    public var pairingStep: MobiPairingStep? { typeAndStateByte.flatMap(MobiPairingStep.init(rawValue:)) }
}

/// A pump a pairing scan listed.
public struct PairingCandidate: Sendable, Equatable {
    /// The last sighting stronger than the floor.
    public var rssi: Int
    /// The signal last reported in `discovered`.
    public var listedRSSI: Int
    public var name: String?
    /// The last advertisement that carried manufacturer data: some of a pump's packets carry none, and say
    /// nothing about its step.
    public var advertisement: PumpAdvertisement

    public var registration: PumpRegistrationState? { advertisement.registration }
}

/// What the link learned about the pump on this connection.
public struct PumpIdentity: Sendable, Equatable {
    /// From the advertised name, else the model stored with the pairing; checked against
    /// `reportedModelNumber` before the link is ready (`identify`).
    public var model: PumpModel?
    public var advertisedName: String?
    /// The Device Information Service model number, when the pump exposes it. Recorded, not decided on.
    public var modelNumber: String?
    public var apiVersion: ApiVersion?
    public var unit: PumpUnit?
    /// The model number in the handshake's PumpVersion reply.
    public var reportedModelNumber: UInt32?

    public init(
        model: PumpModel? = nil, advertisedName: String? = nil, modelNumber: String? = nil,
        apiVersion: ApiVersion? = nil, unit: PumpUnit? = nil, reportedModelNumber: UInt32? = nil
    ) {
        self.model = model
        self.advertisedName = advertisedName
        self.modelNumber = modelNumber
        self.apiVersion = apiVersion
        self.unit = unit
        self.reportedModelNumber = reportedModelNumber
    }
}

/// The one step that decides which pump this is, once the handshake has read its API version and model
/// number: the model from the advertised name prefix, else the one stored with the pairing, checked
/// against the reported model number, then against what the release connects to. A disagreement refuses
/// the connection; it never makes the pump another model. A pump with no name and no stored model takes
/// the model its number names, if the number is on record.
public func identify(
    _ identity: PumpIdentity, stored: PumpModel?, config: LinkConfiguration
) -> Result<PumpIdentity, LinkFailure> {
    var identity = identity
    let seen = pumpModel(advertisedName: identity.advertisedName)
    if let seen, let stored, seen != stored { return .failure(.identityMismatch(stored: stored, seen: seen)) }
    let named = identity.reportedModelNumber.flatMap { PumpModel(modelNumber: $0) }
    guard let model = seen ?? stored ?? named else {
        identity.model = nil
        return .success(identity)
    }
    identity.model = model
    let policy = config.policy(for: model)
    if let number = identity.reportedModelNumber, number != policy.modelNumber,
        named != nil || policy.requiresModelNumber
    {
        return .failure(.modelNumberMismatch(model: model, reported: number))
    }
    if identity.reportedModelNumber == nil, policy.requiresModelNumber {
        return .failure(.modelNumberMismatch(model: model, reported: nil))
    }
    if !config.supportedModels.contains(model) { return .failure(.unsupportedModel(model)) }
    if let window = policy.apiWindow {
        guard let api = identity.apiVersion, window.contains(api) else {
            return .failure(.unsupportedAPI(model: model, identity.apiVersion))
        }
    }
    return .success(identity)
}

/// The pump's clock as of the last TimeSinceReset reply.
public struct PumpClock: Sendable, Equatable {
    /// `TimeSinceResetResponse.currentTime`: what signed requests are stamped with (pumpx2 and the old
    /// app both sign with the last value read, not an extrapolation).
    public var pumpTime: UInt32
    /// When the reply arrived.
    public var receivedAt: LinkTime

    public init(pumpTime: UInt32, receivedAt: LinkTime) {
        self.pumpTime = pumpTime
        self.receivedAt = receivedAt
    }

    /// The pump's time now, estimated from the reply and the phone's elapsed time.
    public func estimate(at now: LinkTime) -> Double { Double(pumpTime) + (now - receivedAt) }
}

// MARK: Bluetooth

public enum BluetoothPower: String, Sendable, Equatable, Codable {
    case unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn
}

/// A Bluetooth error, as plain values (CoreBluetooth's `NSError` domain and code).
public struct BluetoothError: Sendable, Equatable, Codable {
    public var domain: String
    public var code: Int

    public init(domain: String, code: Int) {
        self.domain = domain
        self.code = code
    }
}

// MARK: Phases and reasons

/// Where the link is. Each phase's own data lives in `LinkState.connection` (per connection) or in
/// `LinkState` itself, so nothing about the link is kept anywhere else.
public enum LinkPhase: Sendable, Equatable {
    /// Nothing to connect to: no target, or the caller stopped the link.
    case idle
    /// A target is set but Bluetooth isn't powered on.
    case waitingForBluetooth
    /// Scanning, for pairing (`forPairing`) or because the target's handle couldn't be retrieved.
    case scanning(forPairing: Bool)
    /// A pending `connect()` is out. It has no timeout: CoreBluetooth completes it when the pump is in
    /// range, also while the app is suspended. One issued in the background with a cooldown still running
    /// carries the rest of it as a start delay (`TransportCommand.delayedConnect`).
    case connecting
    /// Connected: services, characteristics and subscriptions.
    case discovering
    case authenticating
    /// Authenticated; the post-authentication reads (ApiVersion, PumpVersion, TimeSinceReset).
    case handshaking
    /// Authenticated and handshaken: requests may be sent.
    case ready
    /// After a drop or a failed connect, waiting out the cooldown before the next pending connect.
    case backingOff
    /// Stopped on something the user has to fix; no automatic retry.
    case failed(LinkFailure)
}

/// Why the link stopped for good, until the caller connects again.
public enum LinkFailure: Error, Sendable, Equatable {
    /// The pump rejected the pairing code or the key confirmation.
    case authenticationRejected
    /// The pump's Bluetooth name names a model the release doesn't connect to.
    case unsupportedModel(PumpModel)
    /// The pump's Bluetooth name contradicts the model stored with the pairing.
    case identityMismatch(stored: PumpModel, seen: PumpModel)
    /// A pairing scan found nothing in time.
    case pumpNotFound
    /// A first JPAKE pairing's link dropped during authentication twice in a row. Mobi takes a drop there as
    /// the pump's answer to a wrong code.
    case pairingDropped
    /// The pump's reported model number isn't its model's: another model's, or, for a model that needs
    /// one on record (a Mobi), none or an unknown one.
    case modelNumberMismatch(model: PumpModel, reported: UInt32?)
    /// The pump's API version is outside the versions the link connects to for its model.
    case unsupportedAPI(model: PumpModel, ApiVersion?)
    /// The pairing's scheme isn't one the model takes: a 16-character code for a Mobi.
    case pairingSchemeNotAllowed(PumpModel)
}

/// Why a connection closed. Each connection's span ends with exactly one of these.
public enum DisconnectReason: Sendable, Equatable {
    /// The caller stopped the link.
    case requested
    /// Bluetooth went off, unauthorized or resetting.
    case bluetoothUnavailable(BluetoothPower)
    /// The link dropped; the error is CoreBluetooth's when it gave one.
    case linkLost(BluetoothError?)
    /// The link dropped within the settle window after the pump rejected a request it doesn't support,
    /// as P1 does after an op-77. Not counted as instability.
    case afterUnsupportedRequest(MessageKey, errorCode: Int)
    /// The link dropped within the settle window after an op-77 that doesn't say the command is
    /// unsupported (an undefined or transient code).
    case afterErrorReply(MessageKey, errorCode: Int)
    /// The connection didn't reach ready within `establishmentTimeout`; the link cancelled it.
    case establishmentTimedOut
    /// The pump lacks a required characteristic or a subscription failed.
    case setupFailed
    /// A post-authentication read failed.
    case handshakeFailed
    case authenticationFailed(rejected: Bool)
    /// The pump's service was invalidated; the link cancelled the connection.
    case servicesInvalidated
    /// A dropped subscription wasn't restored in time; the link cancelled the connection.
    case subscriptionLost(Characteristic)
    /// The pump's identity was refused: its name contradicted the stored model, it names an unsupported
    /// model, its model number or API version disagrees with its model, or its pairing's scheme isn't one
    /// its model takes.
    case identityRejected
}

// MARK: Requests

public typealias RequestID = UInt64

/// One request from the caller. The caller grants the risk it may carry for this one request only
///, so no elevation can outlive the call.
public struct LinkRequest: Sendable {
    public var id: RequestID
    public var message: any Message
    /// The highest risk this call allows. A message above it is refused before a byte is built.
    public var allowing: OperationRisk
    /// Seconds from when it goes out to its reply.
    public var deadline: Double

    public init(id: RequestID, message: any Message, allowing: OperationRisk, deadline: Double) {
        self.id = id
        self.message = message
        self.allowing = allowing
        self.deadline = deadline
    }

    var key: MessageKey { MessageKey(message) }
}

/// A reply the pump sent, parsed.
public struct LinkReply: Sendable {
    public let characteristic: Characteristic
    public let txId: UInt8
    public let message: any Message
    /// The verified trailer's pump time, for a signed reply.
    public let signedPumpTime: UInt32?
    /// A signed reply whose HMAC didn't verify, taken because the pump's policy doesn't require it (a Mobi,
    /// until a bench shows its replies verify). Another app on the pump could have sent it, so nothing in it
    /// is the pump's word, and its time isn't checked for freshness (it can't be trusted). A caller must
    /// treat an unverified reply to a dose request (BolusPermission, InitiateBolus, CancelBolus, the BG and
    /// carb entries) as an unknown outcome, never as success or as a refusal.
    public let unverifiedSignature: Bool

    public init(
        characteristic: Characteristic, txId: UInt8, message: any Message, signedPumpTime: UInt32?,
        unverifiedSignature: Bool = false
    ) {
        self.characteristic = characteristic
        self.txId = txId
        self.message = message
        self.signedPumpTime = signedPumpTime
        self.unverifiedSignature = unverifiedSignature
    }

    public var opCode: UInt8 { message.opCode }
}

extension LinkReply: Equatable {
    public static func == (a: LinkReply, b: LinkReply) -> Bool {
        a.characteristic == b.characteristic && a.txId == b.txId && a.opCode == b.opCode
            && a.message.cargo == b.message.cargo && a.signedPumpTime == b.signedPumpTime
            && a.unverifiedSignature == b.unverifiedSignature
    }
}

/// Why a request wasn't sent. Nothing reached the pump, so nothing happened there.
public enum NotSentReason: Sendable, Equatable {
    /// The link isn't ready.
    case notReady
    /// The message's risk is above what the call allowed, or a developer write (`SupportMatrix.developerWrites`)
    /// came with a grant other than exactly `.destructive`.
    case writeBlocked(OperationRisk)
    /// A signed write outside `SupportMatrix.allowedSignedWrites` for the pump's model, or a developer write
    /// (`SupportMatrix.developerWrites`) the link isn't set to send or that isn't in Tandem's form.
    case signedWriteNotAllowed
    /// The model isn't known, and the message is restricted to some models.
    case identityUnknown
    /// This pump doesn't support it: per its model, or recorded for this unit and firmware. Also a developer
    /// write that fails Tandem's checks on this pump: its API floor, or FactoryResetB's serial.
    case unsupported
    /// It drew the undefined error code more than the retry budget, so P1's error 0 can't loop: on this
    /// connection with the link up (it sits out the connection), or with the link dropping after it (it
    /// sits out until retested or another pump is connected).
    case sittingOut
    /// It's untested here, and an earlier probe on this connection drew an op-77 (probing stops then).
    case probeStopped
    /// The pump doesn't expose the characteristic it goes on.
    case characteristicUnavailable
    case cancelled
    /// It couldn't be framed (`Packetize` refused it).
    case encodingFailed
    /// The link dropped before it was sent.
    case connectionLost
}

/// Why a sent request has no definite answer. For a signed write the outcome is unknown: the app must
/// not start a new bolus until it's settled.
public enum UnknownReason: Sendable, Equatable {
    case timedOut
    case connectionLost
    /// The write itself failed after some packets may have gone out.
    case writeFailed
    case cancelled
    /// A reply came that couldn't be parsed or whose signature didn't verify.
    case invalidReply
    /// An op-77 on CONTROL whose HMAC didn't verify (`UnverifiedErrorResponse`): not a refusal.
    case unverifiedError(UnverifiedErrorResponse.Reason)
    /// A verified signed reply whose pump time doesn't fit this request, as a replayed old reply
    /// wouldn't once txIds wrap.
    case staleSignedReply
}

/// How a request ended. Exactly one result per submitted request.
public enum RequestResult: Sendable, Equatable {
    /// The pump answered with the expected reply (verified, if signed and the pump's policy requires it).
    /// For a signed write this is an authenticated answer, what it says (granted, refused) in the message,
    /// unless `unverifiedSignature` is set: then nothing in it is authenticated, and a caller must treat it,
    /// for a dose request (BolusPermission, InitiateBolus, CancelBolus, the BG and carb entries), as an
    /// unknown outcome, never as success or as a refusal.
    case reply(LinkReply)
    /// The pump answered with op-77. For a signed write it verified, so it's an authenticated reject.
    case pumpError(ErrorResponse)
    /// Refused before a byte went out.
    case notSent(NotSentReason)
    /// Sent, with no definite answer.
    case unknown(UnknownReason)
}


// MARK: Inputs

/// Timers the reducer arms. One of each kind at a time, except request deadlines.
public enum LinkTimer: Hashable, Sendable {
    case scan
    case establishment
    case backoff
    case hold
    case settle
    case resubscribe
    case request(RequestID)
}

/// Everything that can happen to the link.
public enum LinkInput: Sendable {
    // From the caller
    /// Keep the link up with this pump. A pump the link isn't already connected or reconnecting to starts
    /// a fresh ladder; for the pump it is, the link and the ladder stay, with the new credentials and the
    /// matrices merged.
    case connect(PumpTarget, SupportMatrix)
    /// Scan for pumps to pair with.
    case scanForPairing
    /// Stop: close the connection and don't reconnect.
    case stop
    /// The app came to the foreground (true) or went to the background (false).
    case appActive(Bool)
    case submit(LinkRequest)
    case cancel(RequestID)
    /// Forget this unit's recorded evidence for a command, so it's probed again.
    case retest(MessageKey)

    // From Bluetooth
    case power(BluetoothPower)
    /// iOS relaunched the app and restored these peripherals (`willRestoreState`).
    case restored([RestoredPeripheral])
    /// A pump's advertisement. `manufacturerData` is CoreBluetooth's, the company ID first.
    case discovered(peripheralID: UUID, name: String?, rssi: Int, manufacturerData: [UInt8]? = nil)
    /// The transport has no handle for the target (`retrievePeripherals` found nothing).
    case peripheralUnavailable(UUID)
    case connected(peripheralID: UUID, name: String?)
    case connectFailed(peripheralID: UUID, BluetoothError?)
    case disconnected(peripheralID: UUID, BluetoothError?)
    /// The pump service's characteristics, as discovered.
    case characteristicsDiscovered(Set<Characteristic>)
    case subscription(Characteristic, isNotifying: Bool, failed: Bool)
    case deviceInformation(modelNumber: String?)
    /// The pump's service was invalidated (`didModifyServices`): its characteristics are gone.
    case servicesInvalidated
    /// One notification packet (or the 4-byte qualifying-events bitmap).
    case notified(Characteristic, [UInt8])
    /// A write the pump didn't acknowledge, with the txId of the packet that failed when known.
    case writeFailed(Characteristic, txId: UInt8?)

    // From the authentication handshake (run by the driver)
    case authenticationRequest(any Message)
    case authenticated(key: [UInt8], derivedSecret: [UInt8]?)
    case authenticationFailed(rejected: Bool)

    case timerFired(LinkTimer)
    /// The background time that kept a cooldown's timer running in the background is ending, or none was
    /// given (`LinkBackgroundTime`). Suspended, the timer wouldn't fire, so the pending connect goes out
    /// now, with the rest of the cooldown as its start delay (`TransportCommand.delayedConnect`). Ignored
    /// in the foreground, where the timer runs.
    case backgroundTimeEnding
}

/// A peripheral handed back by state restoration.
public struct RestoredPeripheral: Sendable, Equatable {
    public var peripheralID: UUID
    public var isConnected: Bool
    public var name: String?

    public init(peripheralID: UUID, isConnected: Bool, name: String?) {
        self.peripheralID = peripheralID
        self.isConnected = isConnected
        self.name = name
    }
}

// MARK: Effects

/// What the driver does with Bluetooth.
public enum TransportCommand: Sendable, Equatable {
    /// Scan for the pump service. `repeats` reports every advertisement, not just a pump's first: a
    /// pairing scan lists a pump that comes into range only once it is close enough.
    case scan(repeats: Bool)
    case stopScan
    /// Resolve the peripheral by identifier and issue a pending connect. Reports
    /// `peripheralUnavailable` when it can't be resolved.
    case connect(UUID)
    /// As `connect`, but the system waits `startDelay` whole seconds before it starts connecting
    /// (`CBConnectPeripheralOptionStartDelayKey`). Whole seconds because CoreBluetooth rejects a fractional
    /// value with `CBError.invalidParameters`. Used only in the background, for the rest of a reconnect
    /// cooldown the app's own timer can't wait out while suspended.
    case delayedConnect(UUID, startDelay: Int)
    case cancelConnection(UUID)
    /// End a pending connect, and only that: a peripheral already connected is left alone, because its
    /// `didConnect` may still be queued and that link is wanted.
    case cancelPendingConnect(UUID)
    /// Set up this connected peripheral: it becomes the one the transport writes to and listens to.
    case discover(UUID)
    case subscribe(Characteristic)
    case readDeviceInformation
    /// Write each packet, in order, with response.
    case write(Characteristic, [[UInt8]])
}

/// What the link tells its owner.
public enum LinkEvent: Sendable, Equatable {
    case phase(LinkPhase)
    case discovered(peripheralID: UUID, name: String?, model: PumpModel?, rssi: Int)
    /// A first JPAKE pairing succeeded: store these credentials with the pairing.
    case paired(PairingCredentials)
    case ready(PumpIdentity)
    case disconnected(DisconnectReason, ConnectionSpan)
    /// Drops of an authenticated link have reached `unstableAfterDrops`.
    case connectionUnstable(drops: Int)
    /// The link held after being reported unstable.
    case connectionRestored
    /// Persist the matrix with the pairing.
    case supportMatrixChanged(SupportMatrix)
    /// A frame no request was waiting for: a history-log or control stream, or a stray reply.
    case unsolicited(LinkReply)
    /// The pump answered a request after its caller cancelled it (the caller got `.unknown(.cancelled)`).
    /// For a signed write this can be the definite outcome.
    case cancelledRequestAnswered(RequestID, RequestResult)
    case qualifyingEvents(QualifyingEvent)
}

public enum LinkEffect: Sendable, Equatable {
    case transport(TransportCommand)
    case startTimer(LinkTimer, after: Double)
    case cancelTimer(LinkTimer)
    /// Begin the pairing handshake with these credentials.
    case startAuthentication(PairingCredentials)
    /// Hand an AUTHORIZATION frame to the handshake.
    case authenticationFrame([UInt8])
    /// Drop the handshake (the connection it belonged to is gone).
    case endAuthentication
    case complete(RequestID, RequestResult)
    case emit(LinkEvent)
}
