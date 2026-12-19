import Foundation

/// Parameterized CURRENT_STATUS read requests (carry a small cargo, unsigned). Ports of the
/// corresponding `request/currentStatus/*Request` classes.

/// Reads why a bolus permission changed, for a given bolusId (opcode 0xA8 → 0xA9). LE uint16 cargo.
public struct BolusPermissionChangeReasonRequest: Message {
    public static let props = MessageProps(
        opCode: 0xA8, size: 2, type: .request, characteristic: .currentStatus, responseOpCode: 0xA9, minApi: .future)
    public var cargo: [UInt8]
    public private(set) var bolusId = 0
    public init() { cargo = [] }
    public init(bolusId: Int) {
        self.bolusId = bolusId
        cargo = Bytes.firstTwoBytesLittleEndian(bolusId)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = raw.count == Self.props.size ? raw : Bytes.dropFirst(raw, 3)
        cargo = b
        if b.count >= 2 { bolusId = Bytes.readShort(b, 0) }
    }
}

/// CGM support-package status for a device type (opcode 0xC8 → 0xC9). 1-byte cargo.
public struct CgmSupportPackageStatusRequest: Message {
    public static let props = MessageProps(
        opCode: 0xC8, size: 1, type: .request, characteristic: .currentStatus, responseOpCode: 0xC9, minApi: .future)
    public var cargo: [UInt8]
    public private(set) var deviceType = 0
    public init() { cargo = [] }
    public init(deviceType: Int) {
        self.deviceType = deviceType
        cargo = [UInt8(deviceType & 0xFF)]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = raw.count == Self.props.size ? raw : Bytes.dropFirst(raw, 3)
        cargo = b
        if !b.isEmpty { deviceType = Int(b[0]) }
    }
}

/// Common software info for an MCU type (opcode 0x8E → 0x8F). 1-byte cargo.
public struct CommonSoftwareInfoRequest: Message {
    public static let props = MessageProps(
        opCode: 0x8E, size: 1, type: .request, characteristic: .currentStatus, responseOpCode: 0x8F, minApi: .future)
    public var cargo: [UInt8]
    public private(set) var mcuType = 0
    public init() { cargo = [] }
    public init(mcuType: Int) {
        self.mcuType = mcuType
        cargo = [UInt8(mcuType & 0xFF)]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = raw.count == Self.props.size ? raw : Bytes.dropFirst(raw, 3)
        cargo = b
        if !b.isEmpty { mcuType = Int(b[0]) }
    }
}

/// Creates `numberOfLogs` history logs (opcode 0x7E → 0x7F). uint32 cargo.
///
/// Tandem's Mobi app sends it from its developer menu only, with 322432, to fill the pump's history-log
/// memory with synthetic logs; it says the pump refuses it except on Tandem's test firmware, and while a CGM
/// session, insulin delivery or Control-IQ is on, or off the charger. Filling the memory pushes out the real
/// logs, so it's `.destructive`. Unsigned on current status, as pumpX2 builds it; how a Mobi expects it is on
/// no record, so TandemKit never sends it (`SupportMatrix.unframedWrites`).
public struct CreateHistoryLogRequest: Message {
    public static let props = MessageProps(
        opCode: 0x7E, size: 4, type: .request, characteristic: .currentStatus, risk: .destructive,
        responseOpCode: 0x7F)
    public var cargo: [UInt8]
    public private(set) var numberOfLogs: UInt32 = 0
    public init() { cargo = [] }
    public init(numberOfLogs: UInt32) {
        self.numberOfLogs = numberOfLogs
        cargo = Bytes.toUint32(numberOfLogs)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = raw.count == Self.props.size ? raw : Bytes.dropFirst(raw, 3)
        cargo = b
        if b.count >= 4 { numberOfLogs = Bytes.readUint32(b, 0) }
    }
}

/// Stream-data readiness for a stream type (opcode 0xC6 → 0xC7). 1-byte cargo.
public struct StreamDataReadinessRequest: Message {
    public static let props = MessageProps(
        opCode: 0xC6, size: 1, type: .request, characteristic: .currentStatus, responseOpCode: 0xC7)
    public var cargo: [UInt8]
    public private(set) var streamDataType = 0
    public init() { cargo = [] }
    public init(streamDataType: Int) {
        self.streamDataType = streamDataType
        cargo = [UInt8(streamDataType & 0xFF)]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = raw.count == Self.props.size ? raw : Bytes.dropFirst(raw, 3)
        cargo = b
        if !b.isEmpty { streamDataType = Int(b[0]) }
    }
}

/// Pump feature set v2, selected by a feature index (opcode 0xA0 → 0xA1). 1-byte cargo (default 2).
public struct PumpFeaturesV2Request: Message {
    public static let props = MessageProps(
        opCode: 0xA0, size: 1, type: .request, characteristic: .currentStatus, responseOpCode: 0xA1, minApi: .v2_5)
    public var cargo: [UInt8]
    public private(set) var input = 2
    public init() { self.init(input: 2) }
    public init(input: Int) {
        self.input = input
        cargo = Bytes.firstByteLittleEndian(input)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = raw.count == Self.props.size ? raw : Bytes.dropFirst(raw, 3)
        cargo = b
        if !b.isEmpty { input = Int(b[0]) }
    }
}

/// Active auto-adjustment-mode bits (opcode 0x92 → 0x93). Upstream's default cargo is EMPTY.
public struct ActiveAamBitsRequest: Message {
    // Must stay device-UNgated (`supportedDevices == nil`), asserted by `MessagePropsGatingTests`'
    // `aamReadsCarryTheControlIQEraFloor()`: AAM is API-gated because a Control-IQ t:slim at a high-enough
    // API may legitimately support it. Debug `pump-software-4-0-unknown-version` (F2) tried a `[.mobi]` tag
    // here and reverted it. Same residual exposure as its op-120 sibling `HighestAamRequest`: on the t:slim
    // X2 observed at API 4.0 this floor no longer bites (lower-bound-only comparison, version above the
    // whole table) and `PumpKnownUnsupportedReads` is keyed on the literal "2.5", so both protections are
    // inert for this opcode on that firmware; nothing currently schedules it. Needs fail-CLOSED version
    // classification, not a device tag.
    public static let props = MessageProps(
        opCode: 0x92, size: 1, type: .request, characteristic: .currentStatus, responseOpCode: 0x93, minApi: .mobi_v3_5)

    /// Which kind of alert the read asks about: the one byte of cargo Tandem's Mobi app sends (its AAMType,
    /// by ordinal). The numbering is the app's enum order, inferred from its code; pumpX2 has no constructor
    /// that sets the byte.
    public enum AAMType: UInt8, Sendable, CaseIterable {
        case reminder = 0
        case alert = 1
        case alarm = 2
        case cgmAlert = 3
        case malfunction = 4
    }

    public var cargo: [UInt8]
    /// Upstream's default: empty, one byte short of the request's size.
    public init() { cargo = [] }
    public init(aamType: AAMType) { cargo = [aamType.rawValue] }
    public var aamType: AAMType? { cargo.first.flatMap(AAMType.init(rawValue:)) }
    public mutating func parse(_ raw: [UInt8]) { cargo = raw }
}
