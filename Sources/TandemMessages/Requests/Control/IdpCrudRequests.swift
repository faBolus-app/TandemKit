import Foundation

/// Insulin-delivery-profile CRUD (A2). Create/Delete/Rename **modify insulin delivery** (they can
/// change the active profile set); SetIDPSegment/SetIDPSettings edit a profile's parameters
/// (upstream flags them non-insulin). All signed CONTROL; gate behind advanced-control + Mobi and
/// bench-validate the insulin-affecting ones. Ports of the `request/control/*IDP*` classes.

/// The most UTF-8 bytes a profile name takes. Its field is 17 bytes in CreateIDP and 16 plus a zero in
/// RenameIDP; Tandem's Mobi app writes 16 bytes and a zero in both, so the pump always finds the end of the
/// name.
public let idpNameMaxBytes = 16

/// Whether `name` fits a profile name field whole: at most `idpNameMaxBytes` UTF-8 bytes, and no zero byte,
/// which would end the name early on the pump. Tandem's Mobi app cuts a longer name at 16 bytes, which can
/// split a character; a request here refuses it instead, so the pump never gets a name the user didn't give.
public func isValidIDPName(_ name: String) -> Bool {
    let bytes = Array(name.utf8)
    return bytes.count <= idpNameMaxBytes && !bytes.contains(0)
}

