import Foundation

// Assorted A2 settings-write control commands (CGM alert thresholds, Control-IQ settings, extended
// bolus, G6 transmitter id). All signed CONTROL. Only `AdditionalBolus` dispenses insulin. Ports
// of the corresponding `request/control/*Request` classes.

// MARK: - CGM alert settings (non-insulin)

/// CGM high/low glucose alert (opcode 0xC2 → 0xC3). 7-byte cargo: LE uint16 threshold +
/// LE uint16 repeatDurationMinutes + alertType + enable + bitmask.
public struct CgmHighLowAlertRequest: Message {
    public static let props = MessageProps(
        opCode: 0xC2, size: 7, signed: true, type: .request, characteristic: .control, responseOpCode: 0xC3)
    public var cargo: [UInt8]
    public private(set) var alertType = 0, threshold = 0, repeatDurationMinutes = 0, bitmask = 0
    public private(set) var enableAlert = false
    public init() { cargo = [] }
    /// Nil for a field that doesn't fit its width, rather than wrapping it, or an alert type other than Tandem's
    /// high 0 and low 1.
    public init?(alertType: Int, threshold: Int, repeatDurationMinutes: Int, enableAlert: Bool, bitmask: Int) {
        guard (0...1).contains(alertType), (0...0xFFFF).contains(threshold),
            (0...0xFFFF).contains(repeatDurationMinutes), (0...0xFF).contains(bitmask)
        else { return nil }
        self.alertType = alertType
        self.threshold = threshold
        self.repeatDurationMinutes = repeatDurationMinutes
        self.enableAlert = enableAlert
        self.bitmask = bitmask
        self.cargo = Bytes.combine(
            Bytes.firstTwoBytesLittleEndian(threshold),
            Bytes.firstTwoBytesLittleEndian(repeatDurationMinutes),
            [UInt8(alertType & 0xFF), enableAlert ? 1 : 0, UInt8(bitmask & 0xFF)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// CGM out-of-range alert (opcode 0xC6 → 0xC7). 3-byte cargo: enable + alertDelay + bitmask.
public struct CgmOutOfRangeAlertRequest: Message {
    public static let props = MessageProps(
        opCode: 0xC6, size: 3, signed: true, type: .request, characteristic: .control, responseOpCode: 0xC7)
    public var cargo: [UInt8]
    public private(set) var enable = false
    public private(set) var alertDelay = 0, bitmask = 0
    public init() { cargo = [] }
    /// Nil for a delay or bitmask that doesn't fit its byte, rather than wrapping it.
    public init?(enable: Bool, alertDelay: Int, bitmask: Int) {
        guard (0...0xFF).contains(alertDelay), (0...0xFF).contains(bitmask) else { return nil }
        self.enable = enable
        self.alertDelay = alertDelay
        self.bitmask = bitmask
        self.cargo = [enable ? 1 : 0, UInt8(alertDelay & 0xFF), UInt8(bitmask & 0xFF)]
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// CGM rise/fall rate alert (opcode 0xC4 → 0xC5). 4-byte cargo: alertType + enable + mgPerDl + bitmask.
public struct CgmRiseFallAlertRequest: Message {
    public static let props = MessageProps(
        opCode: 0xC4, size: 4, signed: true, type: .request, characteristic: .control, responseOpCode: 0xC5)
    public var cargo: [UInt8]
    public private(set) var alertType = 0, mgPerDl = 0, bitmask = 0
    public private(set) var enable = false
    public init() { cargo = [] }
    /// Nil for a rate or bitmask that doesn't fit its byte, rather than wrapping it, or an alert type other than
    /// Tandem's rise 0 and fall 1.
    public init?(alertType: Int, enable: Bool, mgPerDl: Int, bitmask: Int) {
        guard (0...1).contains(alertType), (0...0xFF).contains(mgPerDl), (0...0xFF).contains(bitmask) else {
            return nil
        }
        self.alertType = alertType
        self.enable = enable
        self.mgPerDl = mgPerDl
        self.bitmask = bitmask
        self.cargo = [UInt8(alertType & 0xFF), enable ? 1 : 0, UInt8(mgPerDl & 0xFF), UInt8(bitmask & 0xFF)]
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

// MARK: - Control-IQ settings

/// Changes Control-IQ settings — enable, weight, total daily insulin (opcode 0xCA → 0xCB). 6-byte
/// cargo: enabled + LE uint16 weightLbs + [1, tdi, change mask], as pumpX2 builds it. The last byte says
/// which of the three settings the pump should apply (pumpX2's `ChangeBitmask`): enabled 1, weight 2, total
/// daily insulin 4. Whether a pump honours a mask other than "enabled" alone is unverified.
public struct ChangeControlIQSettingsRequest: Message {
    public static let props = MessageProps(
        opCode: 0xCA, size: 6, signed: true, type: .request, characteristic: .control, risk: .delivery,
        responseOpCode: 0xCB)

    /// Byte 3, the weight's unit: the ordinal of Tandem's `WeightUnit` (NOT_SET 0, POUNDS 1, KILOGRAMS 2,
    /// UNKNOWN 3), which its `ControlIqSettingsRequestCargo` writes there (readable Java). pumpX2 writes 1 always.
    /// Tandem's Mobi app sends pounds only, and every capture is pounds; `kilograms` is untested on a pump.
    public enum WeightUnit: UInt8, Sendable {
        case pounds = 1
        case kilograms = 2
    }

    /// Which settings in the request the pump applies.
    public struct ChangeMask: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let enabled = ChangeMask(rawValue: 1)
        public static let weight = ChangeMask(rawValue: 2)
        public static let totalDailyInsulin = ChangeMask(rawValue: 4)
    }

    /// The ranges Tandem's Mobi app's Control-IQ screen enters (its input validators, `rangeTo(20.0, 440.0)`
    /// and `rangeTo(5.0, 200.0)`, whole numbers): weight in pounds, total daily insulin in units. The pump's
    /// own ranges are on no record.
    public static let weightPounds = 20...440
    public static let totalDailyInsulin = 5...200
    /// `weightPounds` in kilograms, rounded inward: a bound chosen here, not Tandem's (its app has no kilograms).
    public static let weightKilograms = 10...199

    public var cargo: [UInt8]
    public private(set) var enabled = false
    public private(set) var weightLbs = 0, totalDailyInsulinUnits = 0
    public private(set) var changeMask: ChangeMask = []
    /// Byte 3 (`WeightUnit`). `weightLbs` (kept for its callers) and `weight` are the weight in this unit.
    public private(set) var weightUnitRaw: UInt8 = 0
    public var weight: Int { weightLbs }
    public init() { cargo = [] }
    /// `changeMask` defaults to `.enabled`, pumpX2's default, so a change of weight or total daily insulin
    /// names its own bit.
    public init?(enabled: Bool, weightLbs: Int, totalDailyInsulinUnits: Int, changeMask: ChangeMask = .enabled) {
        self.init(
            enabled: enabled, weight: weightLbs, weightUnit: .pounds, totalDailyInsulinUnits: totalDailyInsulinUnits,
            changeMask: changeMask)
    }

    /// The weight in `weightUnit`. A field `changeMask` names must be in its range (`weightPounds` or
    /// `weightKilograms`, `totalDailyInsulin`). One it doesn't name may also be 0 (not set), as Tandem's app
    /// sends the values it last read, but nothing else outside its range: the pump's handling of a field the
    /// mask leaves out is on no record, so a weight of 1500 lb never goes out, named or not.
    public init?(
        enabled: Bool, weight: Int, weightUnit: WeightUnit, totalDailyInsulinUnits: Int,
        changeMask: ChangeMask = .enabled
    ) {
        let weights = weightUnit == .pounds ? Self.weightPounds : Self.weightKilograms
        func allowed(_ value: Int, _ range: ClosedRange<Int>, named: Bool) -> Bool {
            range.contains(value) || (!named && value == 0)
        }
        guard allowed(weight, weights, named: changeMask.contains(.weight)),
            allowed(totalDailyInsulinUnits, Self.totalDailyInsulin, named: changeMask.contains(.totalDailyInsulin))
        else { return nil }
        self.enabled = enabled
        self.weightLbs = weight
        self.weightUnitRaw = weightUnit.rawValue
        self.totalDailyInsulinUnits = totalDailyInsulinUnits
        self.changeMask = changeMask
        self.cargo = Bytes.combine(
            [enabled ? 1 : 0], Bytes.firstTwoBytesLittleEndian(weight),
            [weightUnit.rawValue, UInt8(totalDailyInsulinUnits), changeMask.rawValue])
    }
    public mutating func parse(_ raw: [UInt8]) {
        cargo = removeSignedRequestHmacBytes(raw)
        guard cargo.count >= Self.props.size else { return }
        enabled = cargo[0] == 1
        weightLbs = Bytes.readShort(cargo, 1)
        weightUnitRaw = cargo[3]
        totalDailyInsulinUnits = Int(cargo[4])
        changeMask = ChangeMask(rawValue: cargo[5])
    }
}

// MARK: - Extended bolus (INSULIN-AFFECTING)

/// Adds/continues an extended (additional) bolus referencing an existing bolusID (opcode
/// 0xFA → 0xFB). **modifiesInsulinDelivery** — bench-validate + gate. 4-byte cargo:
/// LE uint16 bolusID + LE uint16 reserve.
public struct AdditionalBolusRequest: Message {
    public static let props = MessageProps(
        opCode: 0xFA, size: 4, signed: true, type: .request, characteristic: .control, modifiesInsulinDelivery: true,
        responseOpCode: 0xFB)
    public var cargo: [UInt8]
    public private(set) var bolusID = 0, reserve = 0
    public init() { cargo = [] }
    public init(bolusID: Int, reserve: Int = 0) {
        self.bolusID = bolusID
        self.reserve = reserve
        self.cargo = Bytes.combine(Bytes.firstTwoBytesLittleEndian(bolusID), Bytes.firstTwoBytesLittleEndian(reserve))
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = removeSignedRequestHmacBytes(raw)
        cargo = b
        if b.count >= 4 {
            bolusID = Bytes.readShort(b, 0)
            reserve = Bytes.readShort(b, 2)
        }
    }
}

// MARK: - CGM transmitter id (non-insulin)

/// Sets the Dexcom G6 transmitter id (opcode 0xB0 → 0xB1). 16-byte cargo: 6-char string + 10 zero pad.
public struct SetG6TransmitterIdRequest: Message {
    // Device gating (F2, debug `pump-software-4-0-unknown-version`): the Mobi restriction is carried on the
    // MODEL axis, not left to the `.mobi_v3_5` floor as a de-facto proxy for it. A real t:slim X2 reported
    // API 4.0 — above the whole `ApiVersion` table — and since `isSupported` is lower-bound-only, the floor
    // alone stopped refusing this on a t:slim. The device-family claim is INHERITED from upstream pumpX2's
    // MOBI_API_V3_5 tagging, not independently proven; it fails SAFE (no-send). Metadata-only: no wire
    // bytes change, OracleParity unaffected.
    public static let props = MessageProps(
        opCode: 0xB0, size: 16, signed: true, type: .request, characteristic: .control, responseOpCode: 0xB1,
        supportedDevices: [.mobi], minApi: .mobi_v3_5)
    public var cargo: [UInt8]
    public private(set) var txId = ""
    public init() { cargo = [] }
    public init(txId: String) {
        self.txId = txId
        self.cargo = Bytes.combine(Bytes.writeString(txId, 6), [UInt8](repeating: 0, count: 10))
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = removeSignedRequestHmacBytes(raw)
        cargo = b
        if b.count >= 6 { txId = Bytes.readString(b, 0, 6) }
    }
}
