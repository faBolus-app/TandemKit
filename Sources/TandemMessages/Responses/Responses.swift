import Foundation

/// Inbound (pump → app) response messages. Ports of `response/**`. Each parses its cargo in
/// `init(cargo:)`; parsing is validated byte-exact by encoding a response through the oracle
/// and round-tripping it back (see OracleParityTests).
public protocol ResponseMessage: Message {
    init(cargo: [UInt8])
}

/// Pump API version (major/minor). `response/currentStatus/ApiVersionResponse` (opcode 33, 4 bytes).
/// The version never names the model: API 4.0 is a t:slim X2 and 3.5 to 3.11 are Mobis on record, but the
/// t:slim's 3.x versions overlap the Mobi's. The model comes from the advertised name, checked against the
/// model number in PumpVersion (`TandemLink`'s identification step).
public struct ApiVersionResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 33, size: 4, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var majorVersion: Int = 0
    public private(set) var minorVersion: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 4 {
            majorVersion = Bytes.readShort(raw, 0)
            minorVersion = Bytes.readShort(raw, 2)
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = ApiVersionResponse(cargo: raw) }
}

/// IOB read for non-Control-IQ pumps. `response/currentStatus/NonControlIQIOBResponse` (op 39, 12B).
public struct NonControlIQIOBResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 39, size: 12, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var iob: UInt32 = 0  // milliunits
    public private(set) var timeRemainingSeconds: UInt32 = 0
    public private(set) var totalIOB: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 12 {
            iob = Bytes.readUint32(raw, 0)
            timeRemainingSeconds = Bytes.readUint32(raw, 4)
            totalIOB = Bytes.readUint32(raw, 8)
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = NonControlIQIOBResponse(cargo: raw) }
    public var iobUnits: Double { Double(iob) / 1000.0 }
}

/// Control-IQ info (closed-loop state, current user mode). `response/currentStatus/ControlIQInfoV2Response`
/// (op 179, 19B). `currentUserModeType`/`controlStateType` expose Sleep/Exercise + CIQ activity.
public struct ControlIQInfoV2Response: ResponseMessage {
    public static let props = MessageProps(opCode: 179, size: 19, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var closedLoopEnabled = false
    public private(set) var currentUserModeType = 0
    public private(set) var controlStateType = 0
    public private(set) var exerciseChoice = 0
    public private(set) var exerciseTimeRemainingSeconds: UInt32 = 0
    /// The Control-IQ settings Tandem's Mobi app shows and edits (its `ControlIqInfoB`, readable Java; pumpX2
    /// reads the same bytes): the weight (u16) in `weightUnitRaw` (the ordinal of Tandem's `WeightUnit`: 0 not
    /// set, 1 pounds, 2 kilograms, 3 unknown; as `ChangeControlIQSettingsRequest.WeightUnit`), and the total daily
    /// insulin in whole units. The app's Control-IQ screen takes a weight or total of 0 as not set.
    public private(set) var weight = 0
    public private(set) var weightUnitRaw = 0
    public private(set) var totalDailyInsulinUnits = 0
    /// Bytes 6 to 8, as Tandem's app names them: the previous user mode (as `currentUserModeType`), the last
    /// user-mode request (`SetModesRequest.ModeCommand`'s numbers), and the suggested delivery status (0 normal,
    /// 1 increase, 2 decrease, 3 hypo light). pumpX2 leaves them unnamed.
    public private(set) var previousUserModeType = 0
    public private(set) var lastUserModeRequest = 0
    public private(set) var suggestedDeliveryStatus = 0
    /// The exercise duration chosen, in seconds (u32 at 11).
    public private(set) var exerciseDurationSeconds: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 19 {
            closedLoopEnabled = raw[0] != 0
            weight = Bytes.readShort(raw, 1)
            weightUnitRaw = Int(raw[3])
            totalDailyInsulinUnits = Int(raw[4])
            currentUserModeType = Int(raw[5])
            previousUserModeType = Int(raw[6])
            lastUserModeRequest = Int(raw[7])
            suggestedDeliveryStatus = Int(raw[8])
            controlStateType = Int(raw[9])
            exerciseChoice = Int(raw[10])
            exerciseDurationSeconds = Bytes.readUint32(raw, 11)
            exerciseTimeRemainingSeconds = Bytes.readUint32(raw, 15)
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = ControlIQInfoV2Response(cargo: raw) }
}

/// Last fingerstick blood-glucose entered on the pump. `response/currentStatus/LastBGResponse` (op 51, 7B).
public struct LastBGResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 51, size: 7, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var bgTimestamp: UInt32 = 0
    public private(set) var bgValue: Int = 0
    public private(set) var bgSourceId: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 7 {
            bgTimestamp = Bytes.readUint32(raw, 0)
            bgValue = Bytes.readShort(raw, 4)
            bgSourceId = Int(raw[6])
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = LastBGResponse(cargo: raw) }
}

/// Ack for a suspend-pumping command (signed). `response/control/SuspendPumpingResponse` (op 0x9D, 1B).
public struct SuspendPumpingResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x9D, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never default to status 0 (== accepted). Unreachable
        // via ResponseParser (length-guarded + HMAC-verified first), but a direct caller must not decode
        // an empty/truncated frame as an ACCEPTED suspend.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SuspendPumpingResponse(cargo: raw) }
    /// status 0 = accepted.
    public var accepted: Bool { status == 0 }
}

/// Ack for a resume-pumping command (signed). `response/control/ResumePumpingResponse` (op 0x9B, 1B).
public struct ResumePumpingResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x9B, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never default to status 0 (== accepted). Unreachable
        // via ResponseParser (length-guarded + HMAC-verified first), but a direct caller must not decode
        // an empty/truncated frame as an ACCEPTED resume.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ResumePumpingResponse(cargo: raw) }
    /// status 0 = accepted.
    public var accepted: Bool { status == 0 }
}

/// Ack for a set-temp-rate command (signed). `response/control/SetTempRateResponse` (op 0xA5, 4B).
/// `tempRateId` cross-references the `TempRateActivatedHistoryLog` event.
public struct SetTempRateResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xA5, size: 4, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: a reply built empty never reads as accepted.
    public private(set) var status = 1
    public private(set) var tempRateId = 0
    /// Byte 3, Tandem's Mobi app's `TemporaryBasalType`: 0 successfully set, 1 a request parameter invalid,
    /// 2 invalid pump state, 3 a temp rate already active (`TemporaryBasalCargo`, readable Java). The app looks
    /// only at the ACK; -1 for a short reply. pumpX2's captured success reads 0.
    public private(set) var temporaryBasalType = -1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — the status decode itself must be guarded, not just
        // tempRateId's partial (length-3) read, or an empty/truncated buffer defaults status to 0 (== accepted).
        // Unreachable via ResponseParser (length-guarded + HMAC-verified first), but a direct caller must
        // not decode an empty/truncated frame as an ACCEPTED temp-rate change.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        tempRateId = Bytes.readShort(raw, 1)
        if raw.count >= 4 { temporaryBasalType = Int(raw[3]) }
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetTempRateResponse(cargo: raw) }
    /// status 0 = accepted.
    public var accepted: Bool { status == 0 }
}

/// Ack for a stop-temp-rate command (signed). `response/control/StopTempRateResponse` (op 0xA7, 3B).
/// `tempRateId` cross-references the `TempRateCompletedHistoryLog` event.
public struct StopTempRateResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xA7, size: 3, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: a reply built empty never reads as accepted.
    public private(set) var status = 1
    public private(set) var tempRateId = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — a truncated/empty ack must never decode status 0
        // (== accepted) for a delivery-affecting stop-temp-rate. Unreachable via ResponseParser
        // (length-guarded + HMAC-verified), but a direct caller must not read an ACCEPTED stop from an
        // empty/truncated frame. Mirrors the already-hardened SetTempRateResponse.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        tempRateId = Bytes.readShort(raw, 1)
    }
    public mutating func parse(_ raw: [UInt8]) { self = StopTempRateResponse(cargo: raw) }
    /// status 0 = accepted.
    public var accepted: Bool { status == 0 }
}

/// Acks for the cartridge-change / fill-tubing / fill-cannula workflow (signed CONTROL, status@0).
public struct EnterChangeCartridgeModeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x91, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = EnterChangeCartridgeModeResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}
public struct ExitChangeCartridgeModeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x93, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ExitChangeCartridgeModeResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}
public struct EnterFillTubingModeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x95, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = EnterFillTubingModeResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}
public struct ExitFillTubingModeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x97, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ExitFillTubingModeResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}
public struct FillCannulaResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x99, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = FillCannulaResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for prime-tubing-suspend (signed CONTROL). `PrimeTubingSuspendResponse` (op 0xEF, 3B).
/// statusCode@0, reserve@2.
public struct PrimeTubingSuspendResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xEF, size: 3, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var statusCode = 0
    public private(set) var reserve = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never decode statusCode 0 (== accepted) from a
        // truncated/empty prime-tubing-suspend ack.
        guard raw.count >= Self.props.size else {
            statusCode = 1
            return
        }
        statusCode = Int(raw[0])
        reserve = Int(raw[2])
    }
    public mutating func parse(_ raw: [UInt8]) { self = PrimeTubingSuspendResponse(cargo: raw) }
    public var accepted: Bool { statusCode == 0 }
}

/// Ack for set-max-bolus-limit (signed CONTROL). `SetMaxBolusLimitResponse` (op 0x87, 1B).
public struct SetMaxBolusLimitResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x87, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: a reply built empty never reads as accepted.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetMaxBolusLimitResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-max-basal-limit (signed CONTROL). `SetMaxBasalLimitResponse` (op 0x89, 1B).
public struct SetMaxBasalLimitResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0x89, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: a reply built empty never reads as accepted.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetMaxBasalLimitResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-low-insulin-alert (signed CONTROL). `SetLowInsulinAlertResponse` (op 0xDF, 1B).
public struct SetLowInsulinAlertResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xDF, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetLowInsulinAlertResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-auto-off-alert (signed CONTROL). `SetAutoOffAlertResponse` (op 0xE1, 1B).
public struct SetAutoOffAlertResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xE1, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetAutoOffAlertResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-modes (signed CONTROL). `SetModesResponse` (op 0xCD, 1B).
public struct SetModesResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xCD, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: a reply built empty never reads as accepted.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetModesResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-active-IDP (signed CONTROL). `SetActiveIDPResponse` (op 0xED, 1B).
public struct SetActiveIDPResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xED, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: a reply built empty never reads as accepted.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetActiveIDPResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for play-sound / find-my-pump (signed CONTROL). `PlaySoundResponse` (op 0xF5, 1B).
public struct PlaySoundResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xF5, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = PlaySoundResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-pump-sounds (signed CONTROL). `SetPumpSoundsResponse` (op 0xE5, 1B).
public struct SetPumpSoundsResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xE5, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise.
    public private(set) var status = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetPumpSoundsResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for change-time-date (signed CONTROL). `ChangeTimeDateResponse` (op 0xD7, 1B).
public struct ChangeTimeDateResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xD7, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ChangeTimeDateResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for a remote carb entry (signed CONTROL). `RemoteCarbEntryResponse` (op 0xF3, 1B).
public struct RemoteCarbEntryResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xF3, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = RemoteCarbEntryResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for a remote BG entry (signed CONTROL). `RemoteBgEntryResponse` (op 0xB7, 1B).
public struct RemoteBgEntryResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xB7, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = RemoteBgEntryResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for start-G6-sensor-session (signed CONTROL). `StartDexcomG6SensorSessionResponse` (op 0xB3, 1B).
public struct StartDexcomG6SensorSessionResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xB3, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = StartDexcomG6SensorSessionResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for stop-CGM-sensor-session (signed CONTROL). `StopDexcomCGMSensorSessionResponse` (op 0xB5, 1B).
public struct StopDexcomCGMSensorSessionResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xB5, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = StopDexcomCGMSensorSessionResponse(cargo: raw) }
    public var accepted: Bool { status == 0 }
}

/// Ack for set-sensor-type (signed CONTROL). `SetSensorTypeResponse` (op 0xC1, 2B).
/// status@0, statusAcknowledgement@1.
public struct SetSensorTypeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xC1, size: 2, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise.
    public private(set) var status = 1
    public private(set) var statusAcknowledgement = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never decode status 0 (== accepted) from a
        // truncated/empty set-sensor-type ack.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        statusAcknowledgement = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetSensorTypeResponse(cargo: raw) }
    /// Status 0 and byte 1 0. Tandem's Mobi app reads byte 1 as a status acknowledgement: 0 success, 1 session
    /// active, 2 invalid type, 3 malfunction, 4 missing support package, 5 invalid screen state.
    public var accepted: Bool { status == 0 && statusAcknowledgement == 0 }
}

/// Ack for set-G7-pairing-code (signed CONTROL). `SetDexcomG7PairingCodeResponse` (op 0xFD, 2B). Byte 0 is
/// the status, as pumpX2 reads it. Byte 1, which pumpX2 builds as 0 and doesn't read, is the G7 pairing status
/// in Tandem's Mobi app (its JoinG7 reply): 0 success, 3 invalid pairing code. A status of 0 alone isn't taken
/// as an accepted code, so a reply naming an invalid code is never read as accepted. That byte's meaning is the
/// app's code, unverified on a pump; the captures of a Mobi taking a code show both bytes 0.
public struct SetDexcomG7PairingCodeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xFD, size: 2, signed: true, type: .response, characteristic: .control)

    /// Byte 1, by Tandem's Mobi app's numbering. Only the values it names in its code are named here.
    public enum PairingStatus: Sendable, Equatable {
        case success
        case invalidPairingCode
        case other(Int)

        init(_ raw: Int) {
            switch raw {
            case 0: self = .success
            case 3: self = .invalidPairingCode
            default: self = .other(raw)
            }
        }
    }

    public var cargo: [UInt8]
    public private(set) var status = 0
    public private(set) var pairingStatus = PairingStatus.other(-1)
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        pairingStatus = PairingStatus(Int(raw[1]))
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetDexcomG7PairingCodeResponse(cargo: raw) }
    /// The pump took the request and the code: status 0 and pairing status success.
    public var accepted: Bool { status == 0 && pairingStatus == .success }
}

/// Ack for a cancel-bolus command (a.k.a. BolusTermination) — signed.
/// `response/control/CancelBolusResponse` (op 0xA1, 5B). statusId@0, bolusId short@1, reasonId@3.
public struct CancelBolusResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xA1, size: 5, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var statusId = 0
    public private(set) var bolusId = 0
    public private(set) var reasonId = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer. `wasCancelled == (statusId == 0 && reasonId == 0)`,
        // so a fully-empty cargo would otherwise decode "your bolus was cancelled" from ZERO pump bytes.
        // Set BOTH statusId and reasonId to a non-success sentinel so `wasCancelled` can never be true from
        // a truncated/empty frame (unreachable via ResponseParser, but a direct caller must fail closed).
        guard raw.count >= Self.props.size else {
            statusId = 1
            reasonId = 1
            return
        }
        statusId = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        reasonId = Int(raw[3])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CancelBolusResponse(cargo: raw) }
    /// statusId 0 = SUCCESS, reasonId 0 = NO_ERROR (2 = invalid/already delivered).
    public var wasCancelled: Bool { statusId == 0 && reasonId == 0 }
}

