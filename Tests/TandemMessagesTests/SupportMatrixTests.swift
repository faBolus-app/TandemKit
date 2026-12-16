import Foundation
import Testing
@testable import TandemMessages

@Suite struct SupportMatrixTests {
    private let p1Unit = PumpUnit(serialNumber: 1693, armSoftwareVersion: 1, mspSoftwareVersion: 1)
    private let p2Unit = PumpUnit(serialNumber: 2000, armSoftwareVersion: 7, mspSoftwareVersion: 7)
    private let p2API = ApiVersion(major: 4, minor: 0)

    @Test func onlyEightSignedWritesAreAllowedOnEachModel() {
        for model in PumpModel.allCases {
            let allowed = SupportMatrix.allowedSignedWrites[model] ?? []
            #expect(allowed.count == 8, "\(model)")
            #expect(SupportMatrix.isAllowedSignedWrite(InitiateBolusRequest(), on: model))
            #expect(
                SupportMatrix.isAllowedSignedWrite(
                    DismissNotificationRequest(kind: .alert, notificationId: 1), on: model))
            #expect(SupportMatrix.isAllowedSignedWrite(BolusPermissionReleaseRequest(bolusID: 1), on: model))
            #expect(!SupportMatrix.isAllowedSignedWrite(ChangeTimeDateRequest(tandemEpochTime: 0), on: model))
            // UserInteraction is allowed, as t:connect sends it; the bench's extra write exists only under the
            // BenchWrites trait, which this build lacks.
            #expect(SupportMatrix.isAllowedSignedWrite(UserInteractionRequest(), on: model))
            // Unsigned: not the allowlist's business.
            #expect(SupportMatrix.isAllowedSignedWrite(PumpVersionRequest(), on: model))
            for key in allowed {
                #expect(key.characteristic == .control)
            }
        }
    }

    /// Turning the Mobi on sends no signed write the t:slim doesn't: its table is the t:slim's, so every
    /// one of its writes has the t:slim's byte-exact oracle test.
    @Test func theMobiAllowsNoSignedWriteTheTslimDoesnt() {
        #expect(SupportMatrix.allowedSignedWrites[.mobi] == SupportMatrix.allowedSignedWrites[.tslim])
    }

    /// A pump whose model isn't known yet gets only the writes every model allows; a write no model allows
    /// is refused before the model is known.
    @Test func anUnknownModelGetsOnlyWritesEveryModelAllows() {
        #expect(SupportMatrix.isAllowedSignedWrite(CancelBolusRequest(bolusId: 1), on: nil))
        #expect(!SupportMatrix.isAllowedSignedWrite(SetTempRateRequest(), on: nil))
        #expect(!SupportMatrix.isAllowedSignedWrite(SetTempRateRequest(), onAnyOf: PumpModel.allCases))
        #expect(SupportMatrix.isAllowedSignedWrite(InitiateBolusRequest(), onAnyOf: [.mobi]))
    }

    /// A class-level rejection makes a read suspected, never unsupported, and still probe-able.
    @Test func classRejectionIsSuspectedNotUnsupported() {
        let m = SupportMatrix()
        let e = m.entry(for: LoadStatusRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5)
        #expect(e.status == .untested && e.suspected)
        #expect(e.evidence.contains { $0.note.contains("T-1") })
        #expect(m.mayProbe(LoadStatusRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5))
    }

    /// HistoryLog (op-60) is never pre-marked unsupported or suspected: it works on P1, and settling a
    /// bolus from history depends on it.
    @Test func historyLogIsNeverPreMarked() {
        let m = SupportMatrix()
        for api in [ApiVersion.v2_5, p2API, ApiVersion.v3_4] {
            let e = m.entry(for: HistoryLogRequest(), unit: nil, model: .tslim, apiVersion: api)
            #expect(e.status != .unsupported && !e.suspected, "API \(api)")
        }
        #expect(m.entry(for: HistoryLogRequest(), unit: nil, model: .tslim, apiVersion: .v2_5).status == .supported)
    }

    /// The profile reads are never pre-marked suspected: the sweep's op-77 came from empty cargo, and the
    /// official apps send both to every t:slim. They go as ordinary untested reads, not one-a-connection probes.
    @Test func profileReadsAreNeverPreMarked() {
        let m = SupportMatrix()
        let reads: [any Message] = [IDPSettingsRequest(idpId: 0), IDPSegmentRequest(idpId: 0, segmentIndex: 0)]
        for api in [ApiVersion.v2_5, p2API, ApiVersion.v3_4] {
            for read in reads {
                let e = m.entry(for: read, unit: nil, model: .tslim, apiVersion: api)
                #expect(e.status == .untested && !e.suspected, "\(type(of: read)) API \(api)")
            }
        }
    }

    @Test func noClassEvidenceIsUntested() {
        let e = SupportMatrix().entry(for: LoadStatusRequest(), unit: nil, model: .tslim, apiVersion: .v3_4)
        #expect(e.status == .untested && !e.suspected && e.evidence.isEmpty)
    }

    /// Class evidence is per API version: P1's results say nothing about P2.
    @Test func classEvidenceIsScopedToItsApiVersion() {
        let m = SupportMatrix()
        #expect(
            m.entry(for: LastBolusStatusV2Request(), unit: nil, model: .tslim, apiVersion: .v2_5).status == .supported)
        let p2 = m.entry(for: LastBolusStatusV2Request(), unit: nil, model: .tslim, apiVersion: p2API)
        #expect(p2.status == .untested && p2.suspected)
    }

    /// Only a recorded result for the unit makes a read unsupported, and only for that unit and firmware.
    @Test func unitEvidenceDecidesAndStaysWithTheUnit() {
        var m = SupportMatrix()
        m.record(.unsupported, for: MessageKey(LoadStatusRequest.self), on: p1Unit, note: "op-77 BAD_OPCODE")
        #expect(
            m.entry(for: LoadStatusRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5).status == .unsupported)
        #expect(!m.mayProbe(LoadStatusRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5))
        // Same serial on new firmware starts over.
        let updated = PumpUnit(serialNumber: 1693, armSoftwareVersion: 2, mspSoftwareVersion: 1)
        #expect(m.entry(for: LoadStatusRequest(), unit: updated, model: .tslim, apiVersion: .v2_5).status == .untested)
        // The latest observation wins.
        m.record(.supported, for: MessageKey(LoadStatusRequest.self), on: p1Unit, note: "answered")
        let e = m.entry(for: LoadStatusRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5)
        #expect(e.status == .supported)
        #expect(e.evidence.first?.note == "answered")
    }

    @Test func onlyTheLatestObservationsAreKept() {
        var m = SupportMatrix()
        let key = MessageKey(PumpVersionRequest.self)
        for i in 0..<20 { m.record(.supported, for: key, on: p1Unit, note: "answer \(i)") }
        let kept = m.recorded[p1Unit]?[key] ?? []
        #expect(kept.count == SupportMatrix.observationsKept)
        #expect(kept.last?.note == "answer 19")
    }

    /// Signed writes and non-reads are never probed.
    @Test func signedWritesAreNeverProbed() {
        let m = SupportMatrix()
        #expect(
            !m.mayProbe(
                DismissNotificationRequest(kind: .alert, notificationId: 1), unit: p1Unit, model: .tslim,
                apiVersion: .v2_5))
        #expect(!m.mayProbe(PlaySoundRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5))
    }

    /// Supported reads need no probe.
    @Test func supportedReadIsNotProbed() {
        #expect(!SupportMatrix().mayProbe(PumpVersionRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5))
    }

    /// The allowed writes carry their evidence on a t:slim X2: DismissNotification on P1 and
    /// BolusPermissionRelease on any pump are untested, not suspected.
    @Test func allowedWritesCarryTheirEvidence() {
        let m = SupportMatrix()
        #expect(
            m.entry(for: CancelBolusRequest(bolusId: 1), unit: nil, model: .tslim, apiVersion: .v2_5).status
                == .supported)
        #expect(m.entry(for: InitiateBolusRequest(), unit: nil, model: .tslim, apiVersion: p2API).status == .supported)
        let dismissOnP1 = m.entry(
            for: DismissNotificationRequest(kind: .alert, notificationId: 1), unit: nil, model: .tslim,
            apiVersion: .v2_5)
        #expect(dismissOnP1.status == .untested && !dismissOnP1.suspected)
        for api in [ApiVersion.v2_5, p2API] {
            let release = m.entry(
                for: BolusPermissionReleaseRequest(bolusID: 1), unit: nil, model: .tslim, apiVersion: api)
            #expect(release.status == .untested && !release.suspected)
        }
    }

    /// No command has both an answer and a rejection at the same scope: the compiled-in evidence
    /// must not contradict itself.
    @Test func classEvidenceDoesNotContradictItself() {
        for (key, evidence) in SupportMatrix.classEvidence {
            for scope in Set(evidence.map(\.scope)) {
                let results = Set(evidence.filter { $0.scope == scope }.map(\.result))
                #expect(results.count == 1, "\(key) at \(scope): \(results)")
            }
        }
    }

    /// Class evidence is per model: a t:slim's doesn't reach a Mobi at the same API version, and a pump
    /// whose model isn't known gets none.
    @Test func classEvidenceIsScopedToItsModel() {
        let m = SupportMatrix()
        let api = ApiVersion(major: 4, minor: 0)
        for model in [PumpModel.mobi, nil] {
            let e = m.entry(for: LastBolusStatusV2Request(), unit: nil, model: model, apiVersion: api)
            #expect(e.status == .untested && !e.suspected && e.evidence.isEmpty)
        }
        // A Mobi record isn't t:slim evidence either.
        let tslim = m.entry(for: SetTempRateRequest(), unit: nil, model: .tslim, apiVersion: .v2_5)
        #expect(tslim.suspected && !tslim.evidence.contains { $0.scope == .model(.mobi) })
    }

    /// A Mobi's class evidence comes from records of real Mobis, at any of their API versions, and never
    /// marks a command suspected: no Mobi op-77 is on record.
    @Test func mobiEvidenceIsFromRecordsAtAnyApiVersion() {
        let m = SupportMatrix()
        for api in [ApiVersion.mobi_v3_5, .mobi_v3_8, .mobi_v3_11, nil] {
            for read in [any Message.Type]([
                InitiateBolusRequest.self, CancelBolusRequest.self, PumpVersionBRequest.self
            ]) {
                let e = m.entry(
                    for: MessageKey(characteristic: read.props.characteristic, opCode: read.props.opCode), unit: nil,
                    model: .mobi, apiVersion: api)
                #expect(e.status == .supported, "\(read) at \(String(describing: api))")
                #expect(e.evidence.allSatisfy { $0.source == .record && $0.scope == .model(.mobi) })
            }
        }
        for (key, evidence) in SupportMatrix.classEvidence {
            let mobi = evidence.filter { $0.scope == .model(.mobi) }
            #expect(mobi.allSatisfy { $0.result == .supported && $0.source == .record }, "\(key)")
        }
        // Nothing a Mobi isn't on record answering: RemoteCarbEntry has no Mobi record at all.
        let carbs = m.entry(for: RemoteCarbEntryRequest(), unit: nil, model: .mobi, apiVersion: .mobi_v3_8)
        #expect(carbs.status == .untested && carbs.evidence.isEmpty)
    }

    /// The matrix round-trips through Codable, so the app can persist it with the pairing.
    @Test func matrixRoundTripsThroughCodable() throws {
        var m = SupportMatrix()
        m.record(
            .unsupported, for: MessageKey(LoadStatusRequest.self), on: p2Unit, note: "op-77",
            at: Date(timeIntervalSince1970: 1))
        let data = try JSONEncoder().encode(m)
        #expect(try JSONDecoder().decode(SupportMatrix.self, from: data) == m)
    }

    @Test func pumpUnitComesFromPumpVersion() {
        var cargo = [UInt8](repeating: 0, count: 48)
        cargo[0] = 9  // armSwVer
        cargo[4] = 8  // mspSwVer
        cargo[16] = 7  // serialNum
        let unit = PumpUnit(PumpVersionResponse(cargo: cargo))
        #expect(unit == PumpUnit(serialNumber: 7, armSoftwareVersion: 9, mspSoftwareVersion: 8))
    }

    /// An undefined-code error followed by a drop is a strike: one leaves the command suspected and
    /// probe-able, two in a row make it unsupported, and an answer in between starts the count over.
    @Test func twoDropStrikesMakeACommandUnsupported() {
        var m = SupportMatrix()
        let key = MessageKey(CurrentBatteryV2Request.self)
        let entry = { (m: SupportMatrix) in
            m.entry(for: key, unit: p2Unit, model: .tslim, apiVersion: p2API)
        }
        m.record(.droppedAfterError, for: key, on: p2Unit, note: "strike 1")
        #expect(entry(m).status == .untested && entry(m).suspected)
        m.record(.supported, for: key, on: p2Unit, note: "answered")
        m.record(.droppedAfterError, for: key, on: p2Unit, note: "strike 1 again")
        #expect(entry(m).status == .untested)
        m.record(.droppedAfterError, for: key, on: p2Unit, note: "strike 2")
        #expect(entry(m).status == .unsupported)
    }

    /// Forgetting a unit's evidence makes the command a probe again; class evidence stays.
    @Test func forgetReturnsACommandToProbing() {
        var m = SupportMatrix()
        let key = MessageKey(LoadStatusRequest.self)
        m.record(.unsupported, for: key, on: p1Unit, note: "op-77 BAD_OPCODE")
        m.forget(key, on: p1Unit)
        let e = m.entry(for: LoadStatusRequest(), unit: p1Unit, model: .tslim, apiVersion: .v2_5)
        #expect(e.status == .untested && e.suspected)
        #expect(m.recorded.isEmpty)
    }
}
