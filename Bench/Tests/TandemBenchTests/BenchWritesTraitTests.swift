import Foundation
import TandemMessages
import Testing

@testable import TandemBench

/// The bench package builds TandemKit with the `BenchWrites` trait; these hold only in that build.
/// TandemKit's own tests check the default build, where the write is refused.
@Suite struct BenchWritesTraitTests {
    @Test func theBenchBuildAllowsItsExtraWrite() {
        for model in PumpModel.allCases {
            #expect(SupportMatrix.isAllowedSignedWrite(ChangeTimeDateRequest(tandemEpochTime: 1), on: model))
            // UserInteraction is now on the app's own list, so every build allows it.
            #expect(SupportMatrix.isAllowedSignedWrite(UserInteractionRequest(), on: model))
        }
        #expect(SupportMatrix.benchSignedWrites.count == 1)
    }

    /// Nothing else is widened: every other signed write outside a model's own table stays refused, and the
    /// bench's extra write is in no t:slim table (a Mobi's own table has it).
    @Test func everyOtherSignedWriteStaysRefused() {
        let others: [any Message] = [
            AdditionalBolusRequest(), FactoryResetRequest(), FactoryResetBRequest(), ActivateShelfModeRequest()
        ]
        func allowed(_ message: some Message) -> Bool {
            SupportMatrix.isAllowedSignedWrite(message, onAnyOf: PumpModel.allCases)
        }
        for message in others where message.signed {
            let ok = allowed(message)
            #expect(!ok, "\(type(of: message))")
        }
        // The Mobi's delivery and settings writes stay off the t:slim in the bench build too.
        #expect(!SupportMatrix.isAllowedSignedWrite(SuspendPumpingRequest(), on: .tslim))
        #expect(!SupportMatrix.isAllowedSignedWrite(SetTempRateRequest(), on: .tslim))
        #expect(!SupportMatrix.isAllowedSignedWrite(SetModesRequest(), on: .tslim))
        #expect(!SupportMatrix.isAllowedSignedWrite(SetMaxBolusLimitRequest(), on: .tslim))
        #expect(!SupportMatrix.isAllowedSignedWrite(PlaySoundRequest(), on: .tslim))
        for key in SupportMatrix.benchSignedWrites {
            #expect(SupportMatrix.allowedSignedWrites[.tslim]?.contains(key) != true)
        }
    }
}