/// Ack for releasing a pending bolus permission (signed). Closes out the potential bolus in the
/// history logs. `response/control/BolusPermissionReleaseResponse` (op 0xF1, 1B). status@0.
public struct BolusPermissionReleaseResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 0xF1, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = BolusPermissionReleaseResponse(cargo: raw) }
    /// status 0 = SUCCESS.
    public var released: Bool { status == 0 }
}

/// Pump-wide settings: low-insulin threshold, cannula prime size, auto-shutdown, feature lock,
/// OLED timeout. `response/currentStatus/PumpSettingsResponse` (op 83, 9B).
/// lowInsulinThreshold@0, cannulaPrimeSize@1, autoShutdownEnabled@2, autoShutdownDuration short@3,
/// featureLock@5, oledTimeout@6, status short@7.
public struct PumpSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 83, size: 9, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var lowInsulinThreshold = 0
    public private(set) var cannulaPrimeSize = 0
    public private(set) var autoShutdownEnabled = 0
    public private(set) var autoShutdownDuration = 0
    public private(set) var featureLock = 0
    public private(set) var oledTimeout = 0
    public private(set) var status = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 9 else { return }
        lowInsulinThreshold = Int(raw[0])
        cannulaPrimeSize = Int(raw[1])
        autoShutdownEnabled = Int(raw[2])
        autoShutdownDuration = Bytes.readShort(raw, 3)
        featureLock = Int(raw[5])
        oledTimeout = Int(raw[6])
        status = Bytes.readShort(raw, 7)
    }
    public mutating func parse(_ raw: [UInt8]) { self = PumpSettingsResponse(cargo: raw) }
}

/// Global pump settings: quick-bolus config + per-category annunciation (audio/vibrate) modes.
/// `response/currentStatus/PumpGlobalsResponse` (op 87, 14B). quickBolusEnabled@0,
/// quickBolusIncrementUnits short@1, quickBolusIncrementCarbs short@3, quickBolusEntryType@5,
/// quickBolusStatus@6, then buttonAnnun@7…fillTubingAnnun@13.
public struct PumpGlobalsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 87, size: 14, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var quickBolusEnabledRaw = 0
    public private(set) var quickBolusIncrementUnits = 0
    public private(set) var quickBolusIncrementCarbs = 0
    public private(set) var quickBolusEntryType = 0
    public private(set) var quickBolusStatus = 0
    public private(set) var buttonAnnun = 0
    public private(set) var quickBolusAnnun = 0
    public private(set) var bolusAnnun = 0
    public private(set) var reminderAnnun = 0
    public private(set) var alertAnnun = 0
    public private(set) var alarmAnnun = 0
    public private(set) var fillTubingAnnun = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 14 else { return }
        quickBolusEnabledRaw = Int(raw[0])
        quickBolusIncrementUnits = Bytes.readShort(raw, 1)
        quickBolusIncrementCarbs = Bytes.readShort(raw, 3)
        quickBolusEntryType = Int(raw[5])
        quickBolusStatus = Int(raw[6])
        buttonAnnun = Int(raw[7])
        quickBolusAnnun = Int(raw[8])
        bolusAnnun = Int(raw[9])
        reminderAnnun = Int(raw[10])
        alertAnnun = Int(raw[11])
        alarmAnnun = Int(raw[12])
        fillTubingAnnun = Int(raw[13])
    }
    public mutating func parse(_ raw: [UInt8]) { self = PumpGlobalsResponse(cargo: raw) }
    public var quickBolusEnabled: Bool { quickBolusEnabledRaw == 1 }
}

/// Extended (dual/square-wave) bolus status. `response/currentStatus/ExtendedBolusStatusV2Response`
/// (op 183, 22B). bolusStatus@0, bolusId short@1, timestamp uint32@5, requestedVolume uint32@9
/// (mU), duration uint32@13, bolusSource@17, secondsSincePumpReset uint32@18.
public struct ExtendedBolusStatusV2Response: ResponseMessage {
    public static let props = MessageProps(opCode: 183, size: 22, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var bolusStatus = 0
    public private(set) var bolusId = 0
    public private(set) var timestamp = 0
    public private(set) var requestedVolume = 0
    public private(set) var duration = 0
    public private(set) var bolusSource = 0
    public private(set) var secondsSincePumpReset = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 22 else { return }
        bolusStatus = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        timestamp = Int(Bytes.readUint32(raw, 5))
        requestedVolume = Int(Bytes.readUint32(raw, 9))
        duration = Int(Bytes.readUint32(raw, 13))
        bolusSource = Int(raw[17])
        secondsSincePumpReset = Int(Bytes.readUint32(raw, 18))
    }
    public mutating func parse(_ raw: [UInt8]) { self = ExtendedBolusStatusV2Response(cargo: raw) }
    public var requestedUnits: Double { Double(requestedVolume) / 1000.0 }
}

/// The CGM session's state, byte 0 of `CGMStatusResponse` and `CgmStatusV2Response`. The ids are pumpX2's
/// `CGMStatusResponse.SessionState` (SESSION_STOPPED 0, SESSION_START_PENDING 1, SESSION_ACTIVE 2,
/// SESSION_STOP_PENDING 3), which t:connect's `SessionStateEnum` matches; `CgmStatusV2Response.SessionState`
/// numbers 0 to 3 the same way. Any other id is `unknown(id)`, never a guess.
///
/// Start pending is not active: t:connect's Control-IQ display counts both as a session, so an app that
/// needs to tell them apart reads this, not `sessionActive`.
public enum CGMSessionState: Sendable, Hashable {
    case stopped
    case startPending
    case active
    case stopPending
    /// An id pumpX2 doesn't list. Build values with `init(id:)`: `.unknown(2)` written by hand has id 2
    /// but isn't equal to `.active`.
    case unknown(Int)

    public init(id: Int) {
        switch id {
        case 0: self = .stopped
        case 1: self = .startPending
        case 2: self = .active
        case 3: self = .stopPending
        default: self = .unknown(id)
        }
    }

    /// The id on the wire.
    public var id: Int {
        switch self {
        case .stopped: 0
        case .startPending: 1
        case .active: 2
        case .stopPending: 3
        case .unknown(let id): id
        }
    }
}

/// CGM session status. `response/currentStatus/CGMStatusResponse` (op 81, 10B). sessionStateId@0,
/// lastCalibrationTimestamp uint32@1, sensorStartedTimestamp uint32@5, transmitterBatteryStatusId@9.
public struct CGMStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 81, size: 10, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var sessionStateId = 0
    public private(set) var lastCalibrationTimestamp = 0
    public private(set) var sensorStartedTimestamp = 0
    public private(set) var transmitterBatteryStatusId = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 10 else { return }
        sessionStateId = Int(raw[0])
        lastCalibrationTimestamp = Int(Bytes.readUint32(raw, 1))
        sensorStartedTimestamp = Int(Bytes.readUint32(raw, 5))
        transmitterBatteryStatusId = Int(raw[9])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CGMStatusResponse(cargo: raw) }
    /// Byte 0 as pumpX2 names it.
    public var sessionState: CGMSessionState { CGMSessionState(id: sessionStateId) }
    /// True only for SESSION_ACTIVE (2). Start pending (1) is false; read `sessionState` for it.
    public var sessionActive: Bool { sessionState == .active }
}

/// CGM session status, v2 (adds session duration/remaining, sensor type, grace period).
/// `response/currentStatus/CgmStatusV2Response` (op 191, 20B). sessionStateId@0,
/// lastCalibrationTimestamp uint32@1, sensorStartedTimestamp uint32@5, transmitterBatteryStatusId@9,
/// sessionDurationSeconds uint32@10, sessionTimeRemainingSeconds uint32@14, cgmSensorTypeId@18,
/// gracePeriod@19.
public struct CgmStatusV2Response: ResponseMessage {
    public static let props = MessageProps(opCode: 191, size: 20, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var sessionStateId = 0
    public private(set) var lastCalibrationTimestamp = 0
    public private(set) var sensorStartedTimestamp = 0
    public private(set) var transmitterBatteryStatusId = 0
    public private(set) var sessionDurationSeconds = 0
    public private(set) var sessionTimeRemainingSeconds = 0
    public private(set) var cgmSensorTypeId = 0
    public private(set) var gracePeriod = false
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 20 else { return }
        sessionStateId = Int(raw[0])
        lastCalibrationTimestamp = Int(Bytes.readUint32(raw, 1))
        sensorStartedTimestamp = Int(Bytes.readUint32(raw, 5))
        transmitterBatteryStatusId = Int(raw[9])
        sessionDurationSeconds = Int(Bytes.readUint32(raw, 10))
        sessionTimeRemainingSeconds = Int(Bytes.readUint32(raw, 14))
        cgmSensorTypeId = Int(raw[18])
        gracePeriod = (raw[19] & 0xFF) != 0
    }
    public mutating func parse(_ raw: [UInt8]) { self = CgmStatusV2Response(cargo: raw) }
    /// Byte 0 as pumpX2 names it. pumpX2's own `CgmStatusV2Response.SessionState` calls every other id
    /// UNKNOWN; here it is `unknown(id)`.
    public var sessionState: CGMSessionState { CGMSessionState(id: sessionStateId) }
    /// True only for SESSION_ACTIVE (2). Start pending (1) is false; read `sessionState` for it.
    public var sessionActive: Bool { sessionState == .active }
    /// Byte 18 as t:connect names it.
    public var sensorType: CGMSensorType { CGMSensorType(id: cgmSensorTypeId) }
}

/// The CGM the pump runs a session with, byte 18 of `CgmStatusV2Response` and `CGMStatusCResponse`. The ids
/// are t:connect's `CGMType` (0 not applicable, 1 Dexcom G6, 2 FreeStyle Libre 2, 3 Dexcom G7, 4 FreeStyle
/// Libre 3). pumpX2's `CgmSensorType` agrees on 0 to 3 and calls 4 UNKNOWN. Any other id is `unknown(id)`.
public enum CGMSensorType: Sendable, Hashable {
    case notApplicable
    case dexcomG6
    case libre2
    case dexcomG7
    case libre3
    /// An id neither app lists. Build values with `init(id:)`: `.unknown(3)` written by hand has id 3 but
    /// isn't equal to `.dexcomG7`.
    case unknown(Int)

    public init(id: Int) {
        switch id {
        case 0: self = .notApplicable
        case 1: self = .dexcomG6
        case 2: self = .libre2
        case 3: self = .dexcomG7
        case 4: self = .libre3
        default: self = .unknown(id)
        }
    }

    /// The id on the wire.
    public var id: Int {
        switch self {
        case .notApplicable: 0
        case .dexcomG6: 1
        case .libre2: 2
        case .dexcomG7: 3
        case .libre3: 4
        case .unknown(let id): id
        }
    }
}

/// CGM session status, form C: form B's 20 bytes with the sensor warm-up appended.
/// `response/currentStatus/CGMStatusCResponse` (op 205, 24B), t:connect's `CGMStatusResponseC`. Form B's
/// fields at form B's offsets, then sensorWarmupDurationSeconds uint16@20 and
/// remainingWarmupDurationSeconds uint16@22.
public struct CGMStatusCResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 205, size: 24, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var sessionStateId = 0
    public private(set) var lastCalibrationTimestamp = 0
    public private(set) var sensorStartedTimestamp = 0
    public private(set) var transmitterBatteryStatusId = 0
    public private(set) var sessionDurationSeconds = 0
    public private(set) var sessionTimeRemainingSeconds = 0
    public private(set) var cgmSensorTypeId = 0
    public private(set) var gracePeriod = false
    public private(set) var sensorWarmupDurationSeconds = 0
    public private(set) var remainingWarmupDurationSeconds = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 24 else { return }
        sessionStateId = Int(raw[0])
        lastCalibrationTimestamp = Int(Bytes.readUint32(raw, 1))
        sensorStartedTimestamp = Int(Bytes.readUint32(raw, 5))
        transmitterBatteryStatusId = Int(raw[9])
        sessionDurationSeconds = Int(Bytes.readUint32(raw, 10))
        sessionTimeRemainingSeconds = Int(Bytes.readUint32(raw, 14))
        cgmSensorTypeId = Int(raw[18])
        gracePeriod = raw[19] != 0
        sensorWarmupDurationSeconds = Bytes.readShort(raw, 20)
        remainingWarmupDurationSeconds = Bytes.readShort(raw, 22)
    }
    public mutating func parse(_ raw: [UInt8]) { self = CGMStatusCResponse(cargo: raw) }
    /// Byte 0 as pumpX2 names it.
    public var sessionState: CGMSessionState { CGMSessionState(id: sessionStateId) }
    /// True only for SESSION_ACTIVE (2). Start pending (1) is false; read `sessionState` for it.
    public var sessionActive: Bool { sessionState == .active }
    /// Byte 18 as t:connect names it.
    public var sensorType: CGMSensorType { CGMSensorType(id: cgmSensorTypeId) }
}

/// CGM transmitter/sensor hardware identifier string. `response/currentStatus/CGMHardwareInfoResponse`
/// (op 97, 17B). hardwareInfoString = 16-byte string@0, lastByte@16.
public struct CGMHardwareInfoResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 97, size: 17, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var hardwareInfoString = ""
    public private(set) var lastByte = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 17 else { return }
        hardwareInfoString = Bytes.readString(raw, 0, 16)
        lastByte = Int(raw[16])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CGMHardwareInfoResponse(cargo: raw) }
    /// Byte 16, the CGM alerts' sound profile as Tandem's Mobi app names it (`annunciationProfile`: 0 vibrate,
    /// 1 soft, 2 normal, 3 hypo-repeat). Nil for a reply too short to hold it, rather than a valid-looking 0.
    public var cgmAnnunciationProfile: Int? { cargo.count >= Self.props.size ? lastByte : nil }
}

/// Settings for one insulin-delivery profile. `response/currentStatus/IDPSettingsResponse`
/// (op 65, 23B). idpId@0, name=16-byte string@1, numberOfProfileSegments@17,
/// insulinDuration short@18 (min), maxBolus short@20 (mU), carbEntry@22.
public struct IDPSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 65, size: 23, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var idpId = 0
    public private(set) var name = ""
    public private(set) var numberOfProfileSegments = 0
    public private(set) var insulinDuration = 0  // minutes
    public private(set) var maxBolus = 0  // milliunits
    public private(set) var carbEntry = false
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 23 else { return }
        idpId = Int(raw[0])
        name = Bytes.readString(raw, 1, 16)
        numberOfProfileSegments = Int(raw[17])
        insulinDuration = Bytes.readShort(raw, 18)
        maxBolus = Bytes.readShort(raw, 20)
        carbEntry = raw[22] != 0
    }
    public mutating func parse(_ raw: [UInt8]) { self = IDPSettingsResponse(cargo: raw) }
    public var maxBolusUnits: Double { Double(maxBolus) / 1000.0 }
}

