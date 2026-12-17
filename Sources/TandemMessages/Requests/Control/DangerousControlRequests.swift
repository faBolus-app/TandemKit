import Foundation

/// Power-user / dangerous control commands + internal-stream/test commands (A2). Signed CONTROL.
/// The pump-lifecycle ones (factory reset, shelf mode, disconnect) are destructive — the app must
/// expose them ONLY via the hidden Debug menu, never the normal control surface. Ports of the
/// corresponding `request/control/*Request` classes.

/// Activates shelf/storage mode (opcode 0xBA → 0xBB). Empty cargo. Dangerous.
///
/// Tandem's Mobi app sends it from its developer menu only. A developer write
/// (`SupportMatrix.developerWrites`).
public struct ActivateShelfModeRequest: Message {
    public static let props = MessageProps(
        opCode: 0xBA, size: 0, signed: true, type: .request, characteristic: .control, risk: .destructive,
        responseOpCode: 0xBB)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Disconnects the pump BLE session (opcode 0xBE → 0xBF). Empty cargo. Dangerous.
///
/// Tandem's Mobi app sends it to unpair, and a real Mobi answered it with status 0. What the pump does after
/// that (when it drops the link, whether it forgets the pairing at once) is on no record, and the link treats
/// a drop after it like any other: it reconnects. A caller that sends it stops the link
/// (`PumpConnection.stop()`) and forgets the pairing whatever the outcome.
public struct DisconnectPumpRequest: Message {
    // Device gating (F2, debug `pump-software-4-0-unknown-version`): Mobi restriction moved onto the MODEL
    // axis. A t:slim X2 at the observed API 4.0 sits above the entire `ApiVersion` table, so the
    // `.mobi_v3_5` floor alone no longer refused a `.destructive` command on a t:slim. Claim inherited from
    // upstream's MOBI_API_V3_5 tag; fails SAFE. Metadata-only (no wire bytes, OracleParity unaffected).
    public static let props = MessageProps(
        opCode: 0xBE, size: 0, signed: true, type: .request, characteristic: .control, risk: .destructive,
        responseOpCode: 0xBF, supportedDevices: [.mobi], minApi: .mobi_v3_5)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Factory reset (opcode 0xE8 → 0xE9). 8-byte cargo: uint32 key + uint32 serialNumber. DESTRUCTIVE.
public struct FactoryResetRequest: Message {
    public static let props = MessageProps(
        opCode: 0xE8, size: 8, signed: true, type: .request, characteristic: .control, risk: .destructive,
        responseOpCode: 0xE9)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init(key: UInt32, serialNumber: UInt32) {
        self.cargo = Bytes.combine(Bytes.toUint32(key), Bytes.toUint32(serialNumber))
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Factory reset "B" variant (opcode 0x7C → 0x7D). 9-byte cargo: uint32 key + uint32 serialNumber
/// + enableShelfMode. DESTRUCTIVE.
///
/// Tandem's Mobi app sends it from its developer menu only, as `init(serialNumber:)` builds it. A developer
/// write (`SupportMatrix.developerWrites`).
public struct FactoryResetBRequest: Message {
    public static let props = MessageProps(
        opCode: 0x7C, size: 9, signed: true, type: .request, characteristic: .control, risk: .destructive,
        responseOpCode: 0x7D)
    /// The key Tandem's Mobi app sends (its developer menu's factory-reset handler in `DMVViewModel`, which builds
    /// the request with this key, the pump's serial and shelf mode off).
    public static let tandemKey: UInt32 = 0xAAC3553C
    public var cargo: [UInt8]
    public init() { cargo = [] }
    /// As Tandem's Mobi app sends it: its key, the pump's serial number (PumpVersion), shelf mode off.
    public init(serialNumber: UInt32) {
        self.init(key: Self.tandemKey, serialNumber: serialNumber, enableShelfMode: false)
    }
    public init(key: UInt32, serialNumber: UInt32, enableShelfMode: Bool) {
        self.cargo = Bytes.combine(Bytes.toUint32(key), Bytes.toUint32(serialNumber), [enableShelfMode ? 1 : 0])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Marks a user interaction (opcode 0x84 → 0x85). Empty cargo.
/// Tells the pump the user is interacting, resetting its inactivity timer. t:connect sends it when the
/// bolus screen opens, at API 3.0 or later; that choice is the caller's, as with every API floor.
public struct UserInteractionRequest: Message {
    public static let props = MessageProps(
        opCode: 0x84, size: 0, signed: true, type: .request, characteristic: .control, responseOpCode: 0x85)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Preflight for a data stream (opcode 0x82 → 0x83). Cargo: streamType + LE uint16 length + hmac.
public struct StreamDataPreflightRequest: Message {
    public static let props = MessageProps(
        opCode: 0x82, size: 3, signed: true, type: .request, characteristic: .control, responseOpCode: 0x83,
        minApi: .future)
    public var cargo: [UInt8]
    public private(set) var streamType = 0, length = 0
    public init() { cargo = [] }
    public init(streamType: Int, length: Int, hmac: [UInt8]) {
        self.streamType = streamType
        self.length = length
        self.cargo = Bytes.combine([UInt8(streamType & 0xFF)], Bytes.firstTwoBytesLittleEndian(length), hmac)
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// TIPS control generic test (opcode 0x76 → 0x77). 24-byte cargo: 6 × uint32 params.
///
/// Tandem's Mobi app sends it from its developer menu only. Its first parameter names the test: 1 overrides
/// the battery charge the pump reports (parameter 2 the percent, 3 a delay in seconds), 2 puts a junk log in
/// the history-log stream, 3 resets the history log's sequence number, 4 corrupts the history log's
/// current-status reply. The app says it needs Tandem's test pump firmware. `.destructive`, for what 3 and
/// 4 do to the pump's history. A developer write (`SupportMatrix.developerWrites`), sent only for a type from 1 to
/// 4, and for type 1 a charge from 0 to 101 percent, as the app limits it (`TandemPumpControlClientImpl`).
public struct SendTipsControlGenericTestRequest: Message {
    public static let props = MessageProps(
        opCode: 0x76, size: 24, signed: true, type: .request, characteristic: .control, risk: .destructive,
        responseOpCode: 0x77)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init(param1: UInt32, param2: UInt32, param3: UInt32, param4: UInt32, param5: UInt32, param6: UInt32) {
        self.cargo = Bytes.combine(
            Bytes.toUint32(param1), Bytes.toUint32(param2), Bytes.toUint32(param3),
            Bytes.toUint32(param4), Bytes.toUint32(param5), Bytes.toUint32(param6))
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}
