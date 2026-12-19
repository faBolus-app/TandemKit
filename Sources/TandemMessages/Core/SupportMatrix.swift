import Foundation

/// Whether a pump answers a command.
///
/// - `supported`: the pump answered it.
/// - `unsupported`: this unit, on this firmware, rejected it (op-77). Only per-unit evidence gives
///   this state: the same command can fail in one place and work in another (HistoryLog failed in a
///   bench sweep yet works on P1).
/// - `untested`: no evidence for this unit yet. When pumps of its class rejected it, the entry is
///   `suspected` as well.
public enum SupportStatus: String, Sendable, Codable, CaseIterable {
    case supported, unsupported, untested
}

/// One pump on one firmware: what per-unit evidence is recorded under. A firmware update starts the
/// unit's evidence over, because the command set comes with the firmware.
public struct PumpUnit: Hashable, Sendable, Codable {
    public let serialNumber: UInt32
    public let armSoftwareVersion: UInt32
    public let mspSoftwareVersion: UInt32

    public init(serialNumber: UInt32, armSoftwareVersion: UInt32, mspSoftwareVersion: UInt32) {
        self.serialNumber = serialNumber
        self.armSoftwareVersion = armSoftwareVersion
        self.mspSoftwareVersion = mspSoftwareVersion
    }

    /// The unit a `PumpVersionResponse` (op-85) describes.
    public init(_ version: PumpVersionResponse) {
        self.init(
            serialNumber: version.serialNum, armSoftwareVersion: version.armSwVer,
            mspSoftwareVersion: version.mspSwVer)
    }
}

/// One observation behind a `SupportEntry`.
public struct SupportEvidence: Sendable, Equatable, Codable {
    public enum Source: String, Sendable, Codable {
        /// A bench run on a real pump.
        case bench
        /// Seen on a phone with a real pump in use.
        case device
        /// A careful probe the app ran, or any reply it recorded.
        case probe
        /// A record of a real pump answering that someone else made: a capture of its reply, or the pump's
        /// own history log of what it took.
        case record
    }

    public enum Scope: Hashable, Sendable, Codable {
        /// This unit on this firmware.
        case unit(PumpUnit)
        /// Pumps of this model reporting this API version (the class P1 or P2 belongs to).
        case modelAPI(PumpModel, ApiVersion)
        /// Pumps of this model at any API version: a record that doesn't say which firmware answered.
        case model(PumpModel)

        /// Whether class evidence in this scope applies to a pump of `model` reporting `apiVersion`.
        func covers(model: PumpModel, apiVersion: ApiVersion?) -> Bool {
            switch self {
            case .unit: false
            case .modelAPI(let m, let api): m == model && api == apiVersion
            case .model(let m): m == model
            }
        }
    }

    /// What a pump did with the command.
    public enum Result: String, Sendable, Codable {
        case supported, unsupported
        /// An op-77 with the undefined error code (0) followed by a dropped link. P1 answers an
        /// unsupported command this way, but one such drop could be unrelated, so it takes
        /// `strikesToUnsupported` of them, with no answer in between, to make the command unsupported.
        case droppedAfterError
    }

    public let result: Result
    public let source: Source
    public let scope: Scope
    /// Where the observation comes from, for a person reading diagnostics.
    public let note: String
    /// When a probe recorded it; nil for the compiled-in evidence.
    public let recordedAt: Date?

    public init(result: Result, source: Source, scope: Scope, note: String, recordedAt: Date? = nil) {
        self.result = result
        self.source = source
        self.scope = scope
        self.note = note
        self.recordedAt = recordedAt
    }
}

/// What is known about one command on one pump.
public struct SupportEntry: Sendable, Equatable {
    public let status: SupportStatus
    /// Pumps of this unit's class rejected the command, but this unit hasn't been tried: one careful
    /// probe is allowed, and its result is recorded for the unit.
    public let suspected: Bool
    /// Everything behind the status, unit evidence first.
    public let evidence: [SupportEvidence]
}

/// Which commands each pump answers, with the evidence. Replaces the old static minimum-API floor,
/// which blocked 22 commands below API 3.4 on a guess: a pump that lacks a command drops the link
/// after rejecting it, so the app learns per pump instead, at the cost of at most one drop.
///
/// Two kinds of knowledge go in:
/// - compiled in (`classEvidence`): what the bench and the field showed for a class of pump (a t:slim
///   X2 at one API version). A class-level rejection only makes a command `suspected`.
/// - recorded (`recorded`): what this app saw on a specific unit and firmware. The app persists the
///   matrix with the pairing; only this can make a command `unsupported`.
///
/// Signed writes are separate: `allowedSignedWrites` is policy, not evidence. No other signed write
/// is ever sent, and none is ever probed.
public struct SupportMatrix: Sendable, Equatable, Codable {
    /// How many observations are kept per unit and command; older ones add nothing once newer ones
    /// agree, and the matrix is persisted with the pairing.
    public static let observationsKept = 8
    /// How many `droppedAfterError` observations in a row make a command unsupported on a unit. One
    /// leaves it suspected, so it is probed again on a later connection (owner, 2026-10-31: a drop
    /// must not block a command by accident). BAD_OPCODE is the pump saying so, and counts at once.
    public static let strikesToUnsupported = 2