/// One time-segment of an insulin-delivery profile. `response/currentStatus/IDPSegmentResponse`
/// (op 67, 15B). idpId@0, segmentIndex@1, profileStartTime short@2 (min-of-day),
/// profileBasalRate short@4 (mU/hr), profileCarbRatio uint32@6 (1000-inc), profileTargetBG
/// short@10 (mg/dL), profileISF short@12 (mg/dL/U), idpStatusId@14.
public struct IDPSegmentResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 67, size: 15, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var idpId = 0
    public private(set) var segmentIndex = 0
    public private(set) var profileStartTime = 0  // minutes past midnight
    public private(set) var profileBasalRate = 0  // milliunits/hr
    public private(set) var profileCarbRatio = 0  // 1000-increments
    public private(set) var profileTargetBG = 0  // mg/dL
    public private(set) var profileISF = 0  // mg/dL per unit
    public private(set) var idpStatusId = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 15 else { return }
        idpId = Int(raw[0])
        segmentIndex = Int(raw[1])
        profileStartTime = Bytes.readShort(raw, 2)
        profileBasalRate = Bytes.readShort(raw, 4)
        profileCarbRatio = Int(Bytes.readUint32(raw, 6))
        profileTargetBG = Bytes.readShort(raw, 10)
        profileISF = Bytes.readShort(raw, 12)
        idpStatusId = Int(raw[14])
    }
    public mutating func parse(_ raw: [UInt8]) { self = IDPSegmentResponse(cargo: raw) }
    public var basalRateUnitsPerHour: Double { Double(profileBasalRate) / 1000.0 }
    public var carbRatioGramsPerUnit: Double { Double(profileCarbRatio) / 1000.0 }
}

/// Control-IQ info, v1 firmware. `response/currentStatus/ControlIQInfoV1Response` (op 105, 10B).
/// closedLoop@0, weight short@1, weightUnit@3, totalDailyInsulin@4, currentUserModeType@5,
/// controlStateType@9. (V2 at op 179 carries exercise fields; this is the older layout.)
public struct ControlIQInfoV1Response: ResponseMessage {
    public static let props = MessageProps(opCode: 105, size: 10, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var closedLoopEnabled = false
    public private(set) var weight = 0
    public private(set) var weightUnit = 0
    public private(set) var totalDailyInsulin = 0
    public private(set) var currentUserModeType = 0
    public private(set) var controlStateType = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 10 else { return }
        closedLoopEnabled = raw[0] != 0
        weight = Bytes.readShort(raw, 1)
        weightUnit = Int(raw[3])
        totalDailyInsulin = Int(raw[4])
        currentUserModeType = Int(raw[5])
        controlStateType = Int(raw[9])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ControlIQInfoV1Response(cargo: raw) }
}

/// Pump feature bitmask (which capabilities the pump firmware supports).
/// `response/currentStatus/PumpFeaturesV1Response` (op 79, 8B). uint64 bitmask@0.
public struct PumpFeaturesV1Response: ResponseMessage {
    public static let props = MessageProps(opCode: 79, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var featureBitmask: UInt64 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 8 { featureBitmask = Bytes.readUint64(raw, 0) }
    }
    public mutating func parse(_ raw: [UInt8]) { self = PumpFeaturesV1Response(cargo: raw) }
    private func has(_ bit: UInt64) -> Bool { featureBitmask & bit != 0 }
    public var dexcomG5Supported: Bool { has(1) }
    public var dexcomG6Supported: Bool { has(2) }
    public var basalIQSupported: Bool { has(4) }
    public var controlIQSupported: Bool { has(1024) }
    public var basalLimitSupported: Bool { has(262144) }
    public var controlIQProSupported: Bool { has(8388608) }
    public var blePumpControlSupported: Bool { has(268435456) }
    public var pumpSettingsInIdpGuiSupported: Bool { has(536870912) }
}

/// Cartridge-load / prime-tubing status. `response/currentStatus/LoadStatusResponse` (op 21, 3B).
/// isLoadingActive@0, loadStateId@1, primeStatusId@2.
public struct LoadStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 21, size: 3, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var isLoadingActiveId = 0
    public private(set) var loadStateId = 0
    public private(set) var primeStatusId = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 3 else { return }
        isLoadingActiveId = Int(raw[0])
        loadStateId = Int(raw[1])
        primeStatusId = Int(raw[2])
    }
    public mutating func parse(_ raw: [UInt8]) { self = LoadStatusResponse(cargo: raw) }
    public var isLoadingActive: Bool { isLoadingActiveId != 0 }

    /// Byte 1's PRIME_TUBING and byte 2's SUSPENDED, in Tandem's Mobi app's `LoadState` and
    /// `PrimeTubingStatus` (readable Java; byte 2 is read only while byte 1 is PRIME_TUBING).
    public static let primeTubingLoadState = 2
    public static let primeTubingSuspendedStatus = 4

    /// Whether Tandem's Mobi app would send PrimeTubingSuspend before ChangeCartridge: a tubing fill is under
    /// way (PRIME_TUBING) and not already suspended. Its load sequence then sends PrimeTubingSuspend,
    /// SuspendPumping and ChangeCartridge; with the fill suspended, SuspendPumping and ChangeCartridge; with no
    /// fill, ChangeCartridge alone. False for a short reply.
    public var needsPrimeTubingSuspend: Bool {
        cargo.count >= Self.props.size && loadStateId == Self.primeTubingLoadState
            && primeStatusId != Self.primeTubingSuspendedStatus
    }
}

/// Insulin-delivery-profile (IDP) slot overview. `response/currentStatus/ProfileStatusResponse`
/// (op 63, 8B). Slot 0 is always the active profile; a slot value of -1 (0xFF) means empty.
/// numberOfProfiles@0, then slot0..slot5 @1..6, activeSegmentIndex@7. Query slot details with
/// an IDPSettingsRequest for that id.
public struct ProfileStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 63, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var numberOfProfiles = 0
    public private(set) var idpSlotIds: [Int] = []  // all six raw slot ids (may be -1)
    public private(set) var activeSegmentIndex = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 8 else { return }
        numberOfProfiles = Int(Int8(bitPattern: raw[0]))
        idpSlotIds = (1...6).map { Int(Int8(bitPattern: raw[$0])) }  // -1 sentinel for empty slots
        activeSegmentIndex = Int(Int8(bitPattern: raw[7]))
    }
    public mutating func parse(_ raw: [UInt8]) { self = ProfileStatusResponse(cargo: raw) }
    /// The active profile id (always slot 0), or -1 if no profiles exist.
    public var activeIdpId: Int { idpSlotIds.first ?? -1 }
    /// Present slot ids restricted to numberOfProfiles.
    public var presentIdpIds: [Int] { Array(idpSlotIds.prefix(max(0, numberOfProfiles))) }
}

/// Currently-active IDP parameter values for the active time segment.
/// `response/currentStatus/CurrentActiveIdpValuesResponse` (op 0x97, 10B). Capture-backed layout:
/// carbRatio uint32@0 (1000-increments), targetBg uint16@4 (mg/dL), insulinDuration uint16@6 (min),
/// ISF uint16@8. Byte 5 is the targetBg high byte (0 for real-world targets < 256).
///
/// Ground truth is the real hardware capture `7017000073002c012800` (present in upstream's own
/// test suite, cited in `gh pr diff 102 --repo jwoglom/pumpx2`): bytes `73 00` at offset 4 decode
/// to targetBg == 115 (a sane IDP target). Independently re-derived by Codex (OWNER-DECISIONS.md
/// 2026-08-16, HIGH confidence for the observed 10-byte layout). The earlier byte@5 read decoded
/// this capture as 0 (garbage); the old overlapping upstream `readShort(raw,5)` decoded it as 11264.
/// `Bytes.readShort(raw, 4)` (not `Int(raw[4])`) is used so a future targetBg > 255 is not truncated.
///
/// NO CLEAN ORACLE BACKING (owner-acknowledged, deliberate): the pinned cliparser oracle is itself
/// DEFECTIVE for this field — its `buildCargo` writes targetBg at byte 5 with byte 4 = padding and
/// its parse reads `readShort(raw,5)` (asserting 11264) — so no OracleRunner vector can validate the
/// byte-4 offset by construction. The capture-based `ResponseDirectTests.currentActiveIdpValuesCaptureTargetBgAtByte4`
/// is the substitute ground truth; the oracle-derived parity vectors defer targetBg to that test.
///
/// Unverified against a pump capture: the byte-4 offset is confirmed only on the primary pinned
/// pump (`t:slim X2 · Control-IQ+ 7.10.2`). An unverified decompiled-Mobi rationale reads targetBg
/// at byte 5, and the wire layout may differ by t:slim SOFTWARE VERSION as well as by pump family
/// (t:slim vs Mobi). Byte-4 trust is GATED — not asserted — until confirmed live per (pump family,
/// firmware version) (faBolus docs/UNVERIFIED-GUESSES.md #7); if a genuine byte-5 variant is
/// captured, decoding must become variant-aware keyed on (pump family, firmware version). Nothing may
/// rely on it for dosing until then.
public struct CurrentActiveIdpValuesResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 0x97, size: 10, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var currentCarbRatio = 0  // 1000-increments (10000 = 10 g/U)
    public private(set) var currentTargetBg = 0  // mg/dL (uint16 LE @4; capture-backed, bench-gated)
    public private(set) var currentInsulinDuration = 0  // minutes
    public private(set) var currentIsf = 0  // mg/dL per unit
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 10 else { return }
        currentCarbRatio = Int(Bytes.readUint32(raw, 0))
        currentTargetBg = Bytes.readShort(raw, 4)
        currentInsulinDuration = Bytes.readShort(raw, 6)
        currentIsf = Bytes.readShort(raw, 8)
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentActiveIdpValuesResponse(cargo: raw) }
    /// Carb ratio in grams per unit.
    public var carbRatioGramsPerUnit: Double { Double(currentCarbRatio) / 1000.0 }
}

/// Global max-bolus limit + factory default (milliunits). `GlobalMaxBolusSettingsResponse`
/// (op 0x8D, 4B). maxBolus short@0, maxBolusDefault short@2.
public struct GlobalMaxBolusSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 0x8D, size: 4, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var maxBolus = 0  // milliunits
    public private(set) var maxBolusDefault = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 4 else { return }
        maxBolus = Bytes.readShort(raw, 0)
        maxBolusDefault = Bytes.readShort(raw, 2)
    }
    public mutating func parse(_ raw: [UInt8]) { self = GlobalMaxBolusSettingsResponse(cargo: raw) }
    public var maxBolusUnits: Double { Double(maxBolus) / 1000.0 }
}

/// Max basal-rate limit + factory default (milliunits/hr). `BasalLimitSettingsResponse`
/// (op 0x8B, 8B). basalLimit uint32@0, basalLimitDefault uint32@4.
public struct BasalLimitSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 0x8B, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var basalLimit = 0  // milliunits/hr
    public private(set) var basalLimitDefault = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 8 else { return }
        basalLimit = Int(Bytes.readUint32(raw, 0))
        basalLimitDefault = Int(Bytes.readUint32(raw, 4))
    }
    public mutating func parse(_ raw: [UInt8]) { self = BasalLimitSettingsResponse(cargo: raw) }
    public var basalLimitUnitsPerHour: Double { Double(basalLimit) / 1000.0 }
}

/// Pump firmware/hardware version + identifiers. `response/currentStatus/PumpVersionResponse`
/// (op 85, 48B).
public struct PumpVersionResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 85, size: 48, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var armSwVer: UInt32 = 0
    public private(set) var mspSwVer: UInt32 = 0
    public private(set) var serialNum: UInt32 = 0
    public private(set) var partNum: UInt32 = 0
    public private(set) var pumpRev = ""
    public private(set) var modelNum: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 48 {
            armSwVer = Bytes.readUint32(raw, 0)
            mspSwVer = Bytes.readUint32(raw, 4)
            serialNum = Bytes.readUint32(raw, 16)
            partNum = Bytes.readUint32(raw, 20)
            pumpRev = Bytes.readString(raw, 24, 8)
            modelNum = Bytes.readUint32(raw, 44)
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = PumpVersionResponse(cargo: raw) }
}

/// What the pump home screen is showing (icon ids + CGM display flags).
/// `response/currentStatus/HomeScreenMirrorResponse` (op 57, 9B).
public struct HomeScreenMirrorResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 57, size: 9, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var cgmTrendIconId = 0
    public private(set) var cgmAlertIconId = 0
    public private(set) var statusIcon0Id = 0
    public private(set) var statusIcon1Id = 0
    public private(set) var bolusStatusIconId = 0
    public private(set) var basalStatusIconId = 0
    public private(set) var apControlStateIconId = 0
    public private(set) var remainingInsulinPlusIcon = false
    public private(set) var cgmDisplayData = false
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 9 {
            cgmTrendIconId = Int(raw[0])
            cgmAlertIconId = Int(raw[1])
            statusIcon0Id = Int(raw[2])
            statusIcon1Id = Int(raw[3])
            bolusStatusIconId = Int(raw[4])
            basalStatusIconId = Int(raw[5])
            apControlStateIconId = Int(raw[6])
            remainingInsulinPlusIcon = raw[7] != 0
            cgmDisplayData = raw[8] != 0
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = HomeScreenMirrorResponse(cargo: raw) }

    /// The **pump's own** CGM trend icon. This is the authoritative trend: it is the glyph the pump is
    /// displaying on its home screen, so rendering it cannot disagree with the pump.
    ///
    /// Prefer this over deriving an arrow from `CurrentEgvGuiDataV2Response.trendRate`: a client-side
    /// derivation has to guess Tandem's bucket boundaries, and — critically — has no way to express
    /// `noArrow`, which the pump uses whenever it has no trend to show. Ids match upstream
    /// `HomeScreenMirrorResponse.CGMTrendIcon`.
    public enum CGMTrendIcon: Int, Sendable {
        case noArrow = 0, doubleUp = 1, up = 2, upRight = 3, flat = 4, downRight = 5, down = 6, doubleDown = 7
    }
    public var cgmTrendIcon: CGMTrendIcon? { CGMTrendIcon(rawValue: cgmTrendIconId) }

    /// Trend icons 8-13 are the Check BG variants a Libre 2 or 3 shows when its reading may not be
    /// accurate (up, up-right, flat, down-right, down, none, in that order). `cgmTrendIcon` is `nil` for
    /// them, so they render no arrow. Not in pumpX2's `CGMTrendIcon`, and unverified on a t:slim: no
    /// recording has a Libre.
    public var isCheckBG: Bool { (8...13).contains(cgmTrendIconId) }

    /// The CGM state the pump's home screen shows in place of a number. Only `noError` shows the reading.
    /// 0 to 8, 11 to 17 and 255 are pumpX2's `HomeScreenMirrorResponse.CGMAlertIcon`; 18 to 24 (a session to
    /// restart, a Libre 2 warming up) are not in pumpX2 and are unverified on a t:slim. Which icon a t:slim
    /// shows in which sensor state is unverified for all of them.
    public enum CGMAlertIcon: Int, Sendable, CaseIterable {
        case startup1 = 0, startup2 = 1, startup3 = 2, startup4 = 3
        case calibrate = 4, startupCalibrate = 5, checkmarkBloodDrop = 6
        case errorHighWedge = 7, errorLowWedge = 8
        case replaceSensor = 11, replaceTransmitter = 12, outOfRange = 13, failedSensor = 14
        case tripleDashes = 15, low = 16, high = 17, restartSession = 18
        case libre2Startup1 = 19, libre2Startup2 = 20, libre2Startup3 = 21
        case libre2Startup4 = 22, libre2Startup5 = 23, libre2Startup6 = 24
        case noError = 255

        /// A warm-up icon: the sensor has no reading yet.
        public var isStartup: Bool {
            switch self {
            case .startup1, .startup2, .startup3, .startup4, .libre2Startup1, .libre2Startup2, .libre2Startup3,
                .libre2Startup4, .libre2Startup5, .libre2Startup6:
                return true
            default: return false
            }
        }
    }
    /// The pump's CGM alert icon, or `nil` for an id outside the known set.
    public var cgmAlertIcon: CGMAlertIcon? { CGMAlertIcon(rawValue: cgmAlertIconId) }

    /// The basal state the pump's home screen shows. Ids are pumpX2's `HomeScreenMirrorResponse.BasalStatusIcon`;
    /// which icon a t:slim shows in which delivery state is unverified.
    public enum BasalStatusIcon: Int, Sendable, CaseIterable {
        case basal = 0, zeroBasal = 1, tempRate = 2, zeroTempRate = 3, suspend = 4, basalIQSuspend = 5
        case increaseBasal = 6, attenuatedBasal = 7, hide = 200
    }
    /// The pump's basal icon, or `nil` for an id outside the known set.
    public var basalStatusIcon: BasalStatusIcon? { BasalStatusIcon(rawValue: basalStatusIconId) }

    /// The bolus icon the pump's home screen shows: a bolus running, a Control-IQ automatic bolus running,
    /// or one of the two security-PIN locks. Ids and the byte (4) are pumpX2's `BolusStatusIcon`; which icon a
    /// t:slim shows in which state is unverified.
    public enum BolusStatusIcon: Int, Sendable, CaseIterable {
        case bolus = 0, autoBolus = 1, lockSecurityPin = 2, lockSecurityPinCGMGraphActive = 3, hide = 200
    }
    /// The pump's bolus icon, or `nil` for an id outside the known set.
    public var bolusStatusIcon: BolusStatusIcon? { BolusStatusIcon(rawValue: bolusStatusIconId) }

    /// The first status icon: `aam` (pumpX2's name, meaning unknown), the CGM transmitter, or the transmitter
    /// out of range. Ids and the byte (2) are pumpX2's `StatusIcon0`, unverified on a t:slim.
    public enum StatusIcon0: Int, Sendable, CaseIterable {
        case aam = 0, cgmTransmitter = 1, cgmTransmitterOutOfRange = 4, hide = 200
    }
    /// The pump's first status icon, or `nil` for an id outside the known set.
    public var statusIcon0: StatusIcon0? { StatusIcon0(rawValue: statusIcon0Id) }

    /// The second status icon: `aam` (pumpX2's name, meaning unknown) or the blood drop of a calibration due.
    /// Ids and the byte (3) are pumpX2's `StatusIcon1`, unverified on a t:slim.
    public enum StatusIcon1: Int, Sendable, CaseIterable {
        case aam = 0, bloodDrop = 1, hide = 200
    }
    /// The pump's second status icon, or `nil` for an id outside the known set.
    public var statusIcon1: StatusIcon1? { StatusIcon1(rawValue: statusIcon1Id) }

    /// The pump's trend as a Unicode arrow, or `""` when the pump is showing **no arrow** — including
    /// for an unrecognized icon id, because inventing a direction is worse than showing none.
    public var cgmTrendArrow: String {
        switch cgmTrendIcon {
        case .doubleUp: return "⇈"
        case .up: return "↑"
        case .upRight: return "↗"
        case .flat: return "→"
        case .downRight: return "↘"
        case .down: return "↓"
        case .doubleDown: return "⇊"
        case .noArrow, .none: return ""
        }
    }
}

