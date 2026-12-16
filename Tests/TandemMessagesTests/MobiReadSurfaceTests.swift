import Foundation
import Testing
@testable import TandemMessages

/// What a Mobi's status reads carry, decoded as Tandem's Mobi app decodes them, against the captures of a real
/// Mobi where there are any (pumpX2's, MIT).
@Suite struct MobiReadSurfaceTests {
    private func frame(_ hex: String) throws -> [UInt8] { Array(try Hex.decode(hex).dropFirst(2)) }

    // MARK: PumpStatus (op 110/111)

    /// pumpX2's three captures of a real Mobi's reply (`UnknownMobiOpcode110ResponseTest`): cargo d1c00000
    /// twice and 39c20000, each with the cartridge-installed and ready-for-therapy bits set.
    @Test func pumpStatusCapturesDecode() throws {
        for hex in ["00e36fe304d1c00000a3fc", "00e46fe404d1c00000e234"] {
            let parsed = try ResponseParser.parse(frame: try frame(hex), characteristic: .currentStatus)
            let status = try #require(parsed.message as? PumpStatusResponse)
            #expect(status.bitmask == 0xC0D1)
            #expect(status.isDeliveringTherapy && status.isCartridgeChangeCompleted)
            #expect(status.isDeliveringBolus && status.isDeliveringNormalBolus)
            #expect(!status.canResumeTherapy && !status.canAutoResume && !status.isBolusAllowed)
            #expect(!status.isDeliveringBasal && !status.isFillTubingAllowed && !status.isBasalState)
            #expect(!status.isPrepCartridgeState && !status.isEstimateState)
            #expect(status.isCartridgeInstalled && status.isReadyForTherapy)
        }
        let parsed = try ResponseParser.parse(
            frame: try frame("00fa6ffa0439c200008cc1"), characteristic: .currentStatus)
        let status = try #require(parsed.message as? PumpStatusResponse)
        #expect(status.bitmask == 0xC239)
        #expect(status.isDeliveringTherapy && status.isBolusAllowed && status.isCartridgeChangeCompleted)
        #expect(status.isDeliveringBasal && status.isBasalState)
        #expect(!status.isDeliveringBolus && !status.isDeliveringNormalBolus)
        #expect(status.isCartridgeInstalled && status.isReadyForTherapy && !status.isEstimateState)
    }

    /// Bits 11 and 12 aren't read, as in Tandem's app; each other bit sets one flag, and a short cargo none.
    @Test func eachPumpStatusBitIsOneFlag() {
        let flags: [(UInt32, KeyPath<PumpStatusResponse, Bool>)] = [
            (0, \.isDeliveringTherapy), (1, \.canResumeTherapy), (2, \.canAutoResume), (3, \.isBolusAllowed),
            (4, \.isCartridgeChangeCompleted), (5, \.isDeliveringBasal), (6, \.isDeliveringBolus),
            (7, \.isDeliveringNormalBolus), (8, \.isFillTubingAllowed), (9, \.isBasalState),
            (10, \.isPrepCartridgeState), (13, \.isEstimateState), (14, \.isCartridgeInstalled),
            (15, \.isReadyForTherapy)
        ]
        for (bit, flag) in flags {
            let status = PumpStatusResponse(cargo: Bytes.toUint32(1 << bit))
            #expect(status[keyPath: flag], "bit \(bit)")
            #expect(flags.filter { status[keyPath: $0.1] }.count == 1, "bit \(bit)")
        }
        let unread = PumpStatusResponse(cargo: Bytes.toUint32(1 << 11 | 1 << 12))
        #expect(flags.allSatisfy { !unread[keyPath: $0.1] })
        #expect(!PumpStatusResponse(cargo: [0xFF]).isReadyForTherapy)
        #expect(PumpStatusRequest.props.opCode == 110 && PumpStatusRequest.props.supportedDevices == [.mobi])
    }

    // MARK: TempRateStatus (op 30/31)

