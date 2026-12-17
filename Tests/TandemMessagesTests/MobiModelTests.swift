import Foundation
import Testing
@testable import TandemMessages

/// What a Mobi answers differently, and the replies captured from real Mobis, as fixed vectors.
@Suite struct MobiModelTests {
    /// A capture's frame: the two-byte packet header dropped.
    private func frame(_ hex: String) throws -> [UInt8] { Array(try Hex.decode(hex).dropFirst(2)) }

    private func frame(_ packets: [String]) throws -> [UInt8] {
        try packets.flatMap { Array(try Hex.decode($0).dropFirst(2)) }
    }

    // MARK: Model numbers and API versions

    @Test func modelNumbersNameEachModel() {
        #expect(PumpModel.tslim.modelNumber == 1_000_354)
        #expect(PumpModel.mobi.modelNumber == 1_004_000)
        #expect(PumpModel(modelNumber: 1_000_354) == .tslim)
        #expect(PumpModel(modelNumber: 1_004_000) == .mobi)
        #expect(PumpModel(modelNumber: 0) == nil)
        #expect(PumpModel(modelNumber: 1_004_001) == nil)
    }

    /// API 3.11 (pumpX2's `MOBI_API_V3_11`, Mobi 7.9.2.0) sits inside Tandem's Mobi window, 3.8 up to
    /// below 4.0, compared as numbers, not as text.
    @Test func api3_11IsInsideTheMobiWindow() {
        #expect(ApiVersion.mobi_v3_11 == ApiVersion(major: 3, minor: 11))
        #expect(ApiVersion.mobi_v3_8 < .mobi_v3_11 && ApiVersion.mobi_v3_11 < .v4)
        #expect((ApiVersion.mobi_v3_8..<ApiVersion.v4).contains(.mobi_v3_11))
        #expect(!(ApiVersion.mobi_v3_8..<ApiVersion.v4).contains(.mobi_v3_6))
    }

    /// pumpX2's PumpVersion captures: a t:slim X2 reporting 1000354 and a Mobi reporting 1004000.
    @Test func pumpVersionCapturesCarryTheModelNumber() throws {
        let tslim = try ResponseParser.parse(
            frame: try frame(
                "0003550330ac9d0100ac9d01000000000000000000e3c86505df560f0030000000000000005044db404100000000000000a2430f008722"
            ), characteristic: .currentStatus)
        #expect((tslim.message as? PumpVersionResponse)?.modelNum == 1_000_354)
        let mobi = try ResponseParser.parse(
            frame: try frame(
                "001e551e309d8849d8000000000000000000000000e0b8120035750f003000000000000000adb8de0d3000000000000000e0510f00d0e6"
            ), characteristic: .currentStatus)
        let version = try #require(mobi.message as? PumpVersionResponse)
        #expect(version.modelNum == 1_004_000)
        #expect(PumpModel(modelNumber: version.modelNum) == .mobi)
    }

    /// A PumpVersionB reply captured from a Mobi (Control-IQ+ 7.9.0.2), in pumpX2's tests and jwoglom's
    /// TandemKit (MIT).
    @Test func pumpVersionBCapturedFromAMobi() throws {
        let parsed = try ResponseParser.parse(
            frame: try frame(
                "000685063c436f6e74726f6c2d49512b20372e392e302e32000000000000000000aeab1600e0510f00300000000000"
                    + "00003c6d0f002889fa0e300000000000000013da"), characteristic: .currentStatus)
        let b = try #require(parsed.message as? PumpVersionBResponse)
        #expect(b.softwareName == "Control-IQ+ 7.9.0.2")
        #expect(b.serialNumber == 1_485_742)
        #expect(b.modelNumber == 1_004_000)
        #expect(b.pcbPartNumberA == 1_011_004)
        #expect(b.pcbSerialNumberA == 251_300_136)
    }