/// Temp-basal-rate status. `response/currentStatus/TempRateStatusResponse` (op 31, 16B).
public struct TempRateStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 31, size: 16, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var active = false
    public private(set) var tempRateId = 0
    /// The temp rate's percent of the profile's basal, unsigned, at byte 3: pumpX2's `percentage`, Tandem's
    /// Mobi app's `TempRateStatusB.percentage` (readable Kotlin, `readUint16(b[3])` of the one byte), and
    /// what jwoglom's driver matches a running temp by on real Mobis. No capture of this reply is on record.
    public private(set) var percentage = 0
    public private(set) var startTimeRaw: UInt32 = 0
    public private(set) var secondsSincePumpReset: UInt32 = 0
    public private(set) var durationSeconds: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 16 {
            active = raw[0] != 0
            tempRateId = Bytes.readShort(raw, 1)
            percentage = Int(raw[3])
            startTimeRaw = Bytes.readUint32(raw, 4)
            secondsSincePumpReset = Bytes.readUint32(raw, 8)
            durationSeconds = Bytes.readUint32(raw, 12)
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = TempRateStatusResponse(cargo: raw) }
}

/// Battery read for older (non-V2) pumps. `response/currentStatus/CurrentBatteryV1Response` (op 53, 2B).
public struct CurrentBatteryV1Response: ResponseMessage {
    public static let props = MessageProps(opCode: 53, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var currentBatteryAbc = 0
    public private(set) var currentBatteryIbc = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 2 {
            currentBatteryAbc = Int(raw[0])
            currentBatteryIbc = Int(raw[1])
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentBatteryV1Response(cargo: raw) }
    public var batteryPercent: Int { currentBatteryIbc }
}

/// IOB read (Control-IQ). `response/currentStatus/ControlIQIOBResponse` (opcode 109, 17 bytes).
public struct ControlIQIOBResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 109, size: 17, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var mudaliarIOB: UInt32 = 0  // milliunits
    public private(set) var timeRemainingSeconds: UInt32 = 0
    /// The Mudaliar IOB at the end of the last bolus, milliunits: on a t:slim at API 4.0 it equals the IOB
    /// the history's BolusCompleted record gives, and it holds still between boluses.
    public private(set) var mudaliarTotalIOB: UInt32 = 0
    public private(set) var swan6hrIOB: UInt32 = 0
    public private(set) var iobType: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        mudaliarIOB = Bytes.readUint32(raw, 0)
        timeRemainingSeconds = Bytes.readUint32(raw, 4)
        mudaliarTotalIOB = Bytes.readUint32(raw, 8)
        swan6hrIOB = Bytes.readUint32(raw, 12)
        iobType = Int(raw[16])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ControlIQIOBResponse(cargo: raw) }
    /// IOB in insulin units. Uses `swan6hrIOB` — verified on hardware (t:slim X2, Control-IQ+
    /// 7.10.2) to match the value the pump displays, unlike `mudaliarIOB`.
    public var iobUnits: Double { Double(swan6hrIOB) / 1000.0 }
}

/// In-progress bolus status. `response/currentStatus/CurrentBolusStatusResponse` (opcode 45,
/// 15 bytes). `statusId`: 0 = already delivered / invalid (none active), 1 = delivering,
/// 2 = requesting. Used to detect when a bolus finishes so the UI can keep a live cancel window.
public struct CurrentBolusStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 45, size: 15, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var statusId: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var requestedVolume: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 15 {
            statusId = Int(raw[0])
            bolusId = Bytes.readShort(raw, 1)
            requestedVolume = Bytes.readUint32(raw, 9)
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentBolusStatusResponse(cargo: raw) }
    /// True while the pump is still requesting or delivering this bolus.
    public var isActive: Bool { statusId == 1 || statusId == 2 }
}

/// Insulin remaining. `response/currentStatus/InsulinStatusResponse` (opcode 37, 4 bytes).
public struct InsulinStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 37, size: 4, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var currentInsulinAmount: Int = 0  // units remaining
    /// Byte 2: how the pump estimates the cartridge, `fillStatus` named. pumpX2 calls it `isEstimate`.
    public private(set) var fillStatusId: Int = 0
    /// Byte 3: the low-insulin threshold, units.
    public private(set) var insulinLowAmount: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        currentInsulinAmount = Bytes.readShort(raw, 0)
        fillStatusId = Int(raw[2])
        insulinLowAmount = Int(raw[3])
    }
    public mutating func parse(_ raw: [UInt8]) { self = InsulinStatusResponse(cargo: raw) }

    /// The cartridge's fill estimate: normal, "plus" (more than the gauge shows), low or empty. The values are
    /// the ones Tandem's Mobi app reads from this byte; which a t:slim sends when is unverified.
    public enum FillStatus: Int, Sendable, CaseIterable {
        case normal = 0, plus = 1, low = 2, empty = 3
    }
    /// The fill estimate, or `nil` for an id outside the known set.
    public var fillStatus: FillStatus? { FillStatus(rawValue: fillStatusId) }
}

/// Battery. `response/currentStatus/CurrentBatteryV2Response` (opcode 145, 11 bytes).
public struct CurrentBatteryV2Response: ResponseMessage {
    public static let props = MessageProps(opCode: 145, size: 11, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var currentBatteryAbc: Int = 0
    public private(set) var currentBatteryIbc: Int = 0  // battery percent
    public private(set) var chargingStatus: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        currentBatteryAbc = Int(raw[0])
        currentBatteryIbc = Int(raw[1])
        chargingStatus = Int(raw[2])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentBatteryV2Response(cargo: raw) }
    public var batteryPercent: Int { currentBatteryIbc }
}

/// Current CGM reading + trend (GUI data, V2). `response/currentStatus/CurrentEgvGuiDataV2Response`
/// (opcode 193, 8 bytes). `cgmReading` is mg/dL; `trendRate` is a signed rate (sign → arrow).
/// Backing fields shared by the V1 (`CurrentEGVGuiDataResponse`) and V2 (`CurrentEgvGuiDataV2Response`)
/// EGV reads, which carry identical cargo semantics. Carries the five computed properties that used
/// to be duplicated byte-for-byte across both structs, so they cannot drift again — the rationale
/// behind each one is on its own doc comment in the extension below.
public protocol EgvGuiData {
    var cgmReading: Int { get }  // mg/dL
    var egvStatusId: Int { get }
    var trendRate: Int { get }  // signed, 0.1 mg/dL/min units
}

/// The status of a CGM reading, as the pump reports it.
public enum EGVStatus: Int, Sendable {
    case invalid = 0, valid = 1, low = 2, high = 3, unavailable = 4
}

public extension EgvGuiData {
    /// The reading's status, or `nil` for an id outside the known set.
    var egvStatus: EGVStatus? { EGVStatus(rawValue: egvStatusId) }

    /// `trendRate` is a signed byte in 0.1 mg/dL/min units (matches the pump's ±12.7 range).
    var trendRateMgDlPerMin: Double { Double(trendRate) / 10.0 }

    /// `true` when `trendRate` is a **sentinel** rather than a real rate.
    ///
    /// Dexcom-family encodings reserve the extreme signed-byte values for "rate unavailable"; this
    /// project's own G6 decoder guards for exactly that (`DexcomG6Kit.GlucoseRxMessage`:
    /// `guard glucose.trend > Int8.min, glucose.trend < Int8.max`). Without this guard `0x7f` decodes
    /// as +12.7 mg/dL/min and reads as a rapid rise — the mechanism behind the reported "app shows
    /// double-up when the pump shows no arrow" defect.
    ///
    /// Unverified against a pump capture: the sentinel value is inferred from the sibling Dexcom
    /// decoder and from the upstream reference, not confirmed on hardware.
    var trendRateIsUnavailable: Bool {
        trendRate >= Int(Int8.max) || trendRate <= Int(Int8.min)
    }

    /// The trend rate, or `nil` when the pump has no usable rate — either the EGV frame itself is not
    /// valid (`hasValidReading` is false for status INVALID/UNAVAILABLE) or the rate is a sentinel.
    var trendRateIfKnown: Double? {
        guard hasValidReading, !trendRateIsUnavailable else { return nil }
        return trendRateMgDlPerMin
    }

    /// A trend arrow derived client-side from `trendRate`, or `nil` when the rate is unknown.
    ///
    /// **Prefer `HomeScreenMirrorResponse.cgmTrendArrow`** — the pump's own home-screen icon, which by
    /// construction agrees with the pump display and can say "no arrow". This derivation has to guess
    /// Tandem's bucket boundaries, so it can disagree with the pump. Retained only so a caller that has
    /// not yet polled `HomeScreenMirrorRequest` has something to fall back on, and it returns `nil`
    /// rather than a fabricated direction whenever the rate is not known.
    var trendArrow: String? { EgvTrend.arrow(forRate: trendRateIfKnown) }

    /// EGV status per upstream: 0=INVALID, 1=VALID, 2=LOW, 3=HIGH, 4=UNAVAILABLE. LOW and HIGH carry a
    /// number, but the sensor is beyond its range, so the number is not the glucose.
    var hasValidReading: Bool {
        (egvStatusId == 1 || egvStatusId == 2 || egvStatusId == 3) && cgmReading > 0 && cgmReading < 600
    }
}

public struct CurrentEgvGuiDataV2Response: ResponseMessage, EgvGuiData {
    public static let props = MessageProps(opCode: 193, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var bgReadingTimestampSeconds: UInt32 = 0
    public private(set) var cgmReading: Int = 0  // mg/dL
    public private(set) var egvStatusId: Int = 0
    public private(set) var trendRate: Int = 0  // signed (Int8)
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        bgReadingTimestampSeconds = Bytes.readUint32(raw, 0)
        cgmReading = Bytes.readShort(raw, 4)
        egvStatusId = Int(raw[6])
        trendRate = Int(Int8(bitPattern: raw[7]))
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentEgvGuiDataV2Response(cargo: raw) }
}

/// Shared trend-arrow derivation for the V1/V2 EGV responses, which carry identical `trendRate`
/// semantics. Extracted so the two cannot drift — the bucket boundaries are a guess at Tandem's own,
/// and having one copy per response struct is exactly how the previously-fixed asymmetric-band defect
/// (see `EgvGuiData.trendArrow`) got introduced.
public enum EgvTrend {
    /// A trend arrow derived client-side from a known trend rate (0.1 mg/dL/min units, already
    /// validated), or `nil` when the rate is not known — never a fabricated direction.
    public static func arrow(forRate rate: Double?) -> String? {
        guard let r = rate else { return nil }
        // Symmetric bands, and no catch-all: a `default` here previously swallowed everything on the
        // rising side, so any unclassifiable value became a double-up.
        // |r| >= 3 is "rapid" in BOTH directions. It previously was not: -3.0 matched the single-arrow
        // band while +3.0 fell through to the catch-all double-up.
        switch r {
        case ...(-3): return "⇊"  // falling rapidly
        case (-3)..<(-2): return "↓"  // falling
        case (-2)..<(-1): return "↘"  // falling slightly
        case (-1)...1: return "→"  // steady
        case 1..<2: return "↗"  // rising slightly
        case 2..<3: return "↑"  // rising
        case 3...: return "⇈"  // rising rapidly
        default: return nil  // unreachable for a finite rate; never guess
        }
    }
}

/// Pump clock. `response/currentStatus/TimeSinceResetResponse` (opcode 55, 8 bytes).
/// `currentTime` is what the Android reference embeds into signed-message HMACs, so it's the
/// value to use as `pumpTimeSinceReset` when signing (verified against upstream TandemBluetoothHandler).
public struct TimeSinceResetResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 55, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var currentTime: UInt32 = 0
    public private(set) var pumpTimeSinceReset: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        currentTime = Bytes.readUint32(raw, 0)
        pumpTimeSinceReset = Bytes.readUint32(raw, 4)
    }
    public mutating func parse(_ raw: [UInt8]) { self = TimeSinceResetResponse(cargo: raw) }
    /// The timestamp to embed when signing (matches the Android app, which uses currentTime).
    public var signingTimestamp: UInt32 { currentTime }
}

