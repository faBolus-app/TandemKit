import Foundation

/// Cancels/terminates an in-progress bolus (phone- or pump-initiated, including extended).
/// Signed. Port of `request/control/CancelBolusRequest` (opcode 0xA0 / -96, size 4 + HMAC).
public struct CancelBolusRequest: Message {
    public static let props = MessageProps(
        opCode: 0xA0,  // -96 as unsigned
        size: 4,
        signed: true,
        type: .request,
        characteristic: .control,
        responseOpCode: 0xA1,  // CancelBolusResponse
        minApi: .v2_5  // upstream API_V2_5
    )

    public var cargo: [UInt8]
    public private(set) var bolusId: Int = 0

    public init() { self.cargo = [] }

    /// Nil for a bolus id past 16 bits, rather than wrapping it into another bolus's id. A pump's bolus ids are
    /// 16-bit, so an id read from the pump always fits.
    public init?(bolusId: Int) {
        guard Bytes.fitU16(bolusId) else { return nil }
        self.cargo = Self.buildCargo(bolusId: bolusId)
        self.bolusId = bolusId
    }

    public mutating func parse(_ raw: [UInt8]) {
        let raw = removeSignedRequestHmacBytes(raw)
        self.cargo = raw
        guard raw.count == Self.props.size else { return }
        self.bolusId = Bytes.readShort(raw, 0)
    }

    static func buildCargo(bolusId: Int) -> [UInt8] {
        Bytes.combine(Bytes.firstTwoBytesLittleEndian(bolusId), [0, 0])
    }
}