@Suite struct BenchBolusTests {
    /// A dose is 0.05 to 1 U in 0.05 U steps; anything else is refused before a request is built.
    @Test func aDoseIsAWholeStepUpToOneUnit() throws {
        #expect(BenchBolusKind.milliunits(forUnits: 0.05) == 50)
        #expect(BenchBolusKind.milliunits(forUnits: 0.35) == 350)
        #expect(BenchBolusKind.milliunits(forUnits: 1) == 1000)
        for bad in [0, 0.04, 0.07, 1.05, 2, -1, .nan, .infinity] {
            #expect(BenchBolusKind.milliunits(forUnits: bad) == nil)
        }
        #expect(throws: BenchDoseOutOfRange(milliunits: 1050)) {
            try BenchBolusKind.units.request(bolusId: 1, carbs: 0, bg: 0, milliunits: 1050)
        }
        #expect(throws: BenchDoseOutOfRange(milliunits: 0)) {
            try BenchBolusKind.units.request(bolusId: 1, carbs: 0, bg: 0, milliunits: 0)
        }
    }

    /// Only a bolus stopped as it starts may be more than 0.05 U: a cancel, or one the bench stops after a drop.
    /// The extended bolus is 0.05 U now, always.
    @Test func onlyAStoppedBolusIsLarger() {
        for kind in BenchBolusKind.allCases {
            #expect(kind.allows(milliunits: 50, stoppedAfterDrop: false))
            #expect(kind.allows(milliunits: 1000, stoppedAfterDrop: false) == (kind == .cancel))
            #expect(kind.allows(milliunits: 1000, stoppedAfterDrop: true) == (kind != .extended))
            #expect(kind.allows(milliunits: 100, stoppedAfterDrop: false) == (kind == .cancel))
        }
    }

    /// A larger dose keeps each kind's layout, with the whole dose as food or correction.
    @Test func aLargerDoseKeepsTheLayout() throws {
        let units = try BenchBolusKind.units.request(bolusId: 3, carbs: 0, bg: 0, milliunits: 500)
        #expect(units.cargo == InitiateBolusRequest(totalVolume: 500, bolusID: 3, bolusTypeBitmask: 8).cargo)
        let carb = try BenchBolusKind.carb.request(bolusId: 3, carbs: 20, bg: 120, milliunits: 300)
        #expect(carb.totalVolume == 300 && carb.foodVolume == 300 && carb.correctionVolume == 0)
        let correction = try BenchBolusKind.correction.request(bolusId: 3, carbs: 0, bg: 450, milliunits: 500)
        #expect(correction.totalVolume == 500 && correction.correctionVolume == 500 && correction.bolusBG == 450)
    }

    /// Units-only is byte for byte the layout of pumpX2's 1 U override capture, at 0.05 U.
    @Test func unitsOnlyIsTheCapturedOverrideForm() throws {
        let r = try BenchBolusKind.units.request(bolusId: 10650, carbs: 9, bg: 140)
        let captured = InitiateBolusRequest(totalVolume: 50, bolusID: 10650, bolusTypeBitmask: 8)
        #expect(r.cargo == captured.cargo)
        #expect(r.foodVolume == 0 && r.correctionVolume == 0 && r.bolusCarbs == 0 && r.bolusBG == 0)
        #expect(
            try BenchBolusKind.cancel.request(bolusId: 5, carbs: 0, bg: 0).cargo
                == BenchBolusKind.units.request(bolusId: 5, carbs: 0, bg: 0).cargo)
    }

    /// Carb is the 13 g capture's form: mask 1, the whole dose as food, carbs and BG filled in.
    @Test func carbIsTheCapturedCarbForm() throws {
        let r = try BenchBolusKind.carb.request(bolusId: 7, carbs: 2, bg: 142)
        #expect(r.bolusTypeBitmask == 1 && r.totalVolume == 50 && r.foodVolume == 50 && r.correctionVolume == 0)
        #expect(r.bolusCarbs == 2 && r.bolusBG == 142)
    }

    /// No carbs and a correction: FOOD2 | CORRECTION, the library's rule.
    @Test func correctionIsFood2AndCorrectionWithTheBg() throws {
        let r = try BenchBolusKind.correction.request(bolusId: 7, carbs: 30, bg: 180)
        #expect(r.bolusTypeBitmask == 10 && r.correctionVolume == 50 && r.foodVolume == 0)
        #expect(r.bolusCarbs == 0 && r.bolusBG == 180)
    }

    @Test func everyKindIsTheSmallestBolusAndADeliveryWrite() throws {
        for kind in BenchBolusKind.allCases {
            let r = try kind.request(bolusId: 1, carbs: 1, bg: 120)
            #expect(r.totalVolume == 50)
            #expect(r.operationRisk == .delivery)
            #expect(r.props.modifiesInsulinDelivery)
        }
    }

    @Test func anUnsettledBolusBlocksTheNext() {
        let now = Date()
        var log = BenchBolusLog(entries: [
            .init(date: now.addingTimeInterval(-7200), serial: 1, kind: "units", bolusId: 3)
        ])
        #expect(log.refusal(now: now)?.contains("no settled outcome") == true)
        let settled = log.settleLast("ended")
        #expect(settled)
        #expect(log.refusal(now: now) == nil)
        let again = log.settleLast("again")
        #expect(!again)
    }

    @Test func atMostTwelveAnHour() {
        let now = Date()
        let settled = (0..<12).map {
            BenchBolusLog.Entry(
                date: now.addingTimeInterval(-Double($0) * 240), serial: 1, kind: "units", bolusId: $0, outcome: "ended"
            )
        }
        #expect(BenchBolusLog(entries: settled).refusal(now: now)?.contains("12 bench boluses") == true)
        #expect(BenchBolusLog(entries: Array(settled.prefix(11))).refusal(now: now) == nil)
        #expect(BenchBolusLog(entries: settled).refusal(now: now.addingTimeInterval(3600)) == nil)
    }

    /// A log that is there but doesn't read may hold an unsettled bolus: it is never taken for an empty one.
    @Test func aLogThatDoesntReadIsNeverEmpty() throws {
        #expect(BenchBolusLog.read(nil)?.entries.isEmpty == true)
        #expect(BenchBolusLog.read(Data()) == nil)
        #expect(BenchBolusLog.read(Data(#"{"entries": [{"bolusId": 7"#.utf8)) == nil)
        let log = BenchBolusLog(entries: [.init(date: Date(), serial: 1, kind: "units", bolusId: 7)])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        #expect(BenchBolusLog.read(try encoder.encode(log)) == log)
    }

    /// Two runs at once: each keeps the other's entries, and a settled outcome isn't lost to a stale copy.
    @Test func savingMergesWithTheCopyOnDisk() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        let p1 = BenchBolusLog.Entry(date: t, serial: 1, kind: "units", bolusId: 10)
        let p2 = BenchBolusLog.Entry(date: t.addingTimeInterval(5), serial: 2, kind: "carb", bolusId: 20)
        var settledP1 = p1
        settledP1.outcome = "op-77 error 7"
        let disk = BenchBolusLog(entries: [settledP1])
        let mine = BenchBolusLog(entries: [p1, p2])
        let merged = mine.merging(disk)
        #expect(merged.entries.count == 2)
        #expect(merged.entries[0].outcome == "op-77 error 7")
        #expect(merged.entries[1] == p2)
        #expect(merged.refusal(now: t.addingTimeInterval(10))?.contains("20") == true)
    }

    /// A bolus settled in the run that sent it: the entry in memory has a fraction of a second, the file keeps
    /// whole seconds, and the two are still one entry, so no unsettled copy is left to block the next bolus.
    @Test func aBolusSettledInItsOwnRunLeavesOneEntry() throws {
        let sent = Date(timeIntervalSince1970: 1_800_000_000.734)
        var mine = BenchBolusLog(entries: [.init(date: sent, serial: 1, kind: "units", bolusId: 3173)])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let disk = try decoder.decode(BenchBolusLog.self, from: try encoder.encode(mine))
        let settled = mine.settleLast("ended (status 0)")
        #expect(settled)
        let merged = mine.merging(disk)
        #expect(merged.entries.count == 1)
        #expect(merged.refusal(now: sent.addingTimeInterval(60)) == nil)
    }

    /// P3, 2026-11-14: bolus 3184 cancelled before it started. It never showed as active, but its
    /// BolusCompleted record (SN 695541) settles it: nothing delivered of 0.05 U.
    @Test func aBolusCompletedRecordSettlesItsBolus() throws {
        let record = BolusCompletedHistoryLog(
            cargo: try Hex.decode("1400ec3d7f23f59c0a000000700c319e394000000000cdcc4c3d"))
        #expect(
            BenchBolusLog.outcomeFromHistory(bolusId: 3184, events: [record])
                == "history: BolusCompleted userAborted, 0.00 U delivered of 0.05 U")
        #expect(BenchBolusLog.outcomeFromHistory(bolusId: 3183, events: [record]) == nil)
    }

    @Test func theLogRoundTrips() throws {
        let log = BenchBolusLog(entries: [
            .init(date: Date(timeIntervalSince1970: 1_800_000_000), serial: 9, kind: "carb", bolusId: 4)
        ])
        let data = try JSONEncoder().encode(log)
        #expect(try JSONDecoder().decode(BenchBolusLog.self, from: data) == log)
    }
}

