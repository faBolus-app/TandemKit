import Testing
import TandemMessages

/// Request constructors must reject out-of-range arguments before any truncating byte-encode helper
/// can turn them into a different valid command (e.g. percent 65536 silently becoming 0%).
/// Max-bolus floor is 1.0 U (1000 mU), matching pumpX2; the max-basal floor is 0.2 U/hr, Tandem's Mobi app's.
@Suite struct RequestArgBoundsTests {

    // MARK: - SetTempRateRequest (unconditional — no owner-decision dependency)

    @Test func tempRateRejectsPercentThatWouldTruncateToZero() {
        // Today: Bytes.firstTwoBytesLittleEndian(65536) masks to 0x0000 -> silently becomes 0%.
        #expect(throws: SetTempRateRequest.ValidationError.percentOutOfRange(65536)) {
            _ = try SetTempRateRequest(minutes: 30, percent: 65536)
        }
    }

    @Test func tempRateRejectsMinutesBelowFloor() {
        #expect(throws: SetTempRateRequest.ValidationError.minutesOutOfRange(14)) {
            _ = try SetTempRateRequest(minutes: 14, percent: 50)
        }
    }

    @Test func tempRateRejectsMinutesAboveCeiling() {
        #expect(throws: SetTempRateRequest.ValidationError.minutesOutOfRange(4321)) {
            _ = try SetTempRateRequest(minutes: 4321, percent: 50)
        }
    }

    @Test func tempRateRejectsPercentAboveCeiling() {
        #expect(throws: SetTempRateRequest.ValidationError.percentOutOfRange(251)) {
            _ = try SetTempRateRequest(minutes: 30, percent: 251)
        }
    }

    @Test func tempRateAcceptsInRangeAndEncodesByteStable() throws {
        let req = try SetTempRateRequest(minutes: 30, percent: 150)
        // Boundary values must also construct successfully.
        _ = try SetTempRateRequest(minutes: 15, percent: 0)
        _ = try SetTempRateRequest(minutes: 4320, percent: 250)
        #expect(req.cargo == Bytes.combine(Bytes.toUint32(UInt32(30 * 60_000)), Bytes.firstTwoBytesLittleEndian(150)))
    }

    // MARK: - FillCannulaRequest (unconditional)

    @Test func fillCannulaRejectsZero() {
        // 0 is upstream-invalid (pumpX2 requires primeSizeMilliUnits > 0) — never a valid "no-op" fill.
        #expect(throws: FillCannulaRequest.ValidationError.primeSizeOutOfRange(0)) {
            _ = try FillCannulaRequest(primeSize: 0)
        }
    }

    @Test func fillCannulaRejectsNegative() {
        #expect(throws: FillCannulaRequest.ValidationError.primeSizeOutOfRange(-1)) {
            _ = try FillCannulaRequest(primeSize: -1)
        }
    }

    @Test func fillCannulaRejectsAboveCeiling() {
        #expect(throws: FillCannulaRequest.ValidationError.primeSizeOutOfRange(3001)) {
            _ = try FillCannulaRequest(primeSize: 3001)
        }
    }

    @Test func fillCannulaAcceptsInRangeAndEncodesByteStable() throws {
        let req = try FillCannulaRequest(primeSize: 300)
        _ = try FillCannulaRequest(primeSize: 1)  // floor
        _ = try FillCannulaRequest(primeSize: 3000)  // ceiling
        #expect(req.cargo == Bytes.firstTwoBytesLittleEndian(300))
    }

    // MARK: - SetMaxBolusLimitRequest / SetMaxBasalLimitRequest (owner decision: option-a, ALIGN UP)

    @Test func maxBolusLimitRejectsBelowNewFloor() {
        // Below the app's OLD 0.05u/50mU floor -> also below the kit's new 1000 mU floor.
        #expect(throws: SetMaxBolusLimitRequest.ValidationError.maxBolusMilliunitsOutOfRange(500)) {
            _ = try SetMaxBolusLimitRequest(maxBolusMilliunits: 500)
        }
    }

    @Test func maxBolusLimitRejectsAboveCeiling() {
        #expect(throws: SetMaxBolusLimitRequest.ValidationError.maxBolusMilliunitsOutOfRange(25001)) {
            _ = try SetMaxBolusLimitRequest(maxBolusMilliunits: 25001)
        }
    }

    @Test func maxBolusLimitAcceptsInRangeAndEncodesByteStable() throws {
        let req = try SetMaxBolusLimitRequest(maxBolusMilliunits: 25000)
        _ = try SetMaxBolusLimitRequest(maxBolusMilliunits: 1000)  // floor
        #expect(req.cargo == Bytes.firstTwoBytesLittleEndian(25000))
    }

    @Test func maxBasalLimitRejectsBelowFloor() {
        #expect(throws: SetMaxBasalLimitRequest.ValidationError.maxHourlyBasalMilliunitsOutOfRange(199)) {
            _ = try SetMaxBasalLimitRequest(maxHourlyBasalMilliunits: 199)
        }
    }

    @Test func maxBasalLimitRejectsAboveCeiling() {
        #expect(throws: SetMaxBasalLimitRequest.ValidationError.maxHourlyBasalMilliunitsOutOfRange(15001)) {
            _ = try SetMaxBasalLimitRequest(maxHourlyBasalMilliunits: 15001)
        }
    }

    @Test func maxBasalLimitAcceptsInRangeAndEncodesByteStable() throws {
        let req = try SetMaxBasalLimitRequest(maxHourlyBasalMilliunits: 15000)
        _ = try SetMaxBasalLimitRequest(maxHourlyBasalMilliunits: 200)  // floor
        #expect(req.cargo == Bytes.toUint32(15000))
    }
}