    /// Per-unit evidence, newest last.
    public private(set) var recorded: [PumpUnit: [MessageKey: [SupportEvidence]]] = [:]

    public init() {}

    /// What is known about `key` on `unit`, a pump of `model` reporting `apiVersion`. Unit evidence
    /// wins over class evidence; the latest unit observation wins over earlier ones. Class evidence
    /// applies only to a pump whose model is known, since API versions don't name the model.
    public func entry(
        for key: MessageKey, unit: PumpUnit?, model: PumpModel?, apiVersion: ApiVersion?
    ) -> SupportEntry {
        let unitEvidence = unit.flatMap { recorded[$0]?[key] } ?? []
        var classEvidence: [SupportEvidence] = []
        if let model {
            classEvidence = (Self.classEvidence[key] ?? []).filter {
                $0.scope.covers(model: model, apiVersion: apiVersion)
            }
        }
        let evidence = unitEvidence.reversed() + classEvidence
        // Strikes count back from the newest observation to the newest definite one.
        let strikes = unitEvidence.reversed().prefix { $0.result == .droppedAfterError }.count
        if strikes >= Self.strikesToUnsupported {
            return SupportEntry(status: .unsupported, suspected: false, evidence: evidence)
        }
        if strikes > 0 {
            return SupportEntry(status: .untested, suspected: true, evidence: evidence)
        }
        if let latest = unitEvidence.last {
            let status: SupportStatus = latest.result == .supported ? .supported : .unsupported
            return SupportEntry(status: status, suspected: false, evidence: evidence)
        }
        if classEvidence.contains(where: { $0.result == .supported }) {
            return SupportEntry(status: .supported, suspected: false, evidence: evidence)
        }
        let suspected = classEvidence.contains { $0.result == .unsupported }
        return SupportEntry(status: .untested, suspected: suspected, evidence: evidence)
    }

    public func entry(
        for message: some Message, unit: PumpUnit?, model: PumpModel?, apiVersion: ApiVersion?
    ) -> SupportEntry {
        entry(for: MessageKey(message), unit: unit, model: model, apiVersion: apiVersion)
    }

    /// Whether `message` may be sent once as a careful probe: an unsigned read with no answer yet
    /// on this unit (untested, suspected or not). When is the connection layer's call: alone, after the
    /// link has held, at most one per connection.
    public func mayProbe(_ message: some Message, unit: PumpUnit?, model: PumpModel?, apiVersion: ApiVersion?) -> Bool {
        guard !message.signed, message.operationRisk == .read else { return false }
        return entry(for: message, unit: unit, model: model, apiVersion: apiVersion).status == .untested
    }

    /// Records what `unit` did with `key`: `.supported` for an answer, `.unsupported` for an op-77
    /// that means the command isn't there (BAD_OPCODE), `.droppedAfterError` for an error 0 that the
    /// link dropped after. Deciding which reply is which is the connection layer's.
    public mutating func record(
        _ result: SupportEvidence.Result, for key: MessageKey, on unit: PumpUnit, note: String, at date: Date = Date()
    ) {
        let evidence = SupportEvidence(result: result, source: .probe, scope: .unit(unit), note: note, recordedAt: date)
        var kept = recorded[unit]?[key] ?? []
        kept.append(evidence)
        recorded[unit, default: [:]][key] = Array(kept.suffix(Self.observationsKept))
    }

    /// This matrix with `other`'s recorded observations added: per unit and command, both sets of
    /// observations in the order they were recorded, duplicates once, the latest `observationsKept`.
    /// For a caller whose stored copy and the link's live copy may each hold something the other lacks.
    public func merging(_ other: SupportMatrix) -> SupportMatrix {
        var merged = self
        for (unit, byKey) in other.recorded {
            for (key, observations) in byKey {
                var all = merged.recorded[unit]?[key] ?? []
                for observation in observations where !all.contains(observation) { all.append(observation) }
                all.sort { ($0.recordedAt ?? .distantPast) < ($1.recordedAt ?? .distantPast) }
                merged.recorded[unit, default: [:]][key] = Array(all.suffix(Self.observationsKept))
            }
        }
        return merged
    }

