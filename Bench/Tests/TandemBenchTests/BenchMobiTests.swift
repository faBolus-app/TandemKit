import Foundation
import TandemLink
import TandemMessages
import Testing

@testable import TandemBench

/// The harness against a Mobi: the link it builds, how a pump is picked and identified, what it prints, and
/// the holds on its suspend and resume.
@Suite struct BenchMobiTests {
    /// The bench turns the Mobi on for itself; the library's own default stays the t:slim alone.
    @Test func theBenchLinkConnectsToBothModelsAndTheLibraryStillDoesnt() {
        #expect(BenchLinkSetup.configuration().supportedModels == [.tslim, .mobi])
        #expect(LinkConfiguration().supportedModels == [.tslim])
        #expect(BenchLinkSetup.connects(toDiscovered: .tslim))
        #expect(BenchLinkSetup.connects(toDiscovered: .mobi))
        #expect(!BenchLinkSetup.connects(toDiscovered: nil))
    }

    /// The model comes from the link's identification under the bench's configuration: a Mobi with its model
    /// number in the Mobi's API window is taken, one outside it or with a t:slim's number is refused.
    @Test func identificationDecidesTheModel() {
        let config = BenchLinkSetup.configuration()
        func identity(_ name: String?, _ number: UInt32?, _ api: ApiVersion) -> PumpIdentity {
            PumpIdentity(advertisedName: name, apiVersion: api, reportedModelNumber: number)
        }
        let mobi = identity("Tandem Mobi 123", PumpModel.mobi.modelNumber, .mobi_v3_8)
        #expect((try? identify(mobi, stored: nil, config: config).get())?.model == .mobi)
        // No name and no stored model: the reported number names it.
        let unnamed = identity(nil, PumpModel.mobi.modelNumber, .mobi_v3_8)
        #expect((try? identify(unnamed, stored: nil, config: config).get())?.model == .mobi)
        let tslim = identity("tslim X2 456", PumpModel.tslim.modelNumber, .v3_4)
        #expect((try? identify(tslim, stored: nil, config: config).get())?.model == .tslim)

        let oldMobi = identity("Tandem Mobi 123", PumpModel.mobi.modelNumber, .mobi_v3_6)
        #expect(throws: LinkFailure.self) { try identify(oldMobi, stored: nil, config: config).get() }
        let wrongNumber = identity("Tandem Mobi 123", PumpModel.tslim.modelNumber, .mobi_v3_8)
        #expect(throws: LinkFailure.self) { try identify(wrongNumber, stored: nil, config: config).get() }
        // A pairing saved as a t:slim refuses a pump that now advertises a Mobi's name.
        #expect(throws: LinkFailure.self) { try identify(mobi, stored: .tslim, config: config).get() }
    }

    /// The bench build's signed writes: the Mobi's own table (its management writes and Find My Pump), and on
    /// a t:slim only the trait's one extra write, which changes no delivery.
    @Test func theTablesTheHarnessSendsUnder() {
        for write in [SuspendPumpingRequest(), ResumePumpingRequest(), FillCannulaRequest()] as [any Message] {
            let onModel = [PumpModel.mobi, .tslim, nil].map { SupportMatrix.isAllowedSignedWrite(write, on: $0) }
            #expect(onModel == [true, false, false], "\(type(of: write))")
        }
        #expect(SupportMatrix.isAllowedSignedWrite(PlaySoundRequest(), on: .mobi))
        #expect(!SupportMatrix.isAllowedSignedWrite(PlaySoundRequest(), on: .tslim))
        #expect(SupportMatrix.isAllowedSignedWrite(ChangeTimeDateRequest(tandemEpochTime: 1), on: .tslim))
        // 8 shared, 13 management writes, 15 recorded settings writes, 12 untested writes.
        #expect(SupportMatrix.allowedSignedWrites[.mobi]?.count == 48)
    }