/// Creates a new IDP with a first time-segment (opcode 0xE6 → 0xE7). 35-byte cargo. modInsulin. Returns nil
/// for a name that doesn't fit (`isValidIDPName`), a basal above the highest maximum basal limit
/// (`SetMaxBasalLimitRequest.maxMaxHourlyBasalMilliunits`, 15 U/hr), or a value past its field's width (u16 or
/// byte), rather than wrapping it.
public struct CreateIDPRequest: Message {
    public static let props = MessageProps(
        opCode: 0xE6, size: 35, signed: true, type: .request, characteristic: .control, modifiesInsulinDelivery: true,
        responseOpCode: 0xE7, supportedDevices: [.mobi])
    public var cargo: [UInt8]
    public private(set) var name = ""
    public init() { cargo = [] }
    public init?(
        name: String, firstSegmentProfileCarbRatio: UInt32, firstSegmentProfileStartTime: Int = 0,
        firstSegmentProfileBasalRate: Int, firstSegmentProfileTargetBG: Int, firstSegmentProfileISF: Int,
        profileInsulinDuration: Int, timeSegmentBitmask: Int, bolusSettingsBitmask: Int,
        carbEntry: Int, idpSourceId: Int
    ) {
        guard isValidIDPName(name), isWithinBasalCeiling(firstSegmentProfileBasalRate),
            Bytes.fitU16(
                firstSegmentProfileStartTime, firstSegmentProfileBasalRate, firstSegmentProfileTargetBG,
                firstSegmentProfileISF, profileInsulinDuration),
            Bytes.fitByte(timeSegmentBitmask, bolusSettingsBitmask, idpSourceId, carbEntry)
        else { return nil }
        self.name = name
        self.cargo = Bytes.combine(
            Bytes.writeString(name, 17),
            Bytes.toUint32(firstSegmentProfileCarbRatio),
            Bytes.firstTwoBytesLittleEndian(firstSegmentProfileStartTime),
            Bytes.firstTwoBytesLittleEndian(firstSegmentProfileBasalRate),
            Bytes.firstTwoBytesLittleEndian(firstSegmentProfileTargetBG),
            Bytes.firstTwoBytesLittleEndian(firstSegmentProfileISF),
            Bytes.firstTwoBytesLittleEndian(profileInsulinDuration),
            [UInt8(timeSegmentBitmask), UInt8(bolusSettingsBitmask)],
            [UInt8(idpSourceId)],
            [UInt8(carbEntry)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Deletes an IDP (opcode 0xAE → 0xAF). 2-byte cargo: idpId + profileIndex. modInsulin. Nil for a value past
/// its byte.
public struct DeleteIDPRequest: Message {
    public static let props = MessageProps(
        opCode: 0xAE, size: 2, signed: true, type: .request, characteristic: .control, modifiesInsulinDelivery: true,
        responseOpCode: 0xAF, supportedDevices: [.mobi])
    public var cargo: [UInt8]
    public private(set) var idpId = 0, profileIndex = 0
    public init() { cargo = [] }
    public init?(idpId: Int, profileIndex: Int) {
        guard Bytes.fitByte(idpId, profileIndex) else { return nil }
        self.idpId = idpId
        self.profileIndex = profileIndex
        self.cargo = [UInt8(idpId), UInt8(profileIndex)]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let b = removeSignedRequestHmacBytes(raw)
        cargo = b
        if b.count >= 2 {
            idpId = Int(b[0])
            profileIndex = Int(b[1])
        }
    }
}

/// Renames an IDP (opcode 0xA8 → 0xA9). 19-byte cargo: idpId + profileIndex + 16-byte name + 0.
/// modInsulin. Returns nil for a name that doesn't fit (`isValidIDPName`) or an id or index past its byte.
public struct RenameIDPRequest: Message {
    public static let props = MessageProps(
        opCode: 0xA8, size: 19, signed: true, type: .request, characteristic: .control, modifiesInsulinDelivery: true,
        responseOpCode: 0xA9, supportedDevices: [.mobi])
    public var cargo: [UInt8]
    public private(set) var idpId = 0, profileIndex = 0
    public private(set) var profileName = ""
    public init() { cargo = [] }
    public init?(idpId: Int, profileIndex: Int, profileName: String) {
        guard isValidIDPName(profileName), Bytes.fitByte(idpId, profileIndex) else { return nil }
        self.idpId = idpId
        self.profileIndex = profileIndex
        self.profileName = profileName
        self.cargo = Bytes.combine(
            [UInt8(idpId), UInt8(profileIndex)],
            Bytes.writeString(profileName, 16), [0])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets one IDP time-segment's parameters (opcode 0xAA → 0xAB). 17-byte cargo. Nil for a basal above the
/// highest maximum basal limit (`SetMaxBasalLimitRequest.maxMaxHourlyBasalMilliunits`, 15 U/hr) or a value past
/// its field's width (byte or u16), rather than wrapping it: a basal of 66000 mU/hr would otherwise go as 464.
public struct SetIDPSegmentRequest: Message {
    // The device-family claim is INHERITED for consistency with sibling IDP-CRUD requests, not
    // independently proven against the upstream annotation (upstream's own @MessageProps carries
    // no MOBI_ONLY tag). It fails SAFE (no-send). Metadata-only: no wire bytes change,
    // OracleParity unaffected.
    public static let props = MessageProps(
        opCode: 0xAA, size: 17, signed: true, type: .request, characteristic: .control, risk: .delivery,
        responseOpCode: 0xAB,
        supportedDevices: [.mobi])
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init?(
        idpId: Int, profileIndex: Int, segmentIndex: Int, operationId: Int,
        profileStartTime: Int, profileBasalRate: Int, profileCarbRatio: UInt32,
        profileTargetBG: Int, profileISF: Int, idpStatusId: Int
    ) {
        guard isWithinBasalCeiling(profileBasalRate),
            Bytes.fitByte(idpId, profileIndex, segmentIndex, operationId, idpStatusId),
            Bytes.fitU16(profileStartTime, profileBasalRate, profileTargetBG, profileISF)
        else { return nil }
        self.cargo = Bytes.combine(
            [UInt8(idpId), UInt8(profileIndex)],
            [UInt8(segmentIndex), UInt8(operationId)],
            Bytes.firstTwoBytesLittleEndian(profileStartTime),
            Bytes.firstTwoBytesLittleEndian(profileBasalRate),
            Bytes.toUint32(profileCarbRatio),
            Bytes.firstTwoBytesLittleEndian(profileTargetBG),
            Bytes.firstTwoBytesLittleEndian(profileISF),
            [UInt8(idpStatusId)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets IDP-level settings — insulin duration, carb entry (opcode 0xAC → 0xAD). 6-byte cargo:
/// idpId + profileIndex + LE uint16 profileInsulinDuration + profileCarbEntry + changeTypeId. Nil for a value
/// past its field's width.
public struct SetIDPSettingsRequest: Message {
    // The device-family claim is INHERITED for consistency with sibling IDP-CRUD requests, not
    // independently proven against the upstream annotation (upstream's own @MessageProps carries
    // no MOBI_ONLY tag). It fails SAFE (no-send). Metadata-only: no wire bytes change,
    // OracleParity unaffected.
    public static let props = MessageProps(
        opCode: 0xAC, size: 6, signed: true, type: .request, characteristic: .control, risk: .delivery,
        responseOpCode: 0xAD,
        supportedDevices: [.mobi])
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public init?(idpId: Int, profileIndex: Int, profileInsulinDuration: Int, profileCarbEntry: Int, changeTypeId: Int) {
        guard Bytes.fitByte(idpId, profileIndex, profileCarbEntry, changeTypeId), Bytes.fitU16(profileInsulinDuration)
        else { return nil }
        self.cargo = Bytes.combine(
            [UInt8(idpId), UInt8(profileIndex)],
            Bytes.firstTwoBytesLittleEndian(profileInsulinDuration),
            [UInt8(profileCarbEntry), UInt8(changeTypeId)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// A profile basal in milliunits per hour, from 0 to the highest maximum basal limit the delivery-limits write
/// accepts: no setting of that limit allows a basal above it, so a rate past it can only be a mistake.
func isWithinBasalCeiling(_ milliunitsPerHour: Int) -> Bool {
    (0...Int(SetMaxBasalLimitRequest.maxMaxHourlyBasalMilliunits)).contains(milliunitsPerHour)
}