/// Basal rate. `response/currentStatus/CurrentBasalStatusResponse` (opcode 41, 9 bytes).
/// Rates are in milliunits/hour.
public struct CurrentBasalStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 41, size: 9, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var profileBasalRate: UInt32 = 0
    public private(set) var currentBasalRate: UInt32 = 0
    public private(set) var basalModifiedBitmask: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        profileBasalRate = Bytes.readUint32(raw, 0)
        currentBasalRate = Bytes.readUint32(raw, 4)
        basalModifiedBitmask = Int(raw[8])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentBasalStatusResponse(cargo: raw) }
    public var currentBasalUnitsPerHour: Double { Double(currentBasalRate) / 1000.0 }
}

/// Last completed bolus. `response/currentStatus/LastBolusStatusV2Response` (opcode 165, 24 bytes).
public struct LastBolusStatusV2Response: ResponseMessage {
    public static let props = MessageProps(opCode: 165, size: 24, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    /// Byte 0: 1 when the reply describes a bolus, 0 when it is not valid.
    public private(set) var status: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var timestamp: UInt32 = 0
    public private(set) var deliveredVolume: UInt32 = 0  // milliunits
    /// Byte 13: why the bolus ended, `endReason` named. pumpX2 calls it `bolusStatusId`.
    public private(set) var endReasonId: Int = 0
    public private(set) var requestedVolume: UInt32 = 0  // milliunits
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        status = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        timestamp = Bytes.readUint32(raw, 5)
        deliveredVolume = Bytes.readUint32(raw, 9)
        endReasonId = Int(raw[13])
        requestedVolume = Bytes.readUint32(raw, 20)
    }
    public mutating func parse(_ raw: [UInt8]) { self = LastBolusStatusV2Response(cargo: raw) }
    public var deliveredUnits: Double { Double(deliveredVolume) / 1000.0 }
    /// The reply describes a bolus (byte 0 is 1). Any other value says nothing about what went in.
    public var isValid: Bool { status == 1 }
    /// Why the bolus ended, or `nil` for an id outside the known set.
    public var endReason: BolusEndReason? { BolusEndReason(rawValue: endReasonId) }
}

/// Why a bolus ended, as the last-bolus replies report it (LastBolusStatusV2 byte 13, LastBolusStatusV3
/// bytes 14 and 38). The values are the ones Tandem's apps name; which a t:slim sends when is unverified.
public enum BolusEndReason: Int, Sendable, CaseIterable {
    case userAbort = 0, alarm = 1, malfunction = 2, completed = 3, autoSuspend = 6, other = 255
}

/// Bolus-calculator snapshot — the therapy settings needed to turn carbs/BG into units, the
/// way controlX2 does. `response/currentStatus/BolusCalcDataSnapshotResponse` (opcode 115).
/// `carbRatio` (uint32) and `isf` (the correction factor, mg/dL per unit) + `targetBg` drive the
/// carb-entry bolus feature.
///
/// Bytes 1-2 are the pump's glucose reading for the calculator (`glucoseReading`, mg/dL). pumpX2 names
/// them `correctionFactor`, but the correction factor is `isf` at 11, and both recorded snapshots in
/// pumpX2's tests carry readings there (209 and 174) beside an `isf` of 30.
///
/// `maxBolusHourlyTotal`@20 / `maxBolusEventsExceeded`@24 / `maxIobEventsExceeded`@25 are
/// ADDITIVE (WIP-REGISTER.md Adoption Candidate #4, dose-path-adjacent, HIGH priority) — oracle
/// offsets confirmed against the vendored `vendor/pumpx2-oracle` Java source
/// (`BolusCalcDataSnapshotResponse.java:72-74`: `maxBolusHourlyTotal = Bytes.readUint32(raw, 20)`,
/// `maxBolusEventsExceeded = raw[24] != 0`, `maxIobEventsExceeded = raw[25] != 0`). Only the
/// LAYOUT and the KNOWN-FALSE case are oracle-backed here (`ResponseDirectTests`); the `true`
/// case for the two safety-relevant flags has never been observed in a first-party capture, so
/// it is NOT asserted anywhere and NOT marked verified — not a code gap. `isAck`@0 and
/// `isAutopopAllowed`@37 are decoded too; the full 46-byte `cargo` is retained regardless.
public struct BolusCalcDataSnapshotResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 115, size: 46, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    /// The pump acknowledged the request (byte 0 is 0). Any other snapshot is no reading.
    public private(set) var isAck = false
    /// The glucose the pump's calculator would fill in, mg/dL, or 0 for none. Bytes 1-2.
    public private(set) var glucoseReading: Int = 0
    @available(
        *, unavailable, renamed: "glucoseReading",
        message: "Bytes 1-2 are a glucose reading; the correction factor is isf."
    )
    public var correctionFactor: Int { glucoseReading }
    public private(set) var iob: UInt32 = 0
    public private(set) var cartridgeRemainingInsulin: Int = 0
    public private(set) var targetBg: Int = 0  // mg/dL
    public private(set) var isf: Int = 0  // correction factor, mg/dL per unit
    public private(set) var carbEntryEnabled: Bool = false
    public private(set) var carbRatio: UInt32 = 0  // see carbRatioGramsPerUnit
    public private(set) var maxBolusAmount: Int = 0  // milliunits
    /// The bolus insulin delivered in the last 60 minutes, milliunits. Oracle @20 (uint32). pumpX2 documents
    /// it as a configured hourly ceiling, which it is not: on a t:slim at API 4.0 it is the sum of what went in,
    /// partial and pump-screen boluses included, and a bolus drops out of it about an hour later (whether the
    /// hour runs from its start or its end isn't shown).
    public private(set) var maxBolusHourlyTotal: UInt32 = 0
    /// true if the maximum bolus has been exceeded for the interval. Oracle @24. LAYOUT +
    /// KNOWN-FALSE case oracle-backed only — the `true` case has never been observed in a
    /// first-party capture, so it stays NOT marked verified until one is captured on hardware.
    public private(set) var maxBolusEventsExceeded: Bool = false
    /// true if the maximum iob has been reached for the interval. Oracle @25. LAYOUT +
    /// KNOWN-FALSE case oracle-backed only — the `true` case has never been observed in a
    /// first-party capture, so it stays NOT marked verified until one is captured on hardware.
    public private(set) var maxIobEventsExceeded: Bool = false
    /// The pump allows its glucose reading to fill the calculator in automatically. Byte 37. Which pump
    /// states clear it is not known.
    public private(set) var isAutopopAllowed: Bool = false
    /// Byte 26: when the pump took `glucoseReading`, pump time (seconds since 2008-01-01). Byte 30: the same
    /// moment as seconds since the pump's reset. Byte 34: the reading's status, with
    /// `CurrentEGVGuiDataResponse`'s ids. pumpX2 leaves bytes 26 to 36 undecoded; these offsets are the ones
    /// Tandem's Mobi app reads, and are unverified on a t:slim.
    public private(set) var readingTimestamp: UInt32 = 0
    public private(set) var readingSecondsSincePumpReset: UInt32 = 0
    public private(set) var readingStatusId: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // Length-guard a fixed-size pure READ — zero-defaults are safe (no accept/grant field).
        // Defense-in-depth for a direct/refactor caller; unreachable via ResponseParser (it length-gates).
        guard raw.count >= Self.props.size else { return }
        isAck = raw[0] == 0
        glucoseReading = Bytes.readShort(raw, 1)
        iob = Bytes.readUint32(raw, 3)
        cartridgeRemainingInsulin = Bytes.readShort(raw, 7)
        targetBg = Bytes.readShort(raw, 9)
        isf = Bytes.readShort(raw, 11)
        carbEntryEnabled = raw[13] != 0
        carbRatio = Bytes.readUint32(raw, 14)
        maxBolusAmount = Bytes.readShort(raw, 18)
        maxBolusHourlyTotal = Bytes.readUint32(raw, 20)
        maxBolusEventsExceeded = raw[24] != 0
        maxIobEventsExceeded = raw[25] != 0
        readingTimestamp = Bytes.readUint32(raw, 26)
        readingSecondsSincePumpReset = Bytes.readUint32(raw, 30)
        readingStatusId = Int(raw[34])
        isAutopopAllowed = raw[37] != 0
    }
    public mutating func parse(_ raw: [UInt8]) { self = BolusCalcDataSnapshotResponse(cargo: raw) }
    /// Tandem stores carbRatio scaled ×1000 (e.g. 10 g/u → 10000). VERIFY against the pump
    /// screen before relying on it for dosing.
    public var carbRatioGramsPerUnit: Double { Double(carbRatio) / 1000.0 }
}

/// Bolus permission grant. `response/control/BolusPermissionResponse` (opcode 163, 6 bytes).
/// `status == 0` = granted; `bolusId` is used for InitiateBolus/Cancel.
public struct BolusPermissionResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 163, size: 6, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var nackReasonId: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never default to status 0 (== granted). Unreachable via
        // ResponseParser (length-guarded + HMAC-verified first), but a direct caller must neither
        // trap (precondition on raw[0]) nor decode a truncated frame as a GRANTED bolus permission.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        nackReasonId = Int(raw[5])
    }
    public mutating func parse(_ raw: [UInt8]) { self = BolusPermissionResponse(cargo: raw) }
    // status==0 alone is not sufficient — a nonzero nackReasonId is a denial the pump
    // is signaling via a secondary field. Gate on both so a status-0-but-denied response is not
    // mistaken for a grant.
    public var granted: Bool { status == 0 && nackReasonId == 0 }
}

/// Initiate-bolus ack. `response/control/InitiateBolusResponse` (opcode 159, 6 bytes).
public struct InitiateBolusResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 159, size: 6, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var statusTypeId: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never default to status 0 (== accepted). Unreachable via
        // ResponseParser (length-guarded + HMAC-verified first), but a direct caller must neither
        // trap (precondition on raw[0]) nor decode a truncated frame as an ACCEPTED bolus.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        statusTypeId = Int(raw[5])
    }
    public mutating func parse(_ raw: [UInt8]) { self = InitiateBolusResponse(cargo: raw) }
    // status==0 alone is not sufficient — a nonzero statusTypeId is a denial the pump
    // is signaling via a secondary field. Gate on both so a status-0-but-denied response is not
    // mistaken for an accept.
    public var accepted: Bool { status == 0 && statusTypeId == 0 }
}

// MARK: - A2 control-command acks (generated, oracle/direct-verified)

/// Control response. Ported from ActivateShelfModeResponse.java (opcode raw -69).
public struct ActivateShelfModeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 187, size: 0, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
    }
    public mutating func parse(_ raw: [UInt8]) { self = ActivateShelfModeResponse(cargo: raw) }
}

/// Control response. Ported from AdditionalBolusResponse.java (opcode raw -5).
public struct AdditionalBolusResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 251, size: 5, signed: true, type: .response, characteristic: .control, modifiesInsulinDelivery: true)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var reserve: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer — never default to status 0 (== accepted) for a
        // delivery-affecting bolus ack. Unreachable via ResponseParser (length-guarded + HMAC-verified
        // first), but a direct caller must not decode an empty/truncated frame as accepted.
        guard raw.count >= Self.props.size else {
            status = 1
            return
        }
        status = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        reserve = Bytes.readShort(raw, 3)
    }
    public mutating func parse(_ raw: [UInt8]) { self = AdditionalBolusResponse(cargo: raw) }
}

/// Control response. Ported from CgmHighLowAlertResponse.java (opcode raw -61).
public struct CgmHighLowAlertResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 195, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CgmHighLowAlertResponse(cargo: raw) }
}

/// Control response. Ported from CgmOutOfRangeAlertResponse.java (opcode raw -57).
public struct CgmOutOfRangeAlertResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 199, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CgmOutOfRangeAlertResponse(cargo: raw) }
}

/// Control response. Ported from CgmRiseFallAlertResponse.java (opcode raw -59).
public struct CgmRiseFallAlertResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 197, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CgmRiseFallAlertResponse(cargo: raw) }
}

/// Control response. Ported from ChangeControlIQSettingsResponse.java. Byte 0 is the ACK; bytes 1-2 a u16 mask
/// of why Control-IQ can't be enabled, as Tandem's Mobi app reads it (`ControlIqEnableBitmask`, readable Java).
/// pumpX2 decodes only the status.
public struct ChangeControlIQSettingsResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 203, size: 3, signed: true, type: .response, characteristic: .control)

    /// What the pump says is missing or in the way.
    public struct EnableRefusal: OptionSet, Sendable, Hashable {
        public let rawValue: UInt16
        public init(rawValue: UInt16) { self.rawValue = rawValue }
        public static let basalRateMissing = EnableRefusal(rawValue: 1 << 0)
        public static let carbRatioMissing = EnableRefusal(rawValue: 1 << 1)
        public static let targetBloodGlucoseMissing = EnableRefusal(rawValue: 1 << 2)
        public static let isfMissing = EnableRefusal(rawValue: 1 << 3)
        public static let invalidBolusEntryType = EnableRefusal(rawValue: 1 << 4)
        public static let bodyWeightMissing = EnableRefusal(rawValue: 1 << 5)
        public static let totalDailyInsulinMissing = EnableRefusal(rawValue: 1 << 6)
        public static let tempRateActive = EnableRefusal(rawValue: 1 << 7)
        public static let extendedBolusActive = EnableRefusal(rawValue: 1 << 8)
    }

    public var cargo: [UInt8]
    public private(set) var status: Int = 1
    public private(set) var refusal: EnableRefusal = []
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer: status stays non-zero.
        guard raw.count >= 3 else { return }
        status = Int(raw[0])
        refusal = EnableRefusal(rawValue: UInt16(Bytes.readShort(raw, 1)))
    }
    public mutating func parse(_ raw: [UInt8]) { self = ChangeControlIQSettingsResponse(cargo: raw) }
    /// Status 0 and no refusal bit: a status-0 reply that names why Control-IQ can't be enabled isn't a success.
    public var accepted: Bool { status == 0 && refusal.isEmpty }
}

/// The IDP write replies' byte 1 (Tandem's `SetIDPGenericStatusType`).
public enum IDPStatusType {
    public static let invalidOperation = 0
    public static let dataNotInRange = 1
    public static let success = 2
}

/// Control response. Ported from CreateIDPResponse.java.
/// Byte 0 is the ACK (0) or NACK, byte 1 a status type as Tandem's Mobi app reads it
/// (`SetIDPGenericStatusType`: 0 invalid operation, 1 data not in range, 2 command successful). The app counts
/// the write done only when byte 0 is ACK and byte 1 is 2 (`AddNewIDPCargo.isSuccessful`, readable Java; the
/// other IDP replies go through the same status/type pair). pumpX2's captured replies all read `00 02`. A
/// caller checks `accepted`, not `status` alone.
public struct CreateIDPResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 231, size: 2, signed: true, type: .response, characteristic: .control, modifiesInsulinDelivery: true)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1
    /// Byte 1, the status type (2 is success).
    public private(set) var statusType: Int = -1
    /// pumpX2 calls byte 1 the new id, but it is the status type; the reply carries no id (Tandem's app finds the new profile by reading the list).
    @available(*, deprecated, message: "byte 1 is the status type, not an id or a count; use statusType or accepted")
    public var newIdpId: Int { statusType }
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer: neither field reads as success.
        guard raw.count >= Self.props.size else { return }
        status = Int(raw[0])
        statusType = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CreateIDPResponse(cargo: raw) }
    /// ACK with status type 2, as Tandem's Mobi app counts success.
    public var accepted: Bool { status == 0 && statusType == IDPStatusType.success }
}

