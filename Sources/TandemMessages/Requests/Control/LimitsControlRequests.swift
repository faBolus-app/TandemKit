import Foundation

/// Delivery-limit settings (A2). Signed CONTROL writes. Ports of
/// `request/control/{SetMaxBolusLimit,SetMaxBasalLimit}Request`. Upstream does not flag these
/// `modifiesInsulinDelivery` (they set bounds, they don't dispense), but they need a `.delivery` grant: a limit
/// bounds every later bolus or basal (Tandem's GlobalMaxBolus and BasalLimit, `u16` and `u32` milliunits,
/// readable Java; the bytes are pumpX2's). Pair with the `GlobalMaxBolusSettings` / `BasalLimitSettings` reads.

/// Sets the max-bolus limit in milliunits (opcode 0x86 → 0x87). 2-byte LE cargo.
public struct SetMaxBolusLimitRequest: Message {
    public static let props = MessageProps(
        opCode: 0x86, size: 2, signed: true, type: .request,
        characteristic: .control, risk: .delivery, responseOpCode: 0x87)

    /// Matches pumpX2's own unconditionally-enforced floor/ceiling (`SetMaxBolusLimitRequest.java`
    /// MIN/MAX_BOLUS_LIMIT_MILLIUNITS), but the app team has not independently bench-confirmed it, so it is
    /// treated CONSERVATIVE/UNVERIFIED pending bench, like the minApi floors.
    public static let minMaxBolusMilliunits = 1_000  // 1.0 U — CONSERVATIVE/UNVERIFIED (T-1)
    public static let maxMaxBolusMilliunits = 25_000  // 25.0 U — matches Interlocks.absoluteMaxUnits

    /// Reject out-of-range args by throwing BEFORE the byte-encode.
    public enum ValidationError: Error, Equatable, LocalizedError {
        case maxBolusMilliunitsOutOfRange(Int)
        // Human-readable message for a caller surfacing `error.localizedDescription`.
        public var errorDescription: String? {
            switch self {
            case .maxBolusMilliunitsOutOfRange(let mu):
                return "Max bolus limit \(Double(mu) / 1000) U is out of range — must be 1.0 to 25.0 U."
            }
        }
    }

    public var cargo: [UInt8]
    public private(set) var maxBolusMilliunits = 0
    public init() { cargo = [] }
    public init(maxBolusMilliunits: Int) throws {
        guard (Self.minMaxBolusMilliunits...Self.maxMaxBolusMilliunits).contains(maxBolusMilliunits) else {
            throw ValidationError.maxBolusMilliunitsOutOfRange(maxBolusMilliunits)
        }
        self.maxBolusMilliunits = maxBolusMilliunits
        self.cargo = Bytes.firstTwoBytesLittleEndian(maxBolusMilliunits)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if body.count >= 2 { maxBolusMilliunits = Bytes.readShort(body, 0) }
    }
}

/// Sets the max hourly-basal limit in milliunits/hr (opcode 0x88 → 0x89). 4-byte uint32 cargo.
public struct SetMaxBasalLimitRequest: Message {
    public static let props = MessageProps(
        opCode: 0x88, size: 4, signed: true, type: .request,
        characteristic: .control, risk: .delivery, responseOpCode: 0x89)

    /// The floor is the one Tandem's Mobi app's delivery-limits screen enters (its input validator,
    /// `rangeTo(0.2, 15.0)` U/hr), below pumpX2's 1.0 U/hr (`SetMaxBasalLimitRequest.java`
    /// MIN_BASAL_LIMIT_MILLIUNITS); the ceiling, 15 U/hr, is both. Neither is confirmed on a pump.
    public static let minMaxHourlyBasalMilliunits: UInt32 = 200  // 0.2 U/hr, Tandem's Mobi app's floor (pumpX2: 1.0)
    public static let maxMaxHourlyBasalMilliunits: UInt32 = 15_000  // 15.0 U/hr

    /// Reject out-of-range args by throwing BEFORE the byte-encode.
    public enum ValidationError: Error, Equatable, LocalizedError {
        case maxHourlyBasalMilliunitsOutOfRange(UInt32)
        // Human-readable message for a caller surfacing `error.localizedDescription`.
        public var errorDescription: String? {
            switch self {
            case .maxHourlyBasalMilliunitsOutOfRange(let mu):
                return "Max basal limit \(Double(mu) / 1000) U/hr is out of range — must be 0.2 to 15.0 U/hr."
            }
        }
    }

    public var cargo: [UInt8]
    public private(set) var maxHourlyBasalMilliunits: UInt32 = 0
    public init() { cargo = [] }
    public init(maxHourlyBasalMilliunits: UInt32) throws {
        guard (Self.minMaxHourlyBasalMilliunits...Self.maxMaxHourlyBasalMilliunits).contains(maxHourlyBasalMilliunits)
        else {
            throw ValidationError.maxHourlyBasalMilliunitsOutOfRange(maxHourlyBasalMilliunits)
        }
        self.maxHourlyBasalMilliunits = maxHourlyBasalMilliunits
        self.cargo = Bytes.toUint32(maxHourlyBasalMilliunits)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if body.count >= 4 { maxHourlyBasalMilliunits = Bytes.readUint32(body, 0) }
    }
}