    /// Forgets what this app recorded about `key` on `unit`, so the next request for it is a probe
    /// again. For a developer setting that retests a command (owner, 2026-10-31); the compiled-in class
    /// evidence stays.
    public mutating func forget(_ key: MessageKey, on unit: PumpUnit) {
        recorded[unit]?[key] = nil
        if recorded[unit]?.isEmpty == true { recorded[unit] = nil }
    }

    // MARK: Signed writes

    /// The only signed writes TandemKit sends, per model. Everything else signed is refused before a byte
    /// is built, whatever the pump's API version, and none is ever probed. Each one here has a byte-exact
    /// oracle test. On the t:slim none changes insulin delivery except the bolus family's own.
    ///
    /// The t:slim X2's: the remote-bolus family P1 accepts on API 2.5, InitiateBolus, DismissNotification
    /// (op-184), and BolusPermissionRelease, which closes a granted permission no bolus followed, as
    /// Tandem's app does, and UserInteraction, which t:connect sends when the bolus screen opens at API
    /// 3.0 or later (P1, at 2.5, refused it). The release and UserInteraction have no bench evidence of
    /// acceptance on any pump, so they go as untested writes. The other signed writes P1 was sent each drew
    /// op-77 and a dropped link.
    ///
    /// The Mobi's: the same eight, plus the management writes a Mobi needs because it has no screen of its
    /// own (`mobiManagement`), the writes Tandem's Mobi app sends from its settings screens that a real Mobi
    /// is on record accepting (`mobiSettings`), and the app's writes on no Mobi record (`mobiUntested`). A real
    /// Mobi is on record taking BolusPermission, InitiateBolus (an extended one included), CancelBolus,
    /// DismissNotification and RemoteBgEntry (`classEvidence`). RemoteCarbEntry, the release and
    /// UserInteraction are on no Mobi record; Tandem's Mobi app sends each, and they go as untested writes.
    ///
    /// The table is keyed by message, not by cargo: an extended InitiateBolus is the same write as a normal
    /// one, so whether to offer it is the caller's decision. One cargo is checked: a DismissNotification of kind
    /// `.malfunction` goes to a Mobi only (`isAllowedSignedWrite`).
    public static let allowedSignedWrites: [PumpModel: Set<MessageKey>] = [
        .tslim: remoteBolusFamily,
        .mobi: remoteBolusFamily.union(mobiManagement).union(mobiSettings).union(mobiUntested)
    ]

    private static let remoteBolusFamily: Set<MessageKey> = [
        MessageKey(BolusPermissionRequest.self),
        MessageKey(InitiateBolusRequest.self),
        MessageKey(CancelBolusRequest.self),
        MessageKey(RemoteCarbEntryRequest.self),
        MessageKey(RemoteBgEntryRequest.self),
        MessageKey(DismissNotificationRequest.self),
        MessageKey(BolusPermissionReleaseRequest.self),
        MessageKey(UserInteractionRequest.self)
    ]

    /// The Mobi's management writes: the pump clock, the Dexcom G6 and G7 session, suspend and resume, the
    /// cartridge change and fills, and unpairing. Only writes a real Mobi is on record accepting: pumpX2's
    /// captures of Tandem's Mobi app sending each one with a status-0 reply, and our bytes match each
    /// captured request's opcode and cargo (`MobiManagementWriteTests`). Suspend, resume, the cartridge
    /// change and the fills are also in a real Mobi's history logs under a third-party iOS app, signed with
    /// pump time since reset, as TandemKit signs. Each keeps its own risk: suspend, resume, entering cartridge
    /// change or tubing fill, and the cannula fill need a `.delivery` grant; the rest `.settings`, and
    /// DisconnectPump `.destructive`.
    private static let mobiManagement: Set<MessageKey> = [
        MessageKey(ChangeTimeDateRequest.self),
        MessageKey(StartDexcomG6SensorSessionRequest.self),
        MessageKey(StopDexcomCGMSensorSessionRequest.self),
        MessageKey(SetDexcomG7PairingCodeRequest.self),
        MessageKey(SetG6TransmitterIdRequest.self),
        MessageKey(SuspendPumpingRequest.self),
        MessageKey(ResumePumpingRequest.self),
        MessageKey(EnterChangeCartridgeModeRequest.self),
        MessageKey(ExitChangeCartridgeModeRequest.self),
        MessageKey(EnterFillTubingModeRequest.self),
        MessageKey(ExitFillTubingModeRequest.self),
        MessageKey(FillCannulaRequest.self),
        MessageKey(DisconnectPumpRequest.self)
    ]