/// Control response. Ported from DeleteIDPResponse.java.
/// Byte 0 is the ACK (0) or NACK, byte 1 a status type as Tandem's Mobi app reads it
/// (`SetIDPGenericStatusType`: 0 invalid operation, 1 data not in range, 2 command successful). The app counts
/// the write done only when byte 0 is ACK and byte 1 is 2 (`AddNewIDPCargo.isSuccessful`, readable Java; the
/// other IDP replies go through the same status/type pair). pumpX2's captured replies all read `00 02`. A
/// caller checks `accepted`, not `status` alone.
public struct DeleteIDPResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 175, size: 2, signed: true, type: .response, characteristic: .control, modifiesInsulinDelivery: true)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1
    /// Byte 1, the status type (2 is success).
    public private(set) var statusType: Int = -1
    /// pumpX2 calls byte 1 the deleted id; it is the status type.
    @available(*, deprecated, message: "byte 1 is the status type, not an id or a count; use statusType or accepted")
    public var deletedIdpId: Int { statusType }
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer: neither field reads as success.
        guard raw.count >= Self.props.size else { return }
        status = Int(raw[0])
        statusType = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = DeleteIDPResponse(cargo: raw) }
    /// ACK with status type 2, as Tandem's Mobi app counts success.
    public var accepted: Bool { status == 0 && statusType == IDPStatusType.success }
}

/// Control response. Ported from DisconnectPumpResponse.java (opcode raw -65).
public struct DisconnectPumpResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 191, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = DisconnectPumpResponse(cargo: raw) }
}

/// Control response. Ported from FactoryResetBResponse.java.
public struct FactoryResetBResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 125, size: 0, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
    }
    public mutating func parse(_ raw: [UInt8]) { self = FactoryResetBResponse(cargo: raw) }
}

/// Control response. Ported from FactoryResetResponse.java (opcode raw -23).
public struct FactoryResetResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 233, size: 0, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
    }
    public mutating func parse(_ raw: [UInt8]) { self = FactoryResetResponse(cargo: raw) }
}

/// Control response. Ported from RenameIDPResponse.java.
/// Byte 0 is the ACK (0) or NACK, byte 1 a status type as Tandem's Mobi app reads it
/// (`SetIDPGenericStatusType`: 0 invalid operation, 1 data not in range, 2 command successful). The app counts
/// the write done only when byte 0 is ACK and byte 1 is 2 (`AddNewIDPCargo.isSuccessful`, readable Java; the
/// other IDP replies go through the same status/type pair). pumpX2's captured replies all read `00 02`. A
/// caller checks `accepted`, not `status` alone.
public struct RenameIDPResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 169, size: 2, signed: true, type: .response, characteristic: .control, modifiesInsulinDelivery: true)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1
    /// Byte 1, the status type (2 is success).
    public private(set) var statusType: Int = -1
    /// pumpX2 calls byte 1 the number of profiles; it is the status type.
    @available(*, deprecated, message: "byte 1 is the status type, not an id or a count; use statusType or accepted")
    public var numberOfProfiles: Int { statusType }
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer: neither field reads as success.
        guard raw.count >= Self.props.size else { return }
        status = Int(raw[0])
        statusType = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = RenameIDPResponse(cargo: raw) }
    /// ACK with status type 2, as Tandem's Mobi app counts success.
    public var accepted: Bool { status == 0 && statusType == IDPStatusType.success }
}

/// Control response. Ported from SendTipsControlGenericTestResponse.java.
public struct SendTipsControlGenericTestResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 119, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SendTipsControlGenericTestResponse(cargo: raw) }
}

/// Control response. Ported from SetBgReminderResponse.java (opcode raw -39).
public struct SetBgReminderResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 217, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetBgReminderResponse(cargo: raw) }
}

/// Control response. Ported from SetG6TransmitterIdResponse.java (opcode raw -79).
public struct SetG6TransmitterIdResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 177, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetG6TransmitterIdResponse(cargo: raw) }
}

/// Control response. Ported from SetIDPSegmentResponse.java.
/// Byte 0 is the ACK (0) or NACK, byte 1 a status type as Tandem's Mobi app reads it
/// (`SetIDPGenericStatusType`: 0 invalid operation, 1 data not in range, 2 command successful). The app counts
/// the write done only when byte 0 is ACK and byte 1 is 2 (`AddNewIDPCargo.isSuccessful`, readable Java; the
/// other IDP replies go through the same status/type pair). pumpX2's captured replies all read `00 02`. A
/// caller checks `accepted`, not `status` alone.
public struct SetIDPSegmentResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 171, size: 2, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1
    /// Byte 1, the status type (2 is success).
    public private(set) var statusType: Int = -1
    /// pumpX2 leaves byte 1 unnamed; it is the status type.
    @available(*, deprecated, message: "byte 1 is the status type, not an id or a count; use statusType or accepted")
    public var unknown: Int { statusType }
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer: neither field reads as success.
        guard raw.count >= Self.props.size else { return }
        status = Int(raw[0])
        statusType = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetIDPSegmentResponse(cargo: raw) }
    /// ACK with status type 2, as Tandem's Mobi app counts success.
    public var accepted: Bool { status == 0 && statusType == IDPStatusType.success }
}

/// Control response. Ported from SetIDPSettingsResponse.java.
/// Byte 0 is the ACK (0) or NACK, byte 1 a status type as Tandem's Mobi app reads it
/// (`SetIDPGenericStatusType`: 0 invalid operation, 1 data not in range, 2 command successful). The app counts
/// the write done only when byte 0 is ACK and byte 1 is 2 (`AddNewIDPCargo.isSuccessful`, readable Java; the
/// other IDP replies go through the same status/type pair). pumpX2's captured replies all read `00 02`. A
/// caller checks `accepted`, not `status` alone.
public struct SetIDPSettingsResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 173, size: 2, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1
    /// Byte 1, the status type (2 is success).
    public private(set) var statusType: Int = -1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        // fail CLOSED on a short buffer: neither field reads as success.
        guard raw.count >= Self.props.size else { return }
        status = Int(raw[0])
        statusType = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetIDPSettingsResponse(cargo: raw) }
    /// ACK with status type 2, as Tandem's Mobi app counts success.
    public var accepted: Bool { status == 0 && statusType == IDPStatusType.success }
}

/// Control response. Ported from SetMissedMealBolusReminderResponse.java (opcode raw -37).
public struct SetMissedMealBolusReminderResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 219, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetMissedMealBolusReminderResponse(cargo: raw) }
}

/// Control response. Ported from SetPumpAlertSnoozeResponse.java (opcode raw -43).
public struct SetPumpAlertSnoozeResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 213, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetPumpAlertSnoozeResponse(cargo: raw) }
}

/// Control response. Ported from SetQuickBolusSettingsResponse.java (opcode raw -45).
public struct SetQuickBolusSettingsResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 211, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1  // fail closed: an empty reply never reads as accepted
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetQuickBolusSettingsResponse(cargo: raw) }
}

/// Control response. Ported from SetSiteChangeReminderResponse.java (opcode raw -35).
public struct SetSiteChangeReminderResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 221, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    /// 1 (refused) until a reply says otherwise: an empty or short reply never reads as accepted.
    public private(set) var status: Int = 1
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetSiteChangeReminderResponse(cargo: raw) }
}

/// Control response. Ported from SetSleepScheduleResponse.java (opcode raw -49).
public struct SetSleepScheduleResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 207, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 1  // fail closed: an empty reply never reads as accepted
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SetSleepScheduleResponse(cargo: raw) }
}

/// Control response. Ported from StreamDataPreflightResponse.java (opcode raw -125).
public struct StreamDataPreflightResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 131, size: 3, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var statusTypeId: Int = 0
    public private(set) var streamTypeId: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 3 else { return }
        status = Int(raw[0])
        statusTypeId = Int(raw[1])
        streamTypeId = Int(raw[2])
    }
    public mutating func parse(_ raw: [UInt8]) { self = StreamDataPreflightResponse(cargo: raw) }
}

/// Control response. Ported from UserInteractionResponse.java (opcode raw -123).
public struct UserInteractionResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 133, size: 1, signed: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = UserInteractionResponse(cargo: raw) }
}

/// Generic pump error reply (op 77). Sent when a request fails: `requestCodeId` = the failing
/// request's opcode, `errorCodeId` = why. Cargo is 2 bytes (currentStatus) or 26 (control/signed).
/// `response/ErrorResponse`.
public struct ErrorResponse: ResponseMessage, Equatable {
    public static let props = MessageProps(opCode: 77, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var requestCodeId = 0
    public private(set) var errorCodeId = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        if raw.count >= 2 {
            requestCodeId = Int(raw[0])
            errorCodeId = Int(raw[1])
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = ErrorResponse(cargo: raw) }
    /// errorCodeId 3 = INVALID_PARAMETER (then requestCodeId is the opcode that failed).
    public var isInvalidParameter: Bool { errorCodeId == 3 }
    /// errorCodeId 6 = BAD_OPCODE (reference `ErrorResponse.java`'s `ErrorCode` enum,
    /// `BAD_OPCODE(6)`) — the pump doesn't recognize/support `requestCodeId`. An older t:slim X2
    /// (API 2.5) replies with it to the V2 EGV GUI-data request (op 192) and then drops the link.
    public var isBadOpcode: Bool { errorCodeId == 6 }
}

/// An op-77 error on CONTROL whose HMAC trailer is absent, couldn't be checked, or doesn't verify.
/// Anyone on the link can write a CRC-valid frame, so this is not evidence the pump refused the
/// write: a signed write answered only by this has an unknown outcome. It is a separate
/// type so code that matches `ErrorResponse` can't treat it as a refusal by accident.
public struct UnverifiedErrorResponse: ResponseMessage {
    public enum Reason: Sendable, Equatable {
        /// The cargo is too short to hold the 24-byte trailer.
        case trailerMissing
        /// No session key was supplied to check it against.
        case keyUnavailable
        /// The trailer's HMAC doesn't match.
        case hmacMismatch
    }

    public static let props = MessageProps(
        opCode: 77, size: 2, variableSize: true, type: .response, characteristic: .control)
    public var cargo: [UInt8]
    public private(set) var reason: Reason = .trailerMissing
    /// What the frame claims, unauthenticated.
    public private(set) var claimedRequestCodeId = 0
    public private(set) var claimedErrorCodeId = 0
    public init() { cargo = [] }
    /// `ResponseParser` always passes the reason; without one, assume the trailer didn't verify.
    public init(cargo raw: [UInt8]) { self.init(cargo: raw, reason: .hmacMismatch) }
    public init(cargo raw: [UInt8], reason: Reason) {
        cargo = raw
        self.reason = reason
        if raw.count >= 2 {
            claimedRequestCodeId = Int(raw[0])
            claimedErrorCodeId = Int(raw[1])
        }
    }
    public mutating func parse(_ raw: [UInt8]) { self = UnverifiedErrorResponse(cargo: raw, reason: reason) }
}

// MARK: - Remaining A1 read responses (generated)

/// Read response. Ported from ActiveAamBitsResponse.java (opcode raw -109).
public struct ActiveAamBitsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 147, size: 17, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var unacknowledgedBitmask: UInt64 = 0
    public private(set) var activeBitmask: UInt64 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 17 else { return }
        unacknowledgedBitmask = Bytes.readUint64(raw, 0)
        activeBitmask = Bytes.readUint64(raw, 8)
    }
    public mutating func parse(_ raw: [UInt8]) { self = ActiveAamBitsResponse(cargo: raw) }
}

/// Read response. Ported from BasalIQAlertInfoResponse.java.
public struct BasalIQAlertInfoResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 103, size: 4, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var alertId: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 4 else { return }
        alertId = Int(Bytes.readUint32(raw, 0))
    }
    public mutating func parse(_ raw: [UInt8]) { self = BasalIQAlertInfoResponse(cargo: raw) }
}

/// Read response. Ported from BasalIQSettingsResponse.java.
public struct BasalIQSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 99, size: 3, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var hypoMinimization: Int = 0
    public private(set) var suspendAlert: Int = 0
    public private(set) var resumeAlert: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 3 else { return }
        hypoMinimization = Int(raw[0])
        suspendAlert = Int(raw[1])
        resumeAlert = Int(raw[2])
    }
    public mutating func parse(_ raw: [UInt8]) { self = BasalIQSettingsResponse(cargo: raw) }
}

/// Read response. Ported from BasalIQStatusResponse.java.
public struct BasalIQStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 113, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var basalIQStatusState: Int = 0
    public private(set) var deliveringTherapy: Bool = false
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 2 else { return }
        basalIQStatusState = Int(raw[0])
        deliveringTherapy = raw[1] != 0
    }
    public mutating func parse(_ raw: [UInt8]) { self = BasalIQStatusResponse(cargo: raw) }
}

/// Read response. Ported from BleSoftwareInfoResponse.java (opcode raw -119).
public struct BleSoftwareInfoResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 137, size: 14, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var softDeviceId: Int = 0
    public private(set) var softDeviceMajorVersion: Int = 0
    public private(set) var softDeviceMinorVersion: Int = 0
    public private(set) var softDeviceBugfixVersion: Int = 0
    public private(set) var softDeviceVersion: Int = 0
    public private(set) var softDeviceSubVersion: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 14 else { return }
        softDeviceId = Bytes.readShort(raw, 0)
        softDeviceMajorVersion = Bytes.readShort(raw, 2)
        softDeviceMinorVersion = Bytes.readShort(raw, 4)
        softDeviceBugfixVersion = Bytes.readShort(raw, 6)
        softDeviceVersion = Int(Bytes.readUint32(raw, 8))
        softDeviceSubVersion = Bytes.readShort(raw, 12)
    }
    public mutating func parse(_ raw: [UInt8]) { self = BleSoftwareInfoResponse(cargo: raw) }
}

/// Read response. Ported from BolusPermissionChangeReasonResponse.java (opcode raw -87).
public struct BolusPermissionChangeReasonResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 169, size: 5, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var bolusId: Int = 0
    public private(set) var isAcked: Bool = false
    public private(set) var lastChangeReasonId: Int = 0
    public private(set) var currentPermissionHolder: Bool = false
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 5 else { return }
        bolusId = Bytes.readShort(raw, 0)
        isAcked = raw[2] != 0
        lastChangeReasonId = Int(raw[3])
        currentPermissionHolder = raw[4] != 0
    }
    public mutating func parse(_ raw: [UInt8]) { self = BolusPermissionChangeReasonResponse(cargo: raw) }
}

/// Read response. Ported from CGMGlucoseAlertSettingsResponse.java.
public struct CGMGlucoseAlertSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 91, size: 12, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var highGlucoseAlertThreshold: Int = 0
    public private(set) var highGlucoseAlertEnabled: Int = 0
    public private(set) var highGlucoseRepeatDuration: Int = 0
    public private(set) var highGlucoseAlertDefaultBitmask: Int = 0
    public private(set) var lowGlucoseAlertThreshold: Int = 0
    public private(set) var lowGlucoseAlertEnabled: Int = 0
    public private(set) var lowGlucoseRepeatDuration: Int = 0
    public private(set) var lowGlucoseAlertDefaultBitmask: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 12 else { return }
        highGlucoseAlertThreshold = Bytes.readShort(raw, 0)
        highGlucoseAlertEnabled = Int(raw[2])
        highGlucoseRepeatDuration = Bytes.readShort(raw, 3)
        highGlucoseAlertDefaultBitmask = Int(raw[5])
        lowGlucoseAlertThreshold = Bytes.readShort(raw, 6)
        lowGlucoseAlertEnabled = Int(raw[8])
        lowGlucoseRepeatDuration = Bytes.readShort(raw, 9)
        lowGlucoseAlertDefaultBitmask = Int(raw[11])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CGMGlucoseAlertSettingsResponse(cargo: raw) }
}