    /// LastBolusStatus C captured from a Mobi by jwoglom's TandemKit (MIT): a completed 0.4 U remote bolus.
    /// The capture carried the packet CRC past the 53-byte message; it is cut off here.
    @Test func lastBolusStatusV3CapturedFromAMobi() throws {
        let capture = try Hex.decode(
            "0104070c0000393827239001000003080990010000bbb106000000000000000000000000000000000000000000ffffffff000000002c61"
        )
        let r = LastBolusStatusV3Response(cargo: Array(capture.prefix(LastBolusStatusV3Response.props.size)))
        #expect(r.lastBolusTypeBitmask == 1)
        #expect(r.standardBolusStatusId == 4)
        #expect(r.standardBolusId == 3079)
        #expect(r.standardBolusTimestamp == 589_772_857)
        #expect(r.standardBolusDeliveredVolume == 400)
        #expect(r.standardBolusEndReasonId == 3)
        #expect(r.standardBolusSourceId == 8)
        #expect(r.standardBolusTypeBitmask == 9)
        #expect(r.standardBolusRequestedVolume == 400)
        #expect(r.standardBolusSecondsSincePumpReset == 438_715)
        #expect(r.extendedBolusStatusId == 0 && r.extendedBolusId == 0)
        #expect(r.extendedBolusSecondsSincePumpReset == 4_294_967_295)
    }

    // MARK: Op 142/143

    /// The Mobi's 51-byte software info, built by pumpX2's Mobi constructor, decodes by the Mobi's layout.
    @Test func mobiSoftwareInfoDecodesByTheMobiLayout() throws {
        let packets = try OracleRunner.encode(
            txId: 5, messageName: "CommonSoftwareInfoResponse",
            json: #"[1, "0123456789ABCDEF", 1013045, 3, "FEDCBA9876543210", 1011004, 2]"#
        ).packets
        let parsed = try ResponseParser.parse(frame: try frame(packets), characteristic: .currentStatus)
        let common = try #require(parsed.message as? CommonSoftwareInfoResponse)
        #expect(common.cargo.count == 51)
        guard case .mobi(let info) = SoftwareInfoReply(common, model: .mobi) else {
            Issue.record("expected the Mobi layout")
            return
        }
        #expect(info.mcuType == 1)
        #expect(info.appSoftwareVersion == "0123456789ABCDEF")
        #expect(info.appSoftwarePartNumber == 1_013_045)
        #expect(info.appSoftwarePartRevisionNumber == 3)
        #expect(info.bootloaderVersion == "FEDCBA9876543210")
        #expect(info.bootloaderPartNumber == 1_011_004)
        #expect(info.bootloaderPartRevisionNumber == 2)
        // Too short for a t:slim's layout: never read as one.
        #expect(SoftwareInfoReply(common, model: .tslim) == nil)
    }

    /// The t:slim's layout, built by pumpX2's eight-argument constructor (59 bytes, what t:connect reads).
    @Test func tslimSoftwareInfoDecodesByTheTslimLayout() throws {
        let packets = try OracleRunner.encode(
            txId: 5, messageName: "CommonSoftwareInfoResponse",
            json: #"["7.6.1.2", 1005279, 4, 5, "BOOT-1", 1000123, 6, 7]"#
        ).packets
        let parsed = try ResponseParser.parse(frame: try frame(packets), characteristic: .currentStatus)
        let common = try #require(parsed.message as? CommonSoftwareInfoResponse)
        #expect(common.cargo.count == CommonSoftwareInfoResponse.tslimSize)
        guard case .tslim(let info) = SoftwareInfoReply(common, model: .tslim) else {
            Issue.record("expected the t:slim layout")
            return
        }
        #expect(info.appSoftwareVersion == "7.6.1.2")
        #expect(info.appSoftwarePartNumber == 1_005_279)
        #expect(info.appSoftwarePartDashNumber == 4)
        #expect(info.appSoftwarePartRevisionNumber == 5)
        #expect(info.bootloaderVersion == "BOOT-1")
        #expect(info.bootloaderPartNumber == 1_000_123)
        #expect(info.bootloaderPartDashNumber == 6)
        #expect(info.bootloaderPartRevisionNumber == 7)
    }

    @Test func softwareInfoTooShortForItsModelDecodesToNothing() {
        let short = CommonSoftwareInfoResponse(cargo: [UInt8](repeating: 0, count: 50))
        #expect(SoftwareInfoReply(short, model: .mobi) == nil)
        #expect(SoftwareInfoReply(short, model: .tslim) == nil)
    }

    // MARK: Tandem's Mobi app's numbering

    /// SetModes 0, 5 and 6 are Tandem's Mobi app's (stop all, eating soon on and off); 1 to 4 stay as before.
    @Test func setModesFollowsTheMobiAppsNumbering() {
        #expect(SetModesRequest.ModeCommand.stopAll.bitmap == 0)
        #expect(SetModesRequest.ModeCommand.eatingSoonOn.bitmap == 5)
        #expect(SetModesRequest.ModeCommand.eatingSoonOff.bitmap == 6)
        #expect(SetModesRequest(mode: .eatingSoonOn).cargo == [5])
        #expect(SetModesRequest(bitmap: 7) == nil)  // not a command, so not sent
        #expect(SetModesRequest.ModeCommand.allCases.map(\.bitmap) == [0, 1, 2, 3, 4, 5, 6])
    }