    @Test func tempRateStatusCarriesThePercent() {
        let cargo: [UInt8] = [1, 7, 0, 150] + Bytes.toUint32(100) + Bytes.toUint32(200) + Bytes.toUint32(1800)
        let status = TempRateStatusResponse(cargo: cargo)
        #expect(status.active && status.tempRateId == 7 && status.percentage == 150)
        #expect(status.startTimeRaw == 100 && status.secondsSincePumpReset == 200 && status.durationSeconds == 1800)
        // Unsigned: a percent above 127 isn't negative.
        #expect(TempRateStatusResponse(cargo: [1, 0, 0, 250] + [UInt8](repeating: 0, count: 12)).percentage == 250)
    }

    // MARK: Snooze settings (op 116/117 on a Mobi)

    @Test func snoozeSettingsDecodeAsTandemsMobiAppDoes() {
        let on = SnoozeSettingsResponse(cargo: [1, 30])
        #expect(on.enabled && on.minutes == 30)
        let off = SnoozeSettingsResponse(cargo: [0, 0])
        #expect(!off.enabled && off.minutes == 0)
        #expect(SnoozeSettingsResponse(cargo: [1]).minutes == 0)
    }

    /// The parser has op 117 as pumpX2's G7 code; a reply to the snooze read becomes the snooze settings,
    /// and the request itself is the same op 116 status read, sent only to a Mobi.
    @Test func theSnoozeReadTurnsItsReplyIntoTheSnoozeSettings() throws {
        let parsed = try ResponseParser.parse(
            frame: [117, 3, 2, 1, 10] + Bytes.calculateCRC16([117, 3, 2, 1, 10]), characteristic: .currentStatus)
        #expect(parsed.message is GetSavedG7PairingCodeResponse)
        let own = try #require(SnoozeSettingsRequest.ownReply(from: parsed.message) as? SnoozeSettingsResponse)
        #expect(own.enabled && own.minutes == 10)
        #expect(SnoozeSettingsRequest.props.opCode == GetSavedG7PairingCodeRequest.props.opCode)
        #expect(SnoozeSettingsRequest.props.characteristic == .currentStatus)
        #expect(SnoozeSettingsRequest.props.supportedDevices == [.mobi])
        #expect(SnoozeSettingsRequest().cargo.isEmpty)
    }
}

/// The same reads against the oracle.
@Suite(.enabled(if: OracleRunner.isAvailable))
struct MobiReadSurfaceOracleTests {
    /// pumpX2 builds op 116 as `GetSavedG7PairingCodeRequest`; the Mobi's snooze read is the same bytes.
    @Test func theSnoozeReadIsOp116sBytes() throws {
        let oracle = try OracleRunner.encodePackets(txId: 12, messageName: "GetSavedG7PairingCodeRequest")
        let swift = try Packetize.packetize(SnoozeSettingsRequest(), txId: 12).map { Hex.encode($0.build()) }
        #expect(swift == oracle)
        let status = try OracleRunner.encodePackets(txId: 13, messageName: "UnknownMobiOpcode110Request")
        #expect(try Packetize.packetize(PumpStatusRequest(), txId: 13).map { Hex.encode($0.build()) } == status)
    }

    /// pumpX2 has no field constructor for TempRateStatus, so it decodes a reply built here, and prints each
    /// field; ours match.
    @Test func tempRateStatusDecodesTheSameInTheOracle() throws {
        let cargo: [UInt8] = [1, 7, 0, 150] + Bytes.toUint32(100) + Bytes.toUint32(200) + Bytes.toUint32(1800)
        let body: [UInt8] = [31, 5, UInt8(cargo.count)] + cargo
        let decoded = try OracleRunner.parseFrame(packets: [Hex.encode([0, 5] + body + Bytes.calculateCRC16(body))])
        let ours = TempRateStatusResponse(cargo: cargo)
        #expect(decoded.hasPrefix("TempRateStatusResponse["), "\(decoded)")
        #expect(decoded.contains("percentage=\(ours.percentage)"), "\(decoded)")
        #expect(decoded.contains("tempRateId=\(ours.tempRateId)"), "\(decoded)")
        #expect(decoded.contains("duration=\(ours.durationSeconds)"), "\(decoded)")
        #expect(decoded.contains("startTimeRaw=\(ours.startTimeRaw)"), "\(decoded)")
        #expect(decoded.contains("secondsSincePumpReset=\(ours.secondsSincePumpReset)"), "\(decoded)")
    }
}
