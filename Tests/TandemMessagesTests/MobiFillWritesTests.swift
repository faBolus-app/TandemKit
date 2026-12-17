import Foundation
import Testing
@testable import TandemMessages

/// The writes Tandem's Mobi app sends in its cartridge and tubing-fill flow beyond the management writes:
/// PrimeTubingSuspend, and the acknowledgements of the prime-limit and incomplete-fill-tubing alerts.
@Suite struct MobiFillWritesTests {
    /// PrimeTubingSuspend: empty cargo, signed, a Mobi-only untested write that needs a `.delivery` grant.
    @Test func primeTubingSuspendIsAnUntestedDeliveryWriteForAMobi() {
        let suspend = PrimeTubingSuspendRequest()
        #expect(suspend.cargo.isEmpty && PrimeTubingSuspendRequest.props.opCode == 0xEE)
        #expect(suspend.signed && suspend.operationRisk == .delivery)
        #expect(SupportMatrix.isAllowedSignedWrite(suspend, on: .mobi))
        #expect(!SupportMatrix.isAllowedSignedWrite(suspend, on: .tslim))
        #expect(!SupportMatrix.isAllowedSignedWrite(suspend, on: nil))
        let entry = SupportMatrix().entry(for: suspend, unit: nil, model: .mobi, apiVersion: .mobi_v3_8)
        #expect(entry.status == .untested)
    }

    /// The prime-limit pause: alert kind 1, id 49 (`31 00 00 00 01 00`); the incomplete fill: id 14.
    @Test func theFillAlertAcknowledgementsAreAlertDismissals() {
        let primeLimit = DismissNotificationRequest.acknowledgingPrimeLimit()
        #expect(primeLimit.cargo == [0x31, 0, 0, 0, 1, 0])
        #expect(primeLimit.kind == .alert && primeLimit.notificationId == 49)
        let incomplete = DismissNotificationRequest.acknowledgingIncompleteTubing()
        #expect(incomplete.cargo == [0x0E, 0, 0, 0, 1, 0])
        #expect(incomplete.kind == .alert && incomplete.notificationId == 14)
        for ack in [primeLimit, incomplete] {
            #expect(ack.operationRisk == .benign)
            #expect(SupportMatrix.isAllowedSignedWrite(ack, on: .mobi))
            #expect(!SupportMatrix.isMalfunctionAcknowledgement(ack))
        }
    }

    /// LoadStatus says when Tandem's app sends PrimeTubingSuspend: a tubing fill under way and not suspended.
    @Test func loadStatusSaysWhenToSuspendTheFill() {
        for status in [0, 1, 2, 3, 6] {
            #expect(LoadStatusResponse(cargo: [1, 2, UInt8(status)]).needsPrimeTubingSuspend, "status \(status)")
        }
        #expect(!LoadStatusResponse(cargo: [1, 2, 4]).needsPrimeTubingSuspend, "already suspended")
        for state in [0, 1, 3, 4, 5] {
            #expect(!LoadStatusResponse(cargo: [1, UInt8(state), 1]).needsPrimeTubingSuspend, "state \(state)")
        }
        #expect(!LoadStatusResponse(cargo: [1, 2]).needsPrimeTubingSuspend, "short")
    }

    /// The AlertStatus bits that say which to acknowledge.
    @Test func alertStatusNamesTheFillAlerts() {
        let both = AlertStatusResponse(cargo: Bytes.toUint64(1 << 49 | 1 << 14))
        #expect(both.isPrimeLimit && both.isIncompleteTubing)
        let neither = AlertStatusResponse(cargo: Bytes.toUint64(1 << 13 | 1 << 15 | 1 << 48 | 1 << 50))
        #expect(!neither.isPrimeLimit && !neither.isIncompleteTubing)
        #expect(both.notifications.contains { $0.id == 49 && $0.title == "Release the pump button" })
        #expect(both.notifications.contains { $0.id == 14 })
    }
}

/// The same bytes against the oracle.
@Suite(.enabled(if: OracleRunner.isAvailable))
struct MobiFillWritesOracleTests {
    private func swiftSigned(_ message: some Message, txId: UInt8) throws -> [String] {
        try Packetize.packetize(
            message, authenticationKey: Array(OracleRunner.testPairingCode.utf8), txId: txId,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset, actionsAffectingInsulinDeliveryEnabled: false
        ).map { Hex.encode($0.build()) }
    }

    private func oracleSigned(_ name: String, txId: UInt8, json: String) throws -> [String] {
        try OracleRunner.encode(
            txId: txId, messageName: name, json: json, pairingCode: OracleRunner.testPairingCode,
            pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset
        ).packets
    }

    @Test func primeTubingSuspendMatchesTheOracle() throws {
        #expect(
            try swiftSigned(PrimeTubingSuspendRequest(), txId: 49)
                == oracleSigned("PrimeTubingSuspendRequest", txId: 49, json: "{}"))
    }

    @Test func theFillAlertAcknowledgementsMatchTheOracle() throws {
        for ack in [DismissNotificationRequest.acknowledgingPrimeLimit(), .acknowledgingIncompleteTubing()] {
            let oracle = try oracleSigned(
                "DismissNotificationRequest", txId: 50, json: "[\"\(Hex.encode(ack.cargo))\"]")
            #expect(try swiftSigned(ack, txId: 50) == oracle, "\(ack.notificationId)")
        }
    }
}
