import Foundation

/// Alert-threshold settings (A2). Signed CONTROL writes. Ports of
/// `request/control/{SetLowInsulinAlert,SetAutoOffAlert}Request`.

/// Sets the low-insulin (reservoir) alert threshold in units (opcode 0xDE → 0xDF). 1-byte cargo.
public struct SetLowInsulinAlertRequest: Message {
    public static let props = MessageProps(
        opCode: 0xDE, size: 1, signed: true, type: .request,
        characteristic: .control, responseOpCode: 0xDF)
    public var cargo: [UInt8]
    public private(set) var insulinThreshold = 0
    public init() { cargo = [] }
    /// Nil for a threshold that doesn't fit its byte, rather than wrapping it. Tandem's Mobi app offers 15 to
    /// 40 units; the pump's own range is on no record.
    public init?(insulinThreshold: Int) {
        guard (0...0xFF).contains(insulinThreshold) else { return nil }
        self.insulinThreshold = insulinThreshold
        self.cargo = [UInt8(insulinThreshold)]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if !body.isEmpty { insulinThreshold = Int(body[0]) }
    }
}

/// Sets the auto-off (no-activity shutoff) alert (opcode 0xE0 → 0xE1). 4-byte cargo:
/// enable byte + LE uint16 duration + bitmask byte. pumpX2 calls the duration minutes; Tandem's Mobi app
/// writes and reads it in **hours** (its Auto-Off picker offers 5 to 24 h, and PumpSettings' auto-shutdown
/// duration is read as hours), and always sends the bitmask 0x03 (enabled and duration changed). Both inits
/// refuse a duration outside 5 to 24, so a caller following pumpX2's minutes (720 for 12 h, about 30 days)
/// gets nil instead of an alarm that in effect never comes.
///
/// `.delivery`: when it fires the pump stops all delivery (the app's own confirmation text).
public struct SetAutoOffAlertRequest: Message {
    public static let props = MessageProps(
        opCode: 0xE0, size: 4, signed: true, type: .request,
        characteristic: .control, risk: .delivery, responseOpCode: 0xE1)
    /// The hours Tandem's Mobi app offers.
    public static let hours = 5...24
    public var cargo: [UInt8]
    public private(set) var enableAutoOff = false
    public private(set) var autoOffDuration = 0
    public private(set) var bitmask = 0
    public init() { cargo = [] }
    /// As Tandem's Mobi app sends it: `hours` from 5 to 24, both changed bits set (0x03).
    public init?(enabled: Bool, hours: Int) {
        self.init(enableAutoOff: enabled, autoOffDuration: hours, bitmask: 3)
    }
    /// pumpX2's form, with the duration in hours (5 to 24) and the bitmask within a byte; nil otherwise.
    public init?(enableAutoOff: Bool, autoOffDuration: Int, bitmask: Int) {
        guard Self.hours.contains(autoOffDuration), (0...0xFF).contains(bitmask) else { return nil }
        self.enableAutoOff = enableAutoOff
        self.autoOffDuration = autoOffDuration
        self.bitmask = bitmask
        self.cargo = Bytes.combine(
            [enableAutoOff ? 1 : 0],
            Bytes.firstTwoBytesLittleEndian(autoOffDuration),
            [UInt8(bitmask & 0xFF)])
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        guard body.count >= 4 else { return }
        enableAutoOff = body[0] != 0
        autoOffDuration = Bytes.readShort(body, 1)
        bitmask = Int(body[3])
    }
}