@Suite struct BenchSafetyGateTests {
    @Test func theSerialHasToBeThisPumps() {
        #expect(BenchSafetyGate.serialRefusal(typed: " 123456 ", pumpSerial: 123456) == nil)
        #expect(BenchSafetyGate.serialRefusal(typed: "123457", pumpSerial: 123456) != nil)
        #expect(BenchSafetyGate.serialRefusal(typed: "", pumpSerial: 123456) != nil)
        #expect(BenchSafetyGate.serialRefusal(typed: "123456", pumpSerial: nil) != nil)
    }

    @Test func aPresetSerialStandsInForTheTypedOne() {
        #expect(BenchSafetyGate.presetSerial(environment: [:]) == nil)
        #expect(BenchSafetyGate.presetSerial(environment: ["PUMP_BENCH_SERIAL": " "]) == nil)
        let preset = BenchSafetyGate.presetSerial(environment: ["PUMP_BENCH_SERIAL": " 123456 "])
        #expect(preset == "123456")
        // It is still checked against the pump reached: a different pump refuses.
        #expect(BenchSafetyGate.serialRefusal(typed: preset ?? "", pumpSerial: 123456) == nil)
        #expect(BenchSafetyGate.serialRefusal(typed: preset ?? "", pumpSerial: 654321) != nil)
    }