    @Test func theAdvertisementIsPrintedByteByByte() {
        let ready = PumpAdvertisement(manufacturerData: [0x9D, 0x05, 0x00, 0x03, 0x12])
        let line = BenchAdvertisement.describe(ready)
        #expect(line.contains("9d05000312"), "\(line)")
        #expect(line.contains("auth byte 0x03"), "\(line)")
        #expect(line.contains("pump type nibble 1, state nibble 2"), "\(line)")
        #expect(line.contains("registered"), "\(line)")
        #expect(line.contains("readyForCode"), "\(line)")
        let pad = BenchAdvertisement.describe(PumpAdvertisement(manufacturerData: [0x9D, 0x05, 0x00, 0x03, 0x11]))
        #expect(pad.contains("onChargingPad"), "\(pad)")
        #expect(BenchAdvertisement.describe(nil) == "no manufacturer data heard")
        #expect(BenchAdvertisement.describe(PumpAdvertisement(manufacturerData: nil)) == "no manufacturer data heard")
        let other = BenchAdvertisement.describe(PumpAdvertisement(manufacturerData: [0x4C, 0x00, 0x02]))
        #expect(other.contains("not Tandem's layout"), "\(other)")
    }

    @Test func aSignedReplySaysWhetherItsHmacVerified() {
        let signed = SuspendPumpingResponse(cargo: [0])
        let verified = LinkReply(characteristic: .control, txId: 1, message: signed, signedPumpTime: 4242)
        #expect(BenchSignature.note(verified)?.contains("verified, stamped pump time 4242") == true)
        let unverified = LinkReply(
            characteristic: .control, txId: 1, message: signed, signedPumpTime: nil, unverifiedSignature: true)
        #expect(BenchSignature.note(unverified)?.contains("NOT verified") == true)
        let read = LinkReply(
            characteristic: .currentStatus, txId: 2, message: InsulinStatusResponse(), signedPumpTime: nil)
        #expect(BenchSignature.note(read) == nil)
    }

    @Test func permissionChangeReasonsAndBasalBits() {
        #expect(BenchPermissionChange.reasonName(0) == "GRANTED")
        #expect(BenchPermissionChange.reasonName(5) == "PUMP_SUSPEND")
        #expect(BenchPermissionChange.reasonName(6) == "INVALID_REQUEST")
        #expect(BenchPermissionChange.reasonName(7).contains("not one of"))
        #expect(BenchPermissionChange.reasonName(-1).contains("not one of"))
        let r = BolusPermissionChangeReasonResponse(cargo: [0x2A, 0x00, 1, 3, 0])
        #expect(BenchPermissionChange.line(r) == "bolus id 42, acked true, reason 3 (TIMEOUT), current holder false")
        #expect(BenchBasalBits.describe(0) == "byte 8 = 0x00, bits set: none")
        #expect(BenchBasalBits.describe(0b101) == "byte 8 = 0x05, bits set: 0, 2")
    }

    static let writes = ["PUMP_BENCH_WRITES": "1"]

    @Test func suspendNeedsAMobiTheWritesFlagNoBolusAndTheSerial() {
        func refusal(
            _ env: [String: String] = Self.writes, typed: String = "123", model: PumpModel? = .mobi,
            active: Bool? = false
        )
            -> String?
        {
            BenchSafetyGate.suspendRefusal(
                environment: env, typed: typed, pumpSerial: 123, model: model, bolusActive: active)
        }
        #expect(refusal() == nil)
        #expect(refusal(model: .tslim)?.contains("Mobi only") == true)
        #expect(refusal(model: nil)?.contains("model") == true)
        #expect(refusal(active: nil) != nil)
        #expect(refusal(active: true)?.contains("bolus is active") == true)
        #expect(refusal([:])?.contains("PUMP_BENCH_WRITES") == true)
        #expect(refusal(typed: "124")?.contains("isn't this pump's") == true)
    }

    @Test func resumeNeedsSalineAsWell() {
        func refusal(_ env: [String: String], model: PumpModel? = .mobi) -> String? {
            BenchSafetyGate.resumeRefusal(environment: env, typed: "123", pumpSerial: 123, model: model)
        }
        let saline = Self.writes.merging(["PUMP_SALINE_ATTESTED": "1"]) { $1 }
        #expect(refusal(saline) == nil)
        #expect(refusal(Self.writes)?.contains("PUMP_SALINE_ATTESTED") == true)
        #expect(refusal(["PUMP_SALINE_ATTESTED": "1"])?.contains("PUMP_BENCH_WRITES") == true)
        #expect(refusal(saline, model: .tslim)?.contains("Mobi only") == true)
    }
}