    /// The Mobi's settings writes from Tandem's Mobi app's screens that a real Mobi is on record accepting:
    /// pumpX2's captures of the app sending each one with a status-0 reply, and our bytes match each captured
    /// request (`MobiParityWriteTests`). Temp rate, the Control-IQ modes, sleep schedule and settings, the
    /// profiles, the limits and quick bolus need a `.delivery` grant; snooze and sounds `.settings`.
    private static let mobiSettings: Set<MessageKey> = [
        MessageKey(SetTempRateRequest.self),
        MessageKey(StopTempRateRequest.self),
        MessageKey(SetModesRequest.self),
        MessageKey(SetSleepScheduleRequest.self),
        MessageKey(ChangeControlIQSettingsRequest.self),
        MessageKey(CreateIDPRequest.self),
        MessageKey(DeleteIDPRequest.self),
        MessageKey(SetActiveIDPRequest.self),
        MessageKey(RenameIDPRequest.self),
        MessageKey(SetIDPSegmentRequest.self),
        MessageKey(SetMaxBolusLimitRequest.self),
        MessageKey(SetMaxBasalLimitRequest.self),
        MessageKey(SetQuickBolusSettingsRequest.self),
        MessageKey(SetPumpAlertSnoozeRequest.self),
        MessageKey(SetPumpSoundsRequest.self)
    ]

    /// Mobi writes on no real-Mobi record, sent as Tandem's Mobi app sends them, as untested writes.
    ///
    /// Find My Pump (`PlaySoundRequest`, Tandem's `FindMyPumpRequest`): the Mobi app sends it from Settings >
    /// Paired Pump, but its opcode and signing are set in the app's native code. Its bytes rest on pumpX2's
    /// capture of Tandem's app sending it (empty cargo, signed) and a status-0 reply, captured the same day
    /// as the Mobi DisconnectPump capture, their signed stamps seven minutes apart; that the pump was a Mobi
    /// is inferred from that, not recorded. It changes no delivery (`.benign`). The t:slim P1 refused it.
    ///
    /// PrimeTubingSuspend: Tandem's Mobi app sends it before ChangeCartridge when a tubing fill is under way
    /// and not suspended (its load sequence, readable Java; empty cargo, as pumpX2 builds it). `.delivery`.
    ///
    /// The rest of the app's settings screens, each built as its readable cargo class builds it, which matches
    /// pumpX2's bytes (`MobiParityWriteTests`): the profile's insulin duration and carb entry (`SetIDPSettings`,
    /// `.delivery`), the low-insulin and Auto-Off alerts, the site-change, BG and missed-meal reminders, the CGM
    /// high/low, rise/fall and out-of-range alerts, and the CGM sensor type (`.settings`; Auto-Off `.delivery`,
    /// as the pump stops delivery when it fires). `SetIDPSettings` has pumpX2 captures of the request and two
    /// status-0 replies in pumpX2's tests, but nothing ties those to a Mobi.
    private static let mobiUntested: Set<MessageKey> = [
        MessageKey(PlaySoundRequest.self),
        MessageKey(PrimeTubingSuspendRequest.self),
        MessageKey(SetIDPSettingsRequest.self),
        MessageKey(SetLowInsulinAlertRequest.self),
        MessageKey(SetAutoOffAlertRequest.self),
        MessageKey(SetSiteChangeReminderRequest.self),
        MessageKey(SetBgReminderRequest.self),
        MessageKey(SetMissedMealBolusReminderRequest.self),
        MessageKey(CgmHighLowAlertRequest.self),
        MessageKey(CgmRiseFallAlertRequest.self),
        MessageKey(CgmOutOfRangeAlertRequest.self),
        MessageKey(SetSensorTypeRequest.self)
    ]

    /// Tandem's Mobi app's developer-menu writes (its `DMVViewModel`). Its release build can't reach that menu,
    /// and TandemKit sends none of these in a release build, to any pump. In a DEBUG build a caller can turn them
    /// on for a Mobi (`LinkConfiguration.allowsDeveloperWrites`, off by default); they are on no t:slim's table.
    /// Each needs a call that grants exactly `.destructive`: a `.delivery` grant, which ranks higher, doesn't
    /// send one. None is on a real Mobi's record, and each always goes as an untested write, after the link
    /// holds, whatever this app has recorded about it.
    ///
    /// - FactoryResetB: the menu's factory reset sends it with `FactoryResetBRequest.tandemKey`, the pump's
    ///   serial (PumpVersion) and shelf mode off, only at API 3.3 or later and only with insulin delivery
    ///   stopped (the menu's reset handler).
    /// - ActivateShelfMode: empty cargo, at API 3.0 or later (the menu's shelf-mode handler).
    /// - SendTipsControlGenericTest (Tandem's TipsControlGenericTest, and its IBC override): six uint32
    ///   parameters, the first a test type from 1 to 4, sent when the pump's control features report the test
    ///   feature. For the IBC override (type 1) the app refuses a charge outside 0 to 101 percent
    ///   (`TandemPumpControlClientImpl`). It says the command needs Tandem's test pump firmware.
    ///
    /// The API floors can't trigger on a Mobi the link connects to (3.8 up to below 4.0); they stay as
    /// Tandem's checks. CreateHistoryLog, the menu's fourth write, is never sent (`unframedWrites`).
    public static let developerWrites: Set<MessageKey> = [
        MessageKey(FactoryResetBRequest.self),
        MessageKey(ActivateShelfModeRequest.self),
        MessageKey(SendTipsControlGenericTestRequest.self)
    ]