    @Test func aWriteNeedsTheFlagAndTheSerial() {
        #expect(BenchSafetyGate.writeRefusal(environment: [:], typed: "1", pumpSerial: 1) != nil)
        #expect(BenchSafetyGate.writeRefusal(environment: ["PUMP_BENCH_WRITES": "1"], typed: "1", pumpSerial: 1) == nil)
        #expect(BenchSafetyGate.writeRefusal(environment: ["PUMP_BENCH_WRITES": "1"], typed: "2", pumpSerial: 1) != nil)
    }

    @Test func aBolusNeedsSalineOrAnEmptyPump() {
        let saline = ["PUMP_SALINE_ATTESTED": "1"]
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: [:], typed: "1", pumpSerial: 1, noCartridge: false, reservoirUnits: 0) != nil)
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: saline, typed: "1", pumpSerial: 1, noCartridge: false, reservoirUnits: 120) == nil)
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: saline, typed: "2", pumpSerial: 1, noCartridge: false, reservoirUnits: 120) != nil)
        // The rejection test: its own attestation, and the pump must report an empty reservoir. A 0 U
        // reading alone isn't enough: a nearly empty insulin cartridge reads 0 too.
        let empty = ["PUMP_NO_CARTRIDGE_ATTESTED": "1"]
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: [:], typed: "1", pumpSerial: 1, noCartridge: true, reservoirUnits: 0) != nil)
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: saline, typed: "1", pumpSerial: 1, noCartridge: true, reservoirUnits: 0) != nil)
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: empty, typed: "1", pumpSerial: 1, noCartridge: true, reservoirUnits: 0) == nil)
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: empty, typed: "1", pumpSerial: 1, noCartridge: true, reservoirUnits: 40) != nil)
        #expect(
            BenchSafetyGate.bolusRefusal(
                environment: empty, typed: "1", pumpSerial: 1, noCartridge: true, reservoirUnits: nil) != nil)
    }

    @Test func theClockTargetMovesOnWithTheTimeSinceTheRead() {
        #expect(BenchClock.target(pumpTime: 1000, readAt: 10, now: 12.4, offset: 0) == 1002)
        #expect(BenchClock.target(pumpTime: 1000, readAt: 10, now: 10, offset: 300) == 1300)
        #expect(BenchClock.target(pumpTime: 100, readAt: 0, now: 0, offset: -300) == 0)
        #expect(BenchClock.target(pumpTime: 1000, readAt: 10, now: 5, offset: 0) == 1000)
    }
}
