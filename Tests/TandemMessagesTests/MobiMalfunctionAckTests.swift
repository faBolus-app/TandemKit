import Foundation
import Testing
@testable import TandemMessages

/// A Mobi's malfunction acknowledgement: DismissNotification with kind 4, as Tandem's Mobi app builds it
/// (`AcknowledgeAAMRequestCargo`, readable Java), for the malfunction HighestAAM names.
@Suite struct MobiMalfunctionAckTests {
    private func frame(_ hex: String) throws -> [UInt8] { Array(try Hex.decode(hex).dropFirst(2)) }

    /// MOTOR, bit 9: `09 00 00 00 04 00`.
    @Test func theCargoIsTheIdKindFourAndNoExtraAction() throws {
        let ack = try #require(DismissNotificationRequest(malfunctionId: 9))
        #expect(ack.cargo == [9, 0, 0, 0, 4, 0])
        #expect(ack.kind == .malfunction && ack.notificationId == 9)
        #expect(DismissNotificationRequest(malfunctionId: 0)?.cargo == [0, 0, 0, 0, 4, 0])
        #expect(DismissNotificationRequest(malfunctionId: 25)?.cargo == [25, 0, 0, 0, 4, 0])
        #expect(DismissNotificationRequest(malfunctionId: 26) == nil)
        #expect(DismissNotificationRequest(malfunctionId: -1) == nil)
        #expect(ack.operationRisk == .benign)
    }

    /// Kinds 0 to 3 build and parse as before; kind 4 now parses as a malfunction.
    @Test func everyKindRoundTrips() {
        for kind in [NotificationKind.reminder, .alert, .alarm, .cgmAlert, .malfunction] {
            let built = DismissNotificationRequest(kind: kind, notificationId: 7)!
            #expect(built.cargo == [7, 0, 0, 0, UInt8(kind.rawValue), 0])
            var parsed = DismissNotificationRequest()
            parsed.parse(built.cargo)
            #expect(parsed.kind == kind && parsed.notificationId == 7)
        }
        #expect(NotificationKind(rawValue: 4) == .malfunction)
        #expect(NotificationKind(rawValue: 5) == nil)
    }

    /// pumpX2's HighestAAM captures: a malfunction (type 4, aamId 12, a stuck vibrator motor) names one to
    /// acknowledge; an alarm (type 2) names none.
    @Test func highestAamNamesTheMalfunctionToAcknowledge() throws {
        let motor = try ResponseParser.parse(
            frame: try frame("000779070b0c0000007120000004ffffd6a6"), characteristic: .currentStatus)
        let malfunction = try #require(motor.message as? HighestAamResponse)
        #expect(malfunction.aamId == 12 && malfunction.faultId == 0x2071 && malfunction.aamTypeRaw == 4)
        #expect(malfunction.priority == 0xFF && malfunction.ranking == 0xFF)
        #expect(malfunction.malfunctionToAcknowledge == 12)
        #expect(DismissNotificationRequest(acknowledging: malfunction)?.cargo == [12, 0, 0, 0, 4, 0])

        for hex in ["001079100b030000002620000002ffff2ab0", "005979590b120000007720000002030a5792"] {
            let parsed = try ResponseParser.parse(frame: try frame(hex), characteristic: .currentStatus)
            let alarm = try #require(parsed.message as? HighestAamResponse)
            #expect(alarm.aamTypeRaw == 2)
            #expect(alarm.malfunctionToAcknowledge == nil, "an alarm's id is never sent as a malfunction's")
            #expect(DismissNotificationRequest(acknowledging: alarm) == nil)
        }
    }

    /// Ten bytes (pumpX2 takes them) decode with no ranking; a shorter reply, a malfunction id of 26 or more,
    /// or another type names nothing to acknowledge.
    @Test func highestAamFailsClosed() {
        let ten = HighestAamResponse(cargo: [3, 0, 0, 0, 0x71, 0x20, 0, 0, 4, 1])
        #expect(ten.aamId == 3 && ten.priority == 1 && ten.ranking == nil && ten.malfunctionToAcknowledge == 3)
        #expect(HighestAamResponse(cargo: [3, 0, 0, 0, 0x71, 0x20, 0, 0, 4]).malfunctionToAcknowledge == nil)
        #expect(HighestAamResponse(cargo: []).malfunctionToAcknowledge == nil)
        #expect(HighestAamResponse(cargo: [26, 0, 0, 0, 0, 0, 0, 0, 4, 0, 0]).malfunctionToAcknowledge == nil)
        #expect(HighestAamResponse(cargo: [3, 0, 0, 0, 0, 0, 0, 0, 5, 0, 0]).malfunctionToAcknowledge == nil)
    }

    /// A malfunction acknowledgement goes to a Mobi only; the other kinds keep going to both pumps.
    @Test func onlyAMobiGetsAMalfunctionAcknowledgement() throws {
        let ack = try #require(DismissNotificationRequest(malfunctionId: 9))
        #expect(SupportMatrix.isAllowedSignedWrite(ack, on: .mobi))
        #expect(!SupportMatrix.isAllowedSignedWrite(ack, on: .tslim))
        #expect(!SupportMatrix.isAllowedSignedWrite(ack, on: nil))
        #expect(SupportMatrix.isAllowedSignedWrite(ack, onAnyOf: PumpModel.allCases))
        for kind in [NotificationKind.reminder, .alert, .alarm, .cgmAlert] {
            let dismiss = DismissNotificationRequest(kind: kind, notificationId: 9)!
            #expect(
                SupportMatrix.isAllowedSignedWrite(dismiss, on: .tslim)
                    && SupportMatrix.isAllowedSignedWrite(dismiss, on: nil))
        }
    }
}

/// The bytes against the oracle: pumpX2's DismissNotificationRequest names kinds 0 to 3 only, but its raw
/// constructor builds kind 4 from the cargo, signed and framed.
@Suite(.enabled(if: OracleRunner.isAvailable))
struct MobiMalfunctionAckOracleTests {
    @Test(arguments: [0, 9, 25])
    func theMalfunctionAcknowledgementMatchesTheOracle(id: Int) throws {
        let ack = try #require(DismissNotificationRequest(malfunctionId: id))
        let oracle = try OracleRunner.encode(
            txId: 48, messageName: "DismissNotificationRequest", json: "[\"\(Hex.encode(ack.cargo))\"]",
            pairingCode: OracleRunner.testPairingCode, pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset
        ).packets
        let swift = try Packetize.packetize(
            ack, authenticationKey: Array(OracleRunner.testPairingCode.utf8), txId: 48,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset, actionsAffectingInsulinDeliveryEnabled: false
        ).map { Hex.encode($0.build()) }
        #expect(swift == oracle, "id \(id): swift=\(swift) oracle=\(oracle)")
    }
}