    /// Writes TandemKit never sends, to any pump, in any build, because their framing on a Mobi is on no
    /// record. CreateHistoryLog: Tandem's class (`com.tandemdiabetes.ble.message.history.CreateHistoryLogRequest`)
    /// sets its characteristic, signing and opcode in native code; only its cargo, a u32 count, is readable.
    /// pumpX2 builds it unsigned on the current-status characteristic. Sent wrong, it could reach the pump as
    /// another command; sent right, on Tandem's test firmware it fills the history log and pushes out the real
    /// logs.
    public static let unframedWrites: Set<MessageKey> = [
        MessageKey(CreateHistoryLogRequest.self)
    ]

    /// The type each developer write must be: a request of another type on the same key never passes as one.
    static let developerWriteTypes: [MessageKey: ObjectIdentifier] = [
        MessageKey(FactoryResetBRequest.self): ObjectIdentifier(FactoryResetBRequest.self),
        MessageKey(ActivateShelfModeRequest.self): ObjectIdentifier(ActivateShelfModeRequest.self),
        MessageKey(SendTipsControlGenericTestRequest.self): ObjectIdentifier(SendTipsControlGenericTestRequest.self)
    ]

    /// The API version below which Tandem's app refuses a developer write.
    static let developerWriteMinimumApi: [MessageKey: ApiVersion] = [
        MessageKey(FactoryResetBRequest.self): ApiVersion(major: 3, minor: 3),
        MessageKey(ActivateShelfModeRequest.self): .v3
    ]

    /// Whether `message` may be sent to a pump of `model`. An unsigned message always may, except one in
    /// `unframedWrites`. This never allows a developer write (`developerWrites`). For a pump whose model isn't
    /// known, only a signed write every model allows.
    public static func isAllowedSignedWrite(_ message: some Message, on model: PumpModel?) -> Bool {
        isAllowedWrite(message, on: model, allowingDeveloperWrites: false)
    }

    static func isAllowedWrite(
        _ message: some Message, on model: PumpModel?, allowingDeveloperWrites: Bool
    ) -> Bool {
        if unframedWrites.contains(MessageKey(message)) { return false }
        if developerWrites.contains(MessageKey(message)) {
            #if DEBUG
            return allowingDeveloperWrites && model == .mobi && hasDeveloperWriteCargo(message)
            #else
            return false
            #endif
        }
        guard message.signed else { return true }
        guard let model else { return PumpModel.allCases.allSatisfy { isAllowedSignedWrite(message, on: $0) } }
        // DismissNotification's kind is checked in the bytes that go out, not the message's properties: kinds 0
        // to 3 go to both models, kind 4 (a malfunction acknowledgement, ids 0 to 25) to a Mobi only, a t:slim's
        // malfunctions not being acknowledged remotely, and any other kind to no pump.
        if message is DismissNotificationRequest {
            guard message.cargo.count == DismissNotificationRequest.props.size else { return false }
            switch message.cargo[4] {
            case 0...3: break
            case 4:
                guard model == .mobi, isMalfunctionAcknowledgement(message) else { return false }
            default: return false
            }
        }
        if allowedSignedWrites[model]?.contains(MessageKey(message)) == true { return true }
        #if BenchWrites
        return benchSignedWrites.contains(MessageKey(message)) && !message.props.modifiesInsulinDelivery
        #else
        return false
        #endif
    }

    /// Whether `message` is a malfunction acknowledgement as Tandem's Mobi app sends one: a DismissNotification
    /// whose cargo is kind 4 for a malfunction id of 0 to 25, with no extra action.
    public static func isMalfunctionAcknowledgement(_ message: some Message) -> Bool {
        guard message is DismissNotificationRequest, message.cargo.count == DismissNotificationRequest.props.size,
            message.cargo[4] == UInt8(NotificationKind.malfunction.rawValue), message.cargo[5] == 0
        else { return false }
        return DismissNotificationRequest.malfunctionIds.contains(Int(Bytes.readUint32(message.cargo, 0)))
    }