    /// The change mask names which Control-IQ settings the pump applies. The default mask stays byte-exact with
    /// the oracle (`changeControlIQSettingsRequestMatchesOracle`); pumpX2's mask constructors take an int or a
    /// set with four arguments each, which the oracle's reflection can't tell apart, so the other masks are
    /// checked against pumpX2's `buildCargo` layout: enabled, weight (u16), 1, total daily insulin, mask.
    @Test func controlIQChangeMaskFollowsPumpX2sLayout() throws {
        let weight = try #require(
            ChangeControlIQSettingsRequest(
                enabled: true, weightLbs: 160, totalDailyInsulinUnits: 42, changeMask: .weight))
        #expect(weight.cargo == [1, 160, 0, 1, 42, 2])
        let all = try #require(
            ChangeControlIQSettingsRequest(
                enabled: false, weightLbs: 300, totalDailyInsulinUnits: 80,
                changeMask: [.enabled, .weight, .totalDailyInsulin]))
        #expect(all.cargo == [0, 0x2C, 0x01, 1, 80, 7])
        #expect(
            ChangeControlIQSettingsRequest(enabled: true, weightLbs: 20, totalDailyInsulinUnits: 5)?.cargo.last == 1)
        var parsed = ChangeControlIQSettingsRequest()
        parsed.parse(weight.cargo)
        #expect(parsed.changeMask == .weight && parsed.weightLbs == 160 && parsed.totalDailyInsulinUnits == 42)
        #expect(parsed.enabled)
    }

    /// A profile name always ends with a zero on the pump, and a name that doesn't fit is refused, never cut.
    @Test func idpNamesAreRefusedRatherThanCut() throws {
        let sixteen = "ABCDEFGHIJKLMNOP"
        let create = try #require(
            CreateIDPRequest(
                name: sixteen, firstSegmentProfileCarbRatio: 3000, firstSegmentProfileBasalRate: 1000,
                firstSegmentProfileTargetBG: 100, firstSegmentProfileISF: 2, profileInsulinDuration: 300,
                timeSegmentBitmask: 31, bolusSettingsBitmask: 5, carbEntry: 1, idpSourceId: 255))
        #expect(Array(create.cargo.prefix(16)) == Array(sixteen.utf8) && create.cargo[16] == 0)
        let rename = try #require(RenameIDPRequest(idpId: 1, profileIndex: 0, profileName: sixteen))
        #expect(rename.cargo.last == 0)
        for bad in ["ABCDEFGHIJKLMNOPQ", "Café Café Café!", "bad\u{0}name"] {
            #expect(!isValidIDPName(bad), "\(bad)")
            #expect(RenameIDPRequest(idpId: 1, profileIndex: 0, profileName: bad) == nil)
            #expect(
                CreateIDPRequest(
                    name: bad, firstSegmentProfileCarbRatio: 3000, firstSegmentProfileBasalRate: 1000,
                    firstSegmentProfileTargetBG: 100, firstSegmentProfileISF: 2, profileInsulinDuration: 300,
                    timeSegmentBitmask: 31, bolusSettingsBitmask: 5, carbEntry: 1, idpSourceId: 255) == nil)
        }
        #expect(isValidIDPName("Café") && isValidIDPName(""))
    }

    /// ActiveAAM's request carries the one byte naming the alert kind, as Tandem's Mobi app sends it.
    @Test func activeAamCarriesItsType() {
        #expect(ActiveAamBitsRequest(aamType: .reminder).cargo == [0])
        #expect(ActiveAamBitsRequest(aamType: .malfunction).cargo == [4])
        #expect(ActiveAamBitsRequest(aamType: .alarm).cargo.count == ActiveAamBitsRequest.props.size)
        #expect(ActiveAamBitsRequest(aamType: .cgmAlert).aamType == .cgmAlert)
        #expect(ActiveAamBitsRequest().cargo.isEmpty)  // pumpX2's default, unchanged
    }

    /// A G7 code reply with status 0 but pairing status "invalid code" is not accepted.
    @Test func g7JoinReadsThePairingStatus() {
        let ok = SetDexcomG7PairingCodeResponse(cargo: [0, 0])
        #expect(ok.accepted && ok.pairingStatus == .success)
        let wrongCode = SetDexcomG7PairingCodeResponse(cargo: [0, 3])
        #expect(!wrongCode.accepted && wrongCode.pairingStatus == .invalidPairingCode)
        let other = SetDexcomG7PairingCodeResponse(cargo: [0, 5])
        #expect(!other.accepted && other.pairingStatus == .other(5))
        #expect(!SetDexcomG7PairingCodeResponse(cargo: [1, 0]).accepted)
        #expect(!SetDexcomG7PairingCodeResponse(cargo: [0]).accepted)
    }

    /// Op 116 means the saved G7 code to pumpX2 and the snooze settings to Tandem's Mobi app. Its tags still
    /// allow every pump, so a pump whose model isn't known gets it as before; the link refuses it to a Mobi
    /// (`ModelLinkPolicy.mobi.refused`, tested in the link's tests).
    @Test func op116StaysUntaggedByModel() {
        #expect(GetSavedG7PairingCodeRequest.props.supportedDevices == nil)
    }

    // MARK: Unverified signed replies

    private let key = Array("6VeDeRAL5DCigGw2".utf8)

    /// A signed BolusPermissionResponse frame, its trailer made under `key`.
    private func signedFrame(key: [UInt8]) throws -> [UInt8] {
        try Packetize.packetize(
            BolusPermissionResponse(cargo: [0, 7, 0, 0, 0, 0]), authenticationKey: key, txId: 3,
            pumpTimeSinceReset: 1_000, actionsAffectingInsulinDeliveryEnabled: true
        ).flatMap { Array($0.build().dropFirst(2)) }
    }

    /// With the signature not required, only an HMAC that doesn't verify passes, marked unverified.
    @Test func anHmacMismatchPassesUnverifiedWhenNotRequired() throws {
        let frame = try signedFrame(key: [0xBA, 0xD0])
        let parsed = try ResponseParser.parse(
            frame: frame, characteristic: .control, authenticationKey: key, requireSignature: false)
        #expect(parsed.unverifiedSignature && parsed.signedPumpTime == nil)
        #expect(parsed.message is BolusPermissionResponse)
        #expect(throws: ResponseParser.ParseError.signatureInvalid(opcode: 163)) {
            _ = try ResponseParser.parse(frame: frame, characteristic: .control, authenticationKey: key)
        }
        let verified = try ResponseParser.parse(
            frame: try signedFrame(key: key), characteristic: .control, authenticationKey: key,
            requireSignature: false)
        #expect(!verified.unverifiedSignature && verified.signedPumpTime == 1_000)
    }

    /// No key on the link still fails closed, signature required or not.
    @Test func noKeyStillFailsClosedWhenNotRequired() throws {
        let frame = try signedFrame(key: key)
        #expect(throws: ResponseParser.ParseError.signatureKeyUnavailable(opcode: 163)) {
            _ = try ResponseParser.parse(
                frame: frame, characteristic: .control, authenticationKey: [], requireSignature: false)
        }
    }

    /// A signed reply with no trailer still fails closed, signature required or not.
    @Test func noTrailerStillFailsClosedWhenNotRequired() {
        let body: [UInt8] = [163, 3, 6, 0, 7, 0, 0, 0, 0]
        let frame = body + Bytes.calculateCRC16(body)
        #expect(throws: ResponseParser.ParseError.signatureMissing(opcode: 163)) {
            _ = try ResponseParser.parse(
                frame: frame, characteristic: .control, authenticationKey: key, requireSignature: false)
        }
    }

    /// A Mobi's CGM status read is C when the secondary features report dynamic warm-up, else B, never A.
    @Test func mobiCGMStatusFormFollowsTheWarmupBit() {
        let secondary = { (bits: UInt32) in PumpFeaturesV2Response(cargo: [0, 6] + Bytes.toUint32(bits)) }
        #expect(mobiCGMStatusRequest(secondaryFeatures: secondary(0x200)) is CGMStatusCRequest)
        #expect(mobiCGMStatusRequest(secondaryFeatures: secondary(0)) is CgmStatusV2Request)
        #expect(mobiCGMStatusRequest(secondaryFeatures: nil) is CgmStatusV2Request)
        // A reply about another set says nothing about warm-up.
        let main = PumpFeaturesV2Response(cargo: [0, 0] + Bytes.toUint32(0x200))
        #expect(mobiCGMStatusRequest(secondaryFeatures: main) is CgmStatusV2Request)
    }
}