/// Read response. Ported from CGMOORAlertSettingsResponse.java.
public struct CGMOORAlertSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 95, size: 3, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var sensorTimeoutAlertThreshold: Int = 0
    public private(set) var sensorTimeoutAlertEnabled: Int = 0
    public private(set) var sensorTimeoutDefaultBitmask: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 3 else { return }
        sensorTimeoutAlertThreshold = Int(raw[0])
        sensorTimeoutAlertEnabled = Int(raw[1])
        sensorTimeoutDefaultBitmask = Int(raw[2])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CGMOORAlertSettingsResponse(cargo: raw) }
}

/// Read response. Ported from CGMRateAlertSettingsResponse.java.
public struct CGMRateAlertSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 93, size: 6, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var riseRateThreshold: Int = 0
    public private(set) var riseRateEnabled: Int = 0
    public private(set) var riseRateDefaultBitmask: Int = 0
    public private(set) var fallRateThreshold: Int = 0
    public private(set) var fallRateEnabled: Int = 0
    public private(set) var fallRateDefaultBitmask: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 6 else { return }
        riseRateThreshold = Int(raw[0])
        riseRateEnabled = Int(raw[1])
        riseRateDefaultBitmask = Int(raw[2])
        fallRateThreshold = Int(raw[3])
        fallRateEnabled = Int(raw[4])
        fallRateDefaultBitmask = Int(raw[5])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CGMRateAlertSettingsResponse(cargo: raw) }
}

/// Read response. Ported from CgmSupportPackageStatusResponse.java (opcode raw -55).
public struct CgmSupportPackageStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 201, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var validity: Bool = false
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 2 else { return }
        status = Int(raw[0])
        validity = raw[1] != 0
    }
    public mutating func parse(_ raw: [UInt8]) { self = CgmSupportPackageStatusResponse(cargo: raw) }
}

/// Software info for one MCU, as a t:slim X2 sends it (op 143). Ported from CommonSoftwareInfoResponse.java's
/// t:slim layout: the app version (bytes 0-17), its part, dash and revision numbers (uint32 at 18, 22, 26),
/// then the bootloader version (30-46) and its part, dash and revision numbers (47, 51, 55). t:connect reads
/// through byte 58, and pumpX2 builds 59 bytes, so 59 is enough; no t:slim reply is captured. A Mobi answers
/// the same opcode with another layout (`PumpSoftwareInfoResponse`): decode by model with `SoftwareInfoReply`.
public struct CommonSoftwareInfoResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 143, size: 60, variableSize: true, type: .response, characteristic: .currentStatus)
    /// The bytes t:connect reads.
    public static let tslimSize = 59
    public var cargo: [UInt8]
    public private(set) var appSoftwareVersion: String = ""
    public private(set) var appSoftwarePartNumber: Int = 0
    public private(set) var appSoftwarePartDashNumber: Int = 0
    public private(set) var appSoftwarePartRevisionNumber: Int = 0
    public private(set) var bootloaderVersion: String = ""
    public private(set) var bootloaderPartNumber: Int = 0
    public private(set) var bootloaderPartDashNumber: Int = 0
    public private(set) var bootloaderPartRevisionNumber: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.tslimSize else { return }
        appSoftwareVersion = Bytes.readString(raw, 0, 18)
        appSoftwarePartNumber = Int(Bytes.readUint32(raw, 18))
        appSoftwarePartDashNumber = Int(Bytes.readUint32(raw, 22))
        appSoftwarePartRevisionNumber = Int(Bytes.readUint32(raw, 26))
        bootloaderVersion = Bytes.readString(raw, 30, 17)
        bootloaderPartNumber = Int(Bytes.readUint32(raw, 47))
        bootloaderPartDashNumber = Int(Bytes.readUint32(raw, 51))
        bootloaderPartRevisionNumber = Int(Bytes.readUint32(raw, 55))
    }
    public mutating func parse(_ raw: [UInt8]) { self = CommonSoftwareInfoResponse(cargo: raw) }
}

/// Software info for one MCU, as a Mobi sends it on op 143, the opcode a t:slim uses for
/// `CommonSoftwareInfoResponse`. 51 bytes, the layout Tandem's Mobi app reads and pumpX2 decodes from 50
/// captured Mobi replies (firmware 7.6 to 7.9): the MCU type the request named (byte 0), the app version
/// (bytes 1-17), its part and revision numbers (uint32 at 18 and 22), then the bootloader version (26-42)
/// and its part and revision numbers (43 and 47). No dash numbers.
public struct PumpSoftwareInfoResponse: Sendable, Equatable {
    public static let size = 51
    public let cargo: [UInt8]
    public private(set) var mcuType: Int = 0
    public private(set) var appSoftwareVersion: String = ""
    public private(set) var appSoftwarePartNumber: Int = 0
    public private(set) var appSoftwarePartRevisionNumber: Int = 0
    public private(set) var bootloaderVersion: String = ""
    public private(set) var bootloaderPartNumber: Int = 0
    public private(set) var bootloaderPartRevisionNumber: Int = 0

    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= Self.size else { return }
        mcuType = Int(raw[0])
        appSoftwareVersion = Bytes.readString(raw, 1, 17)
        appSoftwarePartNumber = Int(Bytes.readUint32(raw, 18))
        appSoftwarePartRevisionNumber = Int(Bytes.readUint32(raw, 22))
        bootloaderVersion = Bytes.readString(raw, 26, 17)
        bootloaderPartNumber = Int(Bytes.readUint32(raw, 43))
        bootloaderPartRevisionNumber = Int(Bytes.readUint32(raw, 47))
    }
}

/// An op-143 reply decoded by the pump's model, since the two models answer the same opcode with different
/// layouts. pumpX2 tells them apart by length alone; the model is known by the time a read is sent, so a
/// reply that is too short for its model's layout decodes to nil rather than to the other model's.
public enum SoftwareInfoReply: Sendable {
    case tslim(CommonSoftwareInfoResponse)
    case mobi(PumpSoftwareInfoResponse)

    public init?(_ response: CommonSoftwareInfoResponse, model: PumpModel) {
        switch model {
        case .tslim:
            guard response.cargo.count >= CommonSoftwareInfoResponse.tslimSize else { return nil }
            self = .tslim(response)
        case .mobi:
            guard response.cargo.count >= PumpSoftwareInfoResponse.size else { return nil }
            self = .mobi(PumpSoftwareInfoResponse(cargo: response.cargo))
        }
    }

    /// The app version string, in either layout.
    public var appSoftwareVersion: String {
        switch self {
        case .tslim(let r): r.appSoftwareVersion
        case .mobi(let r): r.appSoftwareVersion
        }
    }
}

/// Read response. Ported from ControlIQSleepScheduleResponse.java.
/// One Control-IQ sleep-schedule slot (6 bytes). enabled@i, activeDays@i+1 (day bitmask),
/// startTime short@i+2, endTime short@i+4 (minutes-of-day). Mirrors upstream `SleepSchedule`.
public struct SleepSchedule: Sendable, Equatable {
    public let enabled: Bool
    public let activeDays: Int
    public let startTime: Int
    public let endTime: Int
    public init(_ raw: [UInt8], _ i: Int) {
        enabled = raw.count > i && raw[i] != 0
        activeDays = raw.count > i + 1 ? Int(raw[i + 1]) : 0
        startTime = raw.count >= i + 4 ? Bytes.readShort(raw, i + 2) : 0
        endTime = raw.count >= i + 6 ? Bytes.readShort(raw, i + 4) : 0
    }
}

public struct ControlIQSleepScheduleResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 107, size: 24, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var schedules: [SleepSchedule] = []
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 24 else { return }
        schedules = [0, 6, 12, 18].map { SleepSchedule(raw, $0) }  // 4 slots × 6 bytes
    }
    public mutating func parse(_ raw: [UInt8]) { self = ControlIQSleepScheduleResponse(cargo: raw) }
}

/// Read response. Ported from CreateHistoryLogResponse.java.
public struct CreateHistoryLogResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 127, size: 1, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 1 else { return }
        status = Int(raw[0])
    }
    public mutating func parse(_ raw: [UInt8]) { self = CreateHistoryLogResponse(cargo: raw) }
}

/// Read response. Ported from CurrentEGVGuiDataResponse.java.
///
/// The V1 twin of `CurrentEgvGuiDataV2Response` (op 193) — identical 8-byte cargo layout and identical
/// field semantics, and the ONLY EGV read that older t:slim X2 firmware supports. Older pumps reply to
/// the V2 request (op 192) with `ErrorResponse`/BAD_OPCODE and then tear the BLE link down (seen on a
/// phone with P1), so those pumps are read with this one. The parity helpers below mirror the V2
/// struct's exactly so both responses can feed one shared consumer path.
public struct CurrentEGVGuiDataResponse: ResponseMessage, EgvGuiData {
    public static let props = MessageProps(opCode: 35, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var bgReadingTimestampSeconds: Int = 0
    public private(set) var cgmReading: Int = 0
    public private(set) var egvStatusId: Int = 0
    public private(set) var trendRate: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 8 else { return }
        bgReadingTimestampSeconds = Int(Bytes.readUint32(raw, 0))
        cgmReading = Bytes.readShort(raw, 4)
        egvStatusId = Int(raw[6])
        // SIGNED, matching both the reference (`CurrentEGVGuiDataResponse.java`: `this.trendRate =
        // raw[7];` — Java's `byte` sign-extends into the int field) and the V2 twin. This was
        // previously `Int(raw[7])`, an unsigned read: a falling rate of -0.1 mg/dL/min (0xFF) decoded
        // as +25.5, i.e. every FALLING trend rendered as RAPIDLY RISING. That is the same defect class
        // `EgvGuiData.trendRateIsUnavailable`'s doc comment describes ("app shows double-up when the
        // pump shows no arrow"), and it was latent only because nothing consumed this response yet.
        trendRate = Int(Int8(bitPattern: raw[7]))
    }
    public mutating func parse(_ raw: [UInt8]) { self = CurrentEGVGuiDataResponse(cargo: raw) }
    // The five computed properties (trendRateMgDlPerMin, trendRateIsUnavailable, trendRateIfKnown,
    // trendArrow, hasValidReading) come from `EgvGuiData` — identical semantics to the V2 twin,
    // now a single shared implementation instead of two copies that could drift.
}

/// Read response. Ported from ExtendedBolusStatusResponse.java.
public struct ExtendedBolusStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 47, size: 18, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var bolusStatus: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var timestamp: Int = 0
    public private(set) var requestedVolume: Int = 0
    public private(set) var duration: Int = 0
    public private(set) var bolusSource: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 18 else { return }
        bolusStatus = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        timestamp = Int(Bytes.readUint32(raw, 5))
        requestedVolume = Int(Bytes.readUint32(raw, 9))
        duration = Int(Bytes.readUint32(raw, 13))
        bolusSource = Int(raw[17])
    }
    public mutating func parse(_ raw: [UInt8]) { self = ExtendedBolusStatusResponse(cargo: raw) }
}

/// Read response. Ported from GetG6TransmitterHardwareInfoResponse.java (opcode raw -59).
public struct GetG6TransmitterHardwareInfoResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 197, size: 96, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var transmitterFirmwareVersion: String = ""
    public private(set) var transmitterHardwareRevision: String = ""
    public private(set) var transmitterBleHardwareId: String = ""
    public private(set) var transmitterSoftwareNumber: String = ""
    public private(set) var transmitterPairingCode: String = ""
    public private(set) var transmitterSerialNumber: String = ""
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 96 else { return }
        transmitterFirmwareVersion = Bytes.readString(raw, 0, 16)
        transmitterHardwareRevision = Bytes.readString(raw, 16, 16)
        transmitterBleHardwareId = Bytes.readString(raw, 32, 16)
        transmitterSoftwareNumber = Bytes.readString(raw, 48, 16)
        transmitterPairingCode = Bytes.readString(raw, 64, 16)
        transmitterSerialNumber = Bytes.readString(raw, 80, 16)
    }
    public mutating func parse(_ raw: [UInt8]) { self = GetG6TransmitterHardwareInfoResponse(cargo: raw) }
}

/// Read response. Ported from GetSavedG7PairingCodeResponse.java: a u16 G7 pairing code. Tandem's Mobi app has
/// op 116/117 as its snooze-settings read (byte 0 enabled, byte 1 minutes) instead, and pumpX2's one vector
/// (`01 1e`) reads either way (code 7681, or enabled for 30 minutes); `GetSavedG7PairingCodeRequest` isn't
/// sent to a Mobi until a bench settles which.
public struct GetSavedG7PairingCodeResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 117, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var pairingCode: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 2 else { return }
        pairingCode = Bytes.readShort(raw, 0)
    }
    public mutating func parse(_ raw: [UInt8]) { self = GetSavedG7PairingCodeResponse(cargo: raw) }
}

/// Read response. Ported from HighestAamResponse.java.
public struct HighestAamResponse: ResponseMessage {
    public static let props = MessageProps(
        opCode: 121, size: 11, variableSize: true, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var aamId: Int = 0
    public private(set) var faultId: Int = 0
    /// Byte 8, the AAMType (Tandem's Mobi app: 0 reminder, 1 alert, 2 alarm, 3 CGM alert, 4 malfunction).
    public private(set) var aamTypeRaw: Int?
    /// Byte 9 and byte 10, when the reply carries them.
    public private(set) var priority: Int?
    public private(set) var ranking: Int?
    public init() { cargo = [] }
    /// pumpX2 takes 10 or 11 bytes; anything shorter decodes nothing, so `malfunctionToAcknowledge` is nil.
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 10 else { return }
        aamId = Int(Bytes.readUint32(raw, 0))
        faultId = Int(Bytes.readUint32(raw, 4))
        aamTypeRaw = Int(raw[8])
        priority = Int(raw[9])
        ranking = raw.count >= 11 ? Int(raw[10]) : nil
    }
    public mutating func parse(_ raw: [UInt8]) { self = HighestAamResponse(cargo: raw) }

    /// The malfunction to acknowledge: `aamId`, the malfunction's bit, when byte 8 says the highest is a
    /// malfunction and the id is one Tandem's Mobi app acknowledges (0 to 25). Tandem's app doesn't check byte
    /// 8; checking it is a deliberate fail-closed choice, so an alarm's id is never sent as a malfunction's.
    public var malfunctionToAcknowledge: Int? {
        guard aamTypeRaw == NotificationKind.malfunction.rawValue,
            DismissNotificationRequest.malfunctionIds.contains(aamId)
        else { return nil }
        return aamId
    }
}

/// Read response. Ported from LastBolusStatusResponse.java.
public struct LastBolusStatusResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 49, size: 20, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var bolusId: Int = 0
    public private(set) var timestamp: Int = 0
    public private(set) var deliveredVolume: Int = 0
    public private(set) var bolusStatusId: Int = 0
    public private(set) var bolusSourceId: Int = 0
    public private(set) var bolusTypeBitmask: Int = 0
    public private(set) var extendedBolusDuration: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 20 else { return }
        status = Int(raw[0])
        bolusId = Bytes.readShort(raw, 1)
        timestamp = Int(Bytes.readUint32(raw, 5))
        deliveredVolume = Int(Bytes.readUint32(raw, 9))
        bolusStatusId = Int(raw[13])
        bolusSourceId = Int(raw[14])
        bolusTypeBitmask = Int(raw[15])
        extendedBolusDuration = Int(Bytes.readUint32(raw, 16))
    }
    public mutating func parse(_ raw: [UInt8]) { self = LastBolusStatusResponse(cargo: raw) }
}