    /// Whether `message` may be sent to a pump of at least one of `models`: a write none allows is refused
    /// before the pump is even known.
    public static func isAllowedSignedWrite(_ message: some Message, onAnyOf models: [PumpModel]) -> Bool {
        models.contains { isAllowedSignedWrite(message, on: $0) }
    }

    #if DEBUG
    /// DEBUG builds only: `isAllowedSignedWrite(_:on:)`, and with `allowingDeveloperWrites` a developer write
    /// (`developerWrites`) to a Mobi too, in the form Tandem's app sends it. A release build has neither this
    /// nor any way to send one.
    public static func isAllowedSignedWrite(
        _ message: some Message, on model: PumpModel?, allowingDeveloperWrites: Bool
    ) -> Bool {
        isAllowedWrite(message, on: model, allowingDeveloperWrites: allowingDeveloperWrites)
    }

    /// DEBUG builds only: `isAllowedSignedWrite(_:onAnyOf:)` with developer writes as above.
    public static func isAllowedSignedWrite(
        _ message: some Message, onAnyOf models: [PumpModel], allowingDeveloperWrites: Bool
    ) -> Bool {
        models.contains { isAllowedWrite(message, on: $0, allowingDeveloperWrites: allowingDeveloperWrites) }
    }

    /// DEBUG builds only: whether a developer write passes the checks Tandem's app makes on the connected
    /// pump: its API floor (`developerWriteMinimumApi`), and for FactoryResetB that the serial is this pump's.
    /// An unknown API version or serial fails. Whether insulin delivery is stopped, which Tandem's app also
    /// checks before FactoryResetB, isn't something the link knows: that check is the caller's.
    public static func meetsDeveloperWriteChecks(
        _ message: some Message, apiVersion: ApiVersion?, serialNumber: UInt32?
    ) -> Bool {
        let key = MessageKey(message)
        guard developerWrites.contains(key) else { return true }
        if let floor = developerWriteMinimumApi[key] {
            guard let apiVersion, apiVersion >= floor else { return false }
        }
        if key == MessageKey(FactoryResetBRequest.self) {
            guard let serialNumber, hasDeveloperWriteCargo(message),
                Bytes.readUint32(message.cargo, 4) == serialNumber
            else { return false }
        }
        return true
    }

    /// Whether a developer write is of its own type and in a form Tandem's app sends: FactoryResetB with Tandem's
    /// key and shelf mode off (the app never sends it on); a test command of type 1 to 4, an IBC override (1) at
    /// 0 to 101 percent; each at its full size.
    static func hasDeveloperWriteCargo(_ message: some Message) -> Bool {
        let key = MessageKey(message)
        guard developerWriteTypes[key] == ObjectIdentifier(type(of: message)),
            message.cargo.count == message.props.size
        else { return false }
        switch key {
        case MessageKey(FactoryResetBRequest.self):
            return Bytes.readUint32(message.cargo, 0) == FactoryResetBRequest.tandemKey && message.cargo[8] == 0
        case MessageKey(SendTipsControlGenericTestRequest.self):
            let test = Bytes.readUint32(message.cargo, 0)
            return (1...4).contains(test) && (test != 1 || Bytes.readUint32(message.cargo, 4) <= 101)
        default:
            return true
        }
    }
    #endif

    #if BenchWrites
    /// Bench builds only: the signed write the bench tests on a pump, on top of each model's (a Mobi's own
    /// table already has it, so this widens only the t:slim's). This
    /// exists only when a dependent enables the `BenchWrites` trait, which only the bench package
    /// does, so no app binary contains it. It doesn't change insulin delivery, and it still needs
    /// its own per-call grant.
    public static let benchSignedWrites: Set<MessageKey> = [
        MessageKey(ChangeTimeDateRequest.self)
    ]
    #endif

    // MARK: Compiled-in evidence

    /// P1: t:slim X2, API 2.5, legacy pairing, no cartridge, no CGM. P2: t:slim X2, API 4.0, JPAKE.
    static let p1 = SupportEvidence.Scope.modelAPI(.tslim, .v2_5)
    static let p2 = SupportEvidence.Scope.modelAPI(.tslim, .v4)
    /// Real Mobis, at whatever firmware answered: the records span API 3.5 to 3.8.
    static let mobi = SupportEvidence.Scope.model(.mobi)

