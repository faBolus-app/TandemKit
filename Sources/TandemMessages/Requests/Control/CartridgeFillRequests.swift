import Foundation

/// Cartridge-change / tubing-fill / cannula-fill workflow commands (A2, Mobi). Signed CONTROL
/// writes. The "enter mode" and fill/prime steps dispense or interrupt insulin, so those carry
/// `modifiesInsulinDelivery=true` — a send must allow `.delivery`, plus bench (saline)
/// validation + the advanced-control gate. Progress feedback arrives on CONTROL_STREAM (A3,
/// deferred until the cartridge UI is built). Ports of the `request/control/*CartridgeMode`,
/// `*FillTubingMode`, `FillCannula`, `PrimeTubingSuspend` classes.

/// Enters cartridge-change mode (opcode 0x90 → 0x91). Stops delivery.
public struct EnterChangeCartridgeModeRequest: Message {
    public static let props = MessageProps(
        opCode: 0x90, size: 0, signed: true, type: .request,
        characteristic: .control, modifiesInsulinDelivery: true, responseOpCode: 0x91)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Exits cartridge-change mode (opcode 0x92 → 0x93).
public struct ExitChangeCartridgeModeRequest: Message {
    public static let props = MessageProps(
        opCode: 0x92, size: 0, signed: true, type: .request,
        characteristic: .control, responseOpCode: 0x93)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Enters fill-tubing mode (opcode 0x94 → 0x95). Dispenses insulin to prime tubing.
public struct EnterFillTubingModeRequest: Message {
    // The device-family claim is INHERITED for documentation-consistency with sibling
    // FillCannulaRequest, not independently proven against the upstream annotation (upstream's
    // own @MessageProps carries no MOBI_ONLY tag). It fails SAFE (no-send). Metadata-only: no
    // wire bytes change, OracleParity unaffected.
    public static let props = MessageProps(
        opCode: 0x94, size: 0, signed: true, type: .request,
        characteristic: .control, modifiesInsulinDelivery: true, responseOpCode: 0x95,
        supportedDevices: [.mobi])
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Exits fill-tubing mode (opcode 0x96 → 0x97).
public struct ExitFillTubingModeRequest: Message {
    public static let props = MessageProps(
        opCode: 0x96, size: 0, signed: true, type: .request,
        characteristic: .control, responseOpCode: 0x97)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Fills the cannula with `primeSize` milliunits (opcode 0x98 → 0x99). Dispenses insulin.
/// 2-byte LE cargo.
public struct FillCannulaRequest: Message {
    public static let props = MessageProps(
        opCode: 0x98, size: 2, signed: true, type: .request,
        characteristic: .control, modifiesInsulinDelivery: true, responseOpCode: 0x99,
        supportedDevices: [.mobi], minApi: .mobi_v3_5)  // upstream MOBI_ONLY + MOBI_API_V3_5

    /// Bounds enforced upstream (`Validate.isTrue`, pumpX2 `FillCannulaRequest`): 0 is invalid (never a
    /// valid "no-op" fill) and > 3000 mU is rejected as a sanity check.
    public static let minPrimeSize = 1
    public static let maxPrimeSize = 3000

    /// Reject out-of-range `primeSize` by throwing BEFORE the byte-encode.
    public enum ValidationError: Error, Equatable, LocalizedError {
        case primeSizeOutOfRange(Int)
        // Human-readable message for a caller surfacing `error.localizedDescription`.
        public var errorDescription: String? {
            switch self {
            case .primeSizeOutOfRange(let s):
                return "Fill-cannula prime size \(s) mU is out of range — must be 1 to 3000 milliunits."
            }
        }
    }

    public var cargo: [UInt8]
    public private(set) var primeSize = 0
    public init() { cargo = [] }
    public init(primeSize: Int) throws {
        guard (Self.minPrimeSize...Self.maxPrimeSize).contains(primeSize) else {
            throw ValidationError.primeSizeOutOfRange(primeSize)
        }
        self.primeSize = primeSize
        self.cargo = Bytes.firstTwoBytesLittleEndian(primeSize)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if body.count >= 2 { primeSize = Bytes.readShort(body, 0) }
    }
}

/// Suspends the prime/tubing step (opcode 0xEE → 0xEF). For before ChangeCartridge, when the LoadStatus read
/// shows a tubing fill under way and not yet suspended (empty cargo; `EmptyRequestMessage`). No record of a real
/// Mobi accepting it. It stops insulin moving through the tubing, so it needs a `.delivery` grant; pumpX2
/// doesn't mark it `modifiesInsulinDelivery`, and the bytes stay pumpX2's.
public struct PrimeTubingSuspendRequest: Message {
    public static let props = MessageProps(
        opCode: 0xEE, size: 0, signed: true, type: .request,
        characteristic: .control, risk: .delivery, responseOpCode: 0xEF)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}