/// Read response. Ported from LastBolusStatusV3Response.java (opcode raw -69). On a t:slim at API 4.0 a bolus
/// cancelled before delivery starts (the ~15 s it is pending) isn't written here: the record keeps naming the
/// bolus before, and only the history's BolusCompleted record settles it.
public struct LastBolusStatusV3Response: ResponseMessage {
    public static let props = MessageProps(opCode: 187, size: 53, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var lastBolusTypeBitmask: Int = 0
    public private(set) var standardBolusStatusId: Int = 0
    public private(set) var standardBolusId: Int = 0
    public private(set) var standardBolusTimestamp: Int = 0
    public private(set) var standardBolusDeliveredVolume: Int = 0
    public private(set) var standardBolusEndReasonId: Int = 0
    public private(set) var standardBolusSourceId: Int = 0
    public private(set) var standardBolusTypeBitmask: Int = 0
    public private(set) var standardBolusRequestedVolume: Int = 0
    public private(set) var standardBolusSecondsSincePumpReset: Int = 0
    public private(set) var extendedBolusStatusId: Int = 0
    public private(set) var extendedBolusId: Int = 0
    public private(set) var extendedBolusTimestamp: Int = 0
    public private(set) var extendedBolusDeliveredVolume: Int = 0
    public private(set) var extendedBolusEndReasonId: Int = 0
    public private(set) var extendedBolusSourceId: Int = 0
    public private(set) var extendedBolusTypeBitmask: Int = 0
    public private(set) var extendedBolusRequestedVolume: Int = 0
    public private(set) var extendedBolusSecondsSincePumpReset: Int = 0
    public private(set) var extendedBolusDuration: Int = 0

    /// A bolus's status in this reply: no record (0), stopping (3) or finished (4). The values are the ones
    /// Tandem's Mobi app reads; which a t:slim sends when is unverified.
    public enum BolusStatus: Int, Sendable, CaseIterable {
        case invalid = 0, stopping = 3, finished = 4
    }
    /// The standard bolus's status, or `nil` for an id outside the known set.
    public var standardBolusStatus: BolusStatus? { BolusStatus(rawValue: standardBolusStatusId) }
    /// Why the standard bolus ended, or `nil` for an id outside the known set.
    public var standardBolusEndReason: BolusEndReason? { BolusEndReason(rawValue: standardBolusEndReasonId) }

    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 53 else { return }
        lastBolusTypeBitmask = Int(raw[0])
        standardBolusStatusId = Int(raw[1])
        standardBolusId = Bytes.readShort(raw, 2)
        standardBolusTimestamp = Int(Bytes.readUint32(raw, 6))
        standardBolusDeliveredVolume = Int(Bytes.readUint32(raw, 10))
        standardBolusEndReasonId = Int(raw[14])
        standardBolusSourceId = Int(raw[15])
        standardBolusTypeBitmask = Int(raw[16])
        standardBolusRequestedVolume = Int(Bytes.readUint32(raw, 17))
        standardBolusSecondsSincePumpReset = Int(Bytes.readUint32(raw, 21))
        extendedBolusStatusId = Int(raw[25])
        extendedBolusId = Bytes.readShort(raw, 26)
        extendedBolusTimestamp = Int(Bytes.readUint32(raw, 30))
        extendedBolusDeliveredVolume = Int(Bytes.readUint32(raw, 34))
        extendedBolusEndReasonId = Int(raw[38])
        extendedBolusSourceId = Int(raw[39])
        extendedBolusTypeBitmask = Int(raw[40])
        extendedBolusRequestedVolume = Int(Bytes.readUint32(raw, 41))
        extendedBolusSecondsSincePumpReset = Int(Bytes.readUint32(raw, 45))
        extendedBolusDuration = Int(Bytes.readUint32(raw, 49))
    }
    public mutating func parse(_ raw: [UInt8]) { self = LastBolusStatusV3Response(cargo: raw) }
}

/// Read response. Ported from LocalizationResponse.java (opcode raw -89).
public struct LocalizationResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 167, size: 7, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var glucoseUOM: Int = 0
    public private(set) var languageSelected: Int = 0
    public private(set) var regionSetting: Int = 0
    public private(set) var languagesAvailableBitmask: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 7 else { return }
        glucoseUOM = Int(raw[0])
        languageSelected = Int(raw[1])
        regionSetting = Int(raw[2])
        languagesAvailableBitmask = Int(Bytes.readUint32(raw, 3))
    }
    public mutating func parse(_ raw: [UInt8]) { self = LocalizationResponse(cargo: raw) }
}

/// Read response. Ported from PumpFeaturesV2Response.java (opcode raw -95).
public struct PumpFeaturesV2Response: ResponseMessage {
    public static let props = MessageProps(opCode: 161, size: 6, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var status: Int = 0
    public private(set) var supportedFeatureIndexId: Int = 0
    public private(set) var pumpFeaturesBitmask: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 6 else { return }
        status = Int(raw[0])
        supportedFeatureIndexId = Int(raw[1])
        pumpFeaturesBitmask = Int(Bytes.readUint32(raw, 2))
    }
    public mutating func parse(_ raw: [UInt8]) { self = PumpFeaturesV2Response(cargo: raw) }

    /// Index 0 is the main feature set (V1's bits); the other indexes (pumpX2's `SupportedFeatureIndex`: 1
    /// Control-IQ Pro, 2 control, 3 Control-IQ, 4 Dexcom, 5 Abbott, 6 secondary) are sets whose bits mean
    /// other things.
    public var isMainFeatureSet: Bool { supportedFeatureIndexId == 0 }
    /// Index 6, the secondary feature set. t:connect asks a pump at API 3.2 or later for it.
    public var isSecondaryFeatureSet: Bool { supportedFeatureIndexId == 6 }
    /// The secondary set's bit 9 (0x200), t:connect's `SecondaryFeaturesBitmask.isDynamicCGMWarmupSupported`.
    /// t:connect reads CGM status C in place of B when `PumpModel.isDynamicCGMWarmupSupported` is set; that the
    /// flag comes from this bit is matched by name, because its setter isn't in t:connect's Java. pumpX2 names
    /// only the set's bits 0 to 2. `nil` for a reply about another set.
    public var dynamicCGMWarmupSupported: Bool? {
        isSecondaryFeatureSet ? pumpFeaturesBitmask & 0x200 != 0 : nil
    }
    /// The main set's bit 28, the pump supporting control over Bluetooth (V1's `blePumpControlSupported`);
    /// `nil` for a reply about another set, where bit 28 is something else.
    public var blePumpControlSupported: Bool? { isMainFeatureSet ? pumpFeaturesBitmask & (1 << 28) != 0 : nil }
}

/// Read response. Ported from PumpVersionBResponse.java (opcode raw -123).
public struct PumpVersionBResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 133, size: 60, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var softwareName: String = ""
    public private(set) var configurationBitsA: Int = 0
    public private(set) var configurationBitsB: Int = 0
    public private(set) var serialNumber: Int = 0
    public private(set) var modelNumber: Int = 0
    public private(set) var pumpRevision: String = ""
    public private(set) var pcbPartNumberA: Int = 0
    public private(set) var pcbSerialNumberA: Int = 0
    public private(set) var pcbRevisionNumberA: String = ""
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 60 else { return }
        softwareName = Bytes.readString(raw, 0, 20)
        configurationBitsA = Int(Bytes.readUint32(raw, 20))
        configurationBitsB = Int(Bytes.readUint32(raw, 24))
        serialNumber = Int(Bytes.readUint32(raw, 28))
        modelNumber = Int(Bytes.readUint32(raw, 32))
        pumpRevision = Bytes.readString(raw, 36, 8)
        pcbPartNumberA = Int(Bytes.readUint32(raw, 44))
        pcbSerialNumberA = Int(Bytes.readUint32(raw, 48))
        pcbRevisionNumberA = Bytes.readString(raw, 52, 8)
    }
    public mutating func parse(_ raw: [UInt8]) { self = PumpVersionBResponse(cargo: raw) }
}

/// Read response. Ported from RemindersResponse.java.
public struct RemindersResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 89, size: 105, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var lowBGThreshold: Int = 0
    public private(set) var highBGThreshold: Int = 0
    public private(set) var siteChangeDays: Int = 0
    public private(set) var status: Int = 0

    /// One reminder's settings, 11 bytes, as Tandem's Mobi app and pumpX2 read them: frequency (u32), start and
    /// end in minutes after midnight (u16 each), the active days (a bitmask; its day order isn't stated in
    /// readable code), enabled, and a validity byte.
    public struct Reminder: Sendable, Equatable {
        public let frequency: UInt32
        public let startMinutes: Int
        public let endMinutes: Int
        public let activeDays: Int
        public let enabled: Bool
        public let validity: Int

        init(_ raw: [UInt8], at i: Int) {
            frequency = Bytes.readUint32(raw, i)
            startMinutes = Bytes.readShort(raw, i + 4)
            endMinutes = Bytes.readShort(raw, i + 6)
            activeDays = Int(raw[i + 8])
            enabled = raw[i + 9] != 0
            validity = Int(raw[i + 10])
        }
    }

    /// The nine reminders, in the reply's order: low BG, high BG, site change, the four missed-meal (missed
    /// bolus) reminders, after-bolus and additional-bolus. Empty when the reply is short.
    public private(set) var reminders: [Reminder] = []
    public var lowBGReminder: Reminder? { reminders.count == 9 ? reminders[0] : nil }
    public var highBGReminder: Reminder? { reminders.count == 9 ? reminders[1] : nil }
    public var siteChangeReminder: Reminder? { reminders.count == 9 ? reminders[2] : nil }
    /// The missed-meal reminders, 0 to 3 (`SetMissedMealBolusReminderRequest.reminderIndex`).
    public var missedMealReminders: [Reminder] { reminders.count == 9 ? Array(reminders[3...6]) : [] }
    public var afterBolusReminder: Reminder? { reminders.count == 9 ? reminders[7] : nil }
    public var additionalBolusReminder: Reminder? { reminders.count == 9 ? reminders[8] : nil }

    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 105 else { return }
        reminders = (0..<9).map { Reminder(raw, at: $0 * 11) }
        lowBGThreshold = Bytes.readShort(raw, 99)
        highBGThreshold = Bytes.readShort(raw, 101)
        siteChangeDays = Int(raw[103])
        status = Int(raw[104])
    }
    public mutating func parse(_ raw: [UInt8]) { self = RemindersResponse(cargo: raw) }
}

/// Read response. Ported from SecretMenuResponse.java (opcode raw -67).
public struct SecretMenuResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 189, size: 8, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var timeOfLastConnectionTimestampSeconds: Int = 0
    public private(set) var reservedValue: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 8 else { return }
        timeOfLastConnectionTimestampSeconds = Int(Bytes.readUint32(raw, 0))
        reservedValue = Int(Bytes.readUint32(raw, 4))
    }
    public mutating func parse(_ raw: [UInt8]) { self = SecretMenuResponse(cargo: raw) }
}

/// Read response. Ported from StreamDataReadinessResponse.java (opcode raw -57).
public struct StreamDataReadinessResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 199, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var freestyleLibre2ReadinessId: Int = 0
    public private(set) var streamDataTypeOrdinal: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 2 else { return }
        freestyleLibre2ReadinessId = Int(raw[0])
        streamDataTypeOrdinal = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = StreamDataReadinessResponse(cargo: raw) }
}

/// PumpStatus, the reply to op 110: one bitmask of what the pump is doing and allows. Ported from
/// UnknownMobiOpcode110Response.java, which leaves the cargo undecoded. The bits are Tandem's Mobi app's
/// (`PumpStatus.from(long)`, readable Kotlin): 0 to 10, then 13, 14 and 15; 11 and 12 are not read. The app
/// reads the cargo into that value in native code; it is read here as the 4-byte little-endian u32, Tandem's
/// layout for every multi-byte field, and both of pumpX2's captures of a real Mobi's reply read that way have
/// the cartridge-installed and ready-for-therapy bits set. What each bit means on the pump is the app's name
/// for it, not checked on a pump.
public struct UnknownMobiOpcode110Response: ResponseMessage {
    public static let props = MessageProps(opCode: 111, size: 4, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    /// The whole bitmask; 0 when the cargo is short, so every flag reads false.
    public private(set) var bitmask: UInt32 = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 4 else { return }
        bitmask = Bytes.readUint32(raw, 0)
    }
    public mutating func parse(_ raw: [UInt8]) { self = UnknownMobiOpcode110Response(cargo: raw) }

    private func bit(_ n: UInt32) -> Bool { bitmask & (1 << n) != 0 }

    public var isDeliveringTherapy: Bool { bit(0) }
    public var canResumeTherapy: Bool { bit(1) }
    public var canAutoResume: Bool { bit(2) }
    public var isBolusAllowed: Bool { bit(3) }
    public var isCartridgeChangeCompleted: Bool { bit(4) }
    public var isDeliveringBasal: Bool { bit(5) }
    public var isDeliveringBolus: Bool { bit(6) }
    public var isDeliveringNormalBolus: Bool { bit(7) }
    public var isFillTubingAllowed: Bool { bit(8) }
    public var isBasalState: Bool { bit(9) }
    public var isPrepCartridgeState: Bool { bit(10) }
    public var isEstimateState: Bool { bit(13) }
    public var isCartridgeInstalled: Bool { bit(14) }
    public var isReadyForTherapy: Bool { bit(15) }
}

/// The snooze settings (op 117 on a Mobi), as Tandem's Mobi app decodes them: byte 0 whether snooze is on,
/// byte 1 its length in minutes, unsigned (the app's choices are 0, 10, 20 and 30). Not registered in
/// `ResponseParser`, where op 117 is pumpX2's `GetSavedG7PairingCodeResponse`: the link turns a reply to
/// `SnoozeSettingsRequest` into this. No real Mobi's reply is on record.
public struct SnoozeSettingsResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 117, size: 2, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var enabled = false
    public private(set) var minutes = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 2 else { return }
        enabled = raw[0] != 0
        minutes = Int(raw[1])
    }
    public mutating func parse(_ raw: [UInt8]) { self = SnoozeSettingsResponse(cargo: raw) }
}

/// Tandem's Mobi app's name for op 111.
public typealias PumpStatusResponse = UnknownMobiOpcode110Response

/// Read response. Ported from TempRateResponse.java.
public struct TempRateResponse: ResponseMessage {
    public static let props = MessageProps(opCode: 43, size: 10, type: .response, characteristic: .currentStatus)
    public var cargo: [UInt8]
    public private(set) var active: Bool = false
    public private(set) var percentage: Int = 0
    public private(set) var startTimeRaw: Int = 0
    public private(set) var duration: Int = 0
    public init() { cargo = [] }
    public init(cargo raw: [UInt8]) {
        cargo = raw
        guard raw.count >= 10 else { return }
        active = raw[0] != 0
        percentage = Int(raw[1])
        startTimeRaw = Int(Bytes.readUint32(raw, 2))
        duration = Int(Bytes.readUint32(raw, 6))
    }
    public mutating func parse(_ raw: [UInt8]) { self = TempRateResponse(cargo: raw) }
}
