import Foundation

/// Pump-mode + active-profile control (A2). **Both modify insulin delivery** (they change
/// Control-IQ behavior / the active basal profile), so `modifiesInsulinDelivery=true` — a send
/// must allow `.delivery`, and these require bench (saline) validation before
/// being relied upon, behind the advanced-control + Mobi gate. Ports of
/// `request/control/{SetModes,SetActiveIDP}Request`.

/// Sets the pump user mode bitmap — sleep / exercise (opcode 0xCC → 0xCD). 1-byte bitmap cargo.
/// Precondition (per firmware): Control-IQ must be enabled. Port of `request/control/SetModesRequest`.
public struct SetModesRequest: Message {
    public static let props = MessageProps(
        opCode: 0xCC, size: 1, signed: true, type: .request,
        characteristic: .control, modifiesInsulinDelivery: true, responseOpCode: 0xCD,
        supportedDevices: [.mobi], minApi: .mobi_v3_5)  // upstream MOBI_ONLY + MOBI_API_V3_5

    /// The mode toggle carried in the 1-byte bitmap — **do not renumber**. 1 to 4 are pumpX2's and Tandem's
    /// Mobi app's alike, and a real Mobi is on record taking sleep and exercise from Tandem's app. The rest
    /// follow Tandem's Mobi app (its UserMode: stop all 0, eating soon on 5 and off 6), where pumpX2 has stop
    /// all at 5 and eating soon at 6 and 7, all marked unsupported by current firmware. Those three are the
    /// app's code, unverified on a pump.
    public enum ModeCommand: Int, CaseIterable {
        case stopAll = 0
        case sleepModeOn = 1
        case sleepModeOff = 2
        case exerciseModeOn = 3
        case exerciseModeOff = 4
        case eatingSoonOn = 5
        case eatingSoonOff = 6

        public var bitmap: Int { rawValue }
        public static func fromBitmap(_ bitmap: Int) -> ModeCommand? { ModeCommand(rawValue: bitmap) }
    }

    public var cargo: [UInt8]
    public private(set) var bitmap = 0
    public init() { cargo = [] }
    /// Nil for a bitmap that isn't one of the commands above (`ModeCommand`), rather than wrapping it: 256 would
    /// otherwise go as 0, stop all.
    public init?(bitmap: Int) {
        guard let mode = ModeCommand(rawValue: bitmap) else { return nil }
        self.init(mode: mode)
    }
    /// Convenience: build from a symbolic `ModeCommand` instead of a raw bitmap.
    public init(mode: ModeCommand) {
        self.bitmap = mode.bitmap
        self.cargo = [UInt8(mode.bitmap)]
    }
    /// The decoded mode, or nil if the bitmap isn't a known command.
    public var command: ModeCommand? { ModeCommand.fromBitmap(bitmap) }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if !body.isEmpty { bitmap = Int(body[0]) }
    }
}

/// Switches the active insulin-delivery profile (opcode 0xEC → 0xED). 2-byte cargo:
/// idpId + profileIndex. Changes basal delivery.
public struct SetActiveIDPRequest: Message {
    public static let props = MessageProps(
        opCode: 0xEC, size: 2, signed: true, type: .request,
        characteristic: .control, modifiesInsulinDelivery: true, responseOpCode: 0xED,
        supportedDevices: [.mobi])  // upstream MOBI_ONLY
    public var cargo: [UInt8]
    public private(set) var idpId = 0
    public private(set) var profileIndex = 0
    public init() { cargo = [] }
    /// Nil for an id or index past its byte, rather than wrapping it.
    public init?(idpId: Int, profileIndex: Int = 0) {
        guard Bytes.fitByte(idpId, profileIndex) else { return nil }
        self.idpId = idpId
        self.profileIndex = profileIndex
        self.cargo = [UInt8(idpId), UInt8(profileIndex)]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if body.count >= 2 {
            idpId = Int(body[0])
            profileIndex = Int(body[1])
        }
    }
}