    /// Class-level evidence by command. Sources: the T-1 bench matrix on P1 (2026-08-23/24, kept on
    /// the `archive/experimental/2026-10-31` tag), the 2026-08-07 P1 probe, and the old app's use of P2
    /// (with a cartridge, and its 2026-08-29 diagnostics export, which listed a read as rejected after
    /// any error, not only BAD_OPCODE).
    static let classEvidence: [MessageKey: [SupportEvidence]] = {
        var e: [MessageKey: [SupportEvidence]] = [:]
        func add(
            _ types: [any Message.Type], _ result: SupportEvidence.Result, _ source: SupportEvidence.Source,
            _ scope: SupportEvidence.Scope, _ note: String
        ) {
            for t in types {
                let key = MessageKey(characteristic: t.props.characteristic, opCode: t.props.opCode)
                e[key, default: []].append(SupportEvidence(result: result, source: source, scope: scope, note: note))
            }
        }

        // P1, reads that answered in the T-1 sweep.
        add(
            [
                AlarmStatusRequest.self, AlertStatusRequest.self, ApiVersionRequest.self,
                BasalLimitSettingsRequest.self, BolusCalcDataSnapshotRequest.self, ControlIQIOBRequest.self,
                ControlIQInfoV1Request.self, ControlIQInfoV2Request.self, ControlIQSleepScheduleRequest.self,
                CurrentActiveIdpValuesRequest.self, CurrentBasalStatusRequest.self, CurrentBatteryV1Request.self,
                CurrentBatteryV2Request.self, CurrentBolusStatusRequest.self, ExtendedBolusStatusRequest.self,
                GlobalMaxBolusSettingsRequest.self, HighestAamRequest.self, HistoryLogStatusRequest.self,
                HomeScreenMirrorRequest.self, InsulinStatusRequest.self, LastBGRequest.self,
                LastBolusStatusRequest.self, LastBolusStatusV2Request.self, LocalizationRequest.self,
                MalfunctionStatusRequest.self, NonControlIQIOBRequest.self, ProfileStatusRequest.self,
                PumpFeaturesV1Request.self, PumpFeaturesV2Request.self, PumpGlobalsRequest.self,
                PumpSettingsRequest.self, PumpVersionBRequest.self, PumpVersionRequest.self,
                RemindersRequest.self, TempRateRequest.self, TimeSinceResetRequest.self
            ], .supported, .bench, p1, "answered in the T-1 bench sweep on P1")
        // P1, CGM reads that answered with no sensor paired.
        add(
            [
                CGMStatusRequest.self, CGMHardwareInfoRequest.self, CGMGlucoseAlertSettingsRequest.self,
                CGMRateAlertSettingsRequest.self, CGMOORAlertSettingsRequest.self, CurrentEGVGuiDataRequest.self
            ], .supported, .bench, p1, "answered on P1 with no CGM sensor paired (T-1)")
        // HistoryLog drew op-77 once in the T-1 sweep, but the app reads it on P1, and settling a bolus
        // from history depends on it: never pre-marked unsupported or suspected.
        add([HistoryLogRequest.self], .supported, .device, p1, "read by the app on P1")
        // P1, reads that drew op-77 and a link drop in the T-1 sweep.
        add(
            [
                LoadStatusRequest.self, ExtendedBolusStatusV2Request.self, TempRateStatusRequest.self,
                BasalIQStatusRequest.self, BasalIQSettingsRequest.self, BasalIQAlertInfoRequest.self,
                BleSoftwareInfoRequest.self, SecretMenuRequest.self, CreateHistoryLogRequest.self,
                StreamDataReadinessRequest.self
            ], .unsupported, .bench, p1, "op-77 and a link drop in the T-1 bench sweep on P1")
        // IDPSettings and IDPSegment carry no class evidence. The T-1 sweep drew op-77 for both, but it sent
        // them with an empty cargo (they take 1 and 2 bytes), the way it also "failed" HistoryLog. t:connect
        // sends both to every t:slim after each ProfileStatus reply, with no API check, and Mobi on every
        // connect, so they go out as ordinary untested reads.
        add(
            [GetG6TransmitterHardwareInfoRequest.self, GetSavedG7PairingCodeRequest.self], .unsupported, .bench, p1,
            "op-77 and a link drop on P1 with no CGM sensor paired; may differ with one")
        add(
            [CurrentEgvGuiDataV2Request.self], .unsupported, .device, p1,
            "op-77 and a link drop on P1; it caused the old app's reconnect loop")

        // P1, signed writes. Accepted: the remote-bolus family. BolusPermission was accepted but not
        // granted, because P1 has no cartridge.
        add(
            [
                BolusPermissionRequest.self, CancelBolusRequest.self, RemoteCarbEntryRequest.self,
                RemoteBgEntryRequest.self
            ],
            .supported, .bench, p1, "signed write accepted on P1")
        // Rejected with op-77 and a drop. Not allowed anyway; kept so the evidence is in one place.
        add(
            [
                PlaySoundRequest.self, UserInteractionRequest.self, ChangeControlIQSettingsRequest.self,
                SetMaxBolusLimitRequest.self, SetMaxBasalLimitRequest.self, SetLowInsulinAlertRequest.self,
                SetAutoOffAlertRequest.self, SetPumpSoundsRequest.self, ChangeTimeDateRequest.self
            ], .unsupported, .bench, p1, "signed write rejected on P1: op-77 and a link drop")
        add(
            [SetModesRequest.self, SetTempRateRequest.self], .unsupported, .bench, p1,
            "signed write rejected on P1 in the 2026-08-07 probe (upstream marks it Mobi-only)")

        // P2, from the old app in use.
        add(
            [
                BolusPermissionRequest.self, InitiateBolusRequest.self, CancelBolusRequest.self,
                RemoteCarbEntryRequest.self, RemoteBgEntryRequest.self, DismissNotificationRequest.self
            ],
            .supported, .device, p2, "used by the old app on P2 with a cartridge")
        add(
            [HistoryLogStatusRequest.self, HistoryLogRequest.self], .supported, .device, p2,
            "settled boluses from history on P2")
        add(
            [LastBolusStatusV2Request.self], .unsupported, .device, p2,
            "op-77 on P2, so a completed bolus can't be settled from it")
        // InsulinStatus, HomeScreenMirror and CurrentBatteryV2 were listed here too, from the same old app,
        // which counted any error as a rejection. Nothing confirmed them, and the dose path needs
        // HomeScreenMirror's CGM state, so a rejection of those three now comes only from a unit's own
        // evidence.
        add(
            [LoadStatusRequest.self], .unsupported, .device, p2,
            "listed as rejected by the old app on P2, which rejected a read on any error; unconfirmed")

        // Mobi: only what a real Mobi is on record answering, never what an app's code sends. A record
        // proves the pump took the bytes that were sent, and those match ours only where an oracle test
        // says so. No Mobi op-77 is on record, so nothing here is unsupported.
        add(
            [ApiVersionRequest.self, PumpVersionRequest.self, TimeSinceResetRequest.self], .supported, .record, mobi,
            "answered every connect of a third-party iOS app that drives a real Mobi, and in pumpX2's captures")
        add(
            [
                PumpVersionBRequest.self, CommonSoftwareInfoRequest.self, LastBolusStatusV3Request.self,
                UnknownMobiOpcode110Request.self
            ], .supported, .record, mobi, "a real Mobi's reply is captured in pumpX2's or jwoglom's tests")
        add(
            [CurrentBolusStatusRequest.self], .supported, .record, mobi,
            "read through every bolus of three days of a real Mobi's logs under a third-party iOS app")
        add(
            [BolusPermissionRequest.self, InitiateBolusRequest.self], .supported, .record, mobi,
            "a real Mobi's history log records it taking this from a third-party iOS app, 156 boluses in a row")
        add(
            [CancelBolusRequest.self], .supported, .record, mobi,
            "taken by a real Mobi while its bolus was requesting (a third-party iOS app), and after an extended "
                + "bolus from Tandem's app (status 0 captured)")
        add(
            [DismissNotificationRequest.self], .supported, .record, mobi,
            "status 0 captured from a real Mobi for reminders and alerts (Tandem's app); in a real Mobi's history "
                + "log from a third-party iOS app")
        add(
            [RemoteBgEntryRequest.self], .supported, .record, mobi,
            "a real Mobi's history log records it taking one from Tandem's app, as a G7 calibration")
        add(
            [
                SetTempRateRequest.self, StopTempRateRequest.self, SuspendPumpingRequest.self,
                ResumePumpingRequest.self
            ], .supported, .record, mobi,
            "a real Mobi's history log records it taking this from a third-party iOS app; status 0 captured from "
                + "Tandem's app")
        add(
            [
                SetModesRequest.self, EnterChangeCartridgeModeRequest.self, ExitChangeCartridgeModeRequest.self,
                EnterFillTubingModeRequest.self, ExitFillTubingModeRequest.self, FillCannulaRequest.self,
                StartDexcomG6SensorSessionRequest.self, StopDexcomCGMSensorSessionRequest.self,
                SetDexcomG7PairingCodeRequest.self, SetG6TransmitterIdRequest.self, ChangeTimeDateRequest.self,
                DisconnectPumpRequest.self, SetMaxBolusLimitRequest.self, SetMaxBasalLimitRequest.self,
                CreateIDPRequest.self, DeleteIDPRequest.self, RenameIDPRequest.self, SetActiveIDPRequest.self,
                SetIDPSegmentRequest.self, ChangeControlIQSettingsRequest.self, SetSleepScheduleRequest.self,
                SetQuickBolusSettingsRequest.self, SetPumpAlertSnoozeRequest.self, SetPumpSoundsRequest.self
            ], .supported, .record, mobi,
            "status 0 captured from a real Mobi answering Tandem's app")
        return e
    }()
}
