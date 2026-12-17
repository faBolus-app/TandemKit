import Foundation
import TandemMessages
import Testing

@testable import TandemBench

/// The bench bolus's options for the Mobi's dose-path checks: the extended bolus and its cap, and which
/// options go together.
@Suite struct BenchBolusOptionTests {
    /// The extended bolus is Tandem's Mobi app's captured form at 0.05 U now and 0.05 U later: mask 12, the now
    /// part as the total, the later part as extended volume, the duration in seconds, the BG, nothing else.
    @Test func theExtendedBolusIsTheCapturedFormAtTheBenchDose() throws {
        let r = try BenchBolusKind.extended.request(bolusId: 501, carbs: 9, bg: 170, extendedMinutes: 20)
        let captured = try InitiateBolusRequest(
            validating: 50, bolusID: 501, bolusTypeBitmask: 12, bolusBG: 170, extendedVolume: 50,
            extendedSeconds: 1200)
        #expect(r.cargo == captured.cargo)
        #expect(r.bolusTypeBitmask == 12 && r.bolusTypeBitmask & InitiateBolusRequest.bitExtended != 0)
        #expect(r.totalVolume == 50 && r.extendedVolume == 50 && r.extendedSeconds == 1200)
        #expect(r.foodVolume == 0 && r.correctionVolume == 0 && r.bolusCarbs == 0 && r.bolusBG == 170)
        #expect(r.totalVolume + r.extendedVolume == BenchExtendedBolus.Form.short.wholeMilliunits)
        #expect(BenchExtendedBolus.Form.short.wholeMilliunits == 100)
        #expect(r.operationRisk == .delivery)
    }

    /// Tandem's Mobi app's duration bounds: at least 15 minutes and at most 15 U/h later, at most 8 hours
    /// (2 under Control-IQ 1.0) and at least 0.1 U/h later.
    @Test func extendedDurationsAreTheAppsBounds() {
        #expect(BenchExtendedBolus.Form.short.minutes == 15...30)
        // The bench keeps to Control-IQ 1.0's 2 hours, the strictest limit; with it off the app goes to 8 hours.
        #expect(BenchExtendedBolus.capabilityMaxMinutes == 120)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 250) == 15...120)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 250, capabilityMaxMinutes: 480) == 15...150)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 2000, capabilityMaxMinutes: 480) == 15...480)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 5000, capabilityMaxMinutes: 480) == 20...480)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 10) == nil)
        for bad in [14, 31, 120] {
            #expect(throws: BenchExtendedDurationOutOfRange(minutes: bad, allowed: 15...30)) {
                try BenchExtendedBolus.request(bolusId: 1, bg: 0, minutes: bad)
            }
        }
    }

    /// The two-hour form: 0.05 U now and 0.2 U later over exactly 120 minutes, 0.25 U in all. 0.2 U over 2 h is
    /// 0.1 U/h, the app's lowest later rate, and 2 h is its Control-IQ 1.0 limit: the longest duration the app
    /// offers for 0.2 U, and nothing smaller could go 2 h.
    @Test func theTwoHourFormIsTheSmallestLaterPartForTwoHours() throws {
        let form = BenchExtendedBolus.Form.twoHours
        #expect(form.laterMilliunits == 200 && form.wholeMilliunits == 250 && form.minutes == 120...120)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 200)?.upperBound == 120)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 150)?.contains(120) == false)
        let r = try BenchBolusKind.extended.request(bolusId: 9, carbs: 0, bg: 0, extendedForm: .twoHours)
        let captured = try InitiateBolusRequest(
            validating: 50, bolusID: 9, bolusTypeBitmask: 12, extendedVolume: 200, extendedSeconds: 7200)
        #expect(r.cargo == captured.cargo)
        #expect(r.totalVolume == 50 && r.extendedVolume == 200 && r.extendedSeconds == 7200)
        for bad in [15, 60, 119, 121] {
            #expect(throws: BenchExtendedDurationOutOfRange(minutes: bad, allowed: 120...120)) {
                try BenchExtendedBolus.request(bolusId: 1, bg: 0, minutes: bad, form: .twoHours)
            }
        }
        // The default form is unchanged by it.
        let short = try BenchBolusKind.extended.request(bolusId: 9, carbs: 0, bg: 0)
        #expect(short.extendedVolume == 50 && short.extendedSeconds == 900)
    }

    /// The extended bolus is 0.05 U now whatever is asked: never larger, not even after a drop.
    @Test func theExtendedBolusIsNeverLarger() {
        #expect(BenchBolusKind.extended.allows(milliunits: 50, stoppedAfterDrop: false))
        for mu: UInt32 in [100, 1000] {
            #expect(!BenchBolusKind.extended.allows(milliunits: mu, stoppedAfterDrop: false))
            #expect(!BenchBolusKind.extended.allows(milliunits: mu, stoppedAfterDrop: true))
        }
    }

    /// Only a drop after which the bench cancels the bolus allows a dose above 0.05 U.
    @Test func whichDropsCancelOnReconnect() {
        #expect(!BenchDrop.sent.cancelsOnReconnect)
        #expect(BenchDrop.accepted.cancelsOnReconnect)
        #expect(BenchDrop.beforeReply.cancelsOnReconnect)
        #expect(BenchDrop(rawValue: "before-reply") == .beforeReply)
    }

    static func flags(_ kind: BenchBolusKind, _ change: (inout BenchBolusFlags) -> Void = { _ in }) -> BenchBolusFlags {
        var f = BenchBolusFlags(kind: kind)
        change(&f)
        return f
    }

    /// The runs the Mobi bench plan names are each one valid set of options.
    @Test func eachPlannedRunIsAccepted() {
        let runs: [BenchBolusFlags] = [
            Self.flags(.carb) { $0.entriesAfter = true },
            Self.flags(.correction) { $0.entriesAfter = true },
            Self.flags(.units) { $0.releasedId = true },
            Self.flags(.cancel) {
                $0.cancelBeforeReply = true
                $0.milliunits = 1000
            },
            Self.flags(.units) {
                $0.drop = .beforeReply
                $0.milliunits = 1000
            },
            Self.flags(.extended) { $0.extendedMinutes = 15 },
            Self.flags(.extended) {
                $0.extendedMinutes = 30
                $0.cancelAfterSeconds = 300
                $0.entriesAfter = true
            },
            Self.flags(.extended) { $0.extendedForm = .twoHours },
            Self.flags(.extended) {
                $0.extendedForm = .twoHours
                $0.cancelAfterSeconds = 7200
            },
            Self.flags(.units), Self.flags(.cancel) { $0.overlap = true }
        ]
        for run in runs { #expect(run.conflict() == nil, "\(run)") }
    }

    @Test func optionsThatDontGoTogetherAreRefused() {
        let refused: [(BenchBolusFlags, String)] = [
            (Self.flags(.units) { $0.cancelBeforeReply = true }, "cancel` only"),
            (
                Self.flags(.cancel) {
                    $0.cancelBeforeReply = true
                    $0.overlap = true
                }, "goes alone"
            ),
            (Self.flags(.cancel) { $0.drop = .beforeReply }, "--drop goes with"),
            (Self.flags(.extended) { $0.drop = .accepted }, "--drop goes with"),
            (
                Self.flags(.carb) {
                    $0.drop = .accepted
                    $0.entriesAfter = true
                }, "--entries after waits"
            ),
            (Self.flags(.carb) { $0.releasedId = true }, "units` only"),
            (
                Self.flags(.units) {
                    $0.releasedId = true
                    $0.drop = .sent
                }, "--released-id goes without"
            ),
            (Self.flags(.units) { $0.entriesAfter = true }, "needs a bolus with entries"),
            (Self.flags(.extended) { $0.noCartridge = true }, "saline only"),
            (Self.flags(.extended) { $0.extendedMinutes = 120 }, "--minutes must be 15 to 30"),
            (Self.flags(.extended) { $0.cancelAfterSeconds = 0 }, "--cancel-after"),
            (Self.flags(.units) { $0.extendedMinutes = 15 }, "`bolus extended` only"),
            (Self.flags(.carb) { $0.extendedForm = .twoHours }, "`bolus extended` only"),
            (
                Self.flags(.extended) {
                    $0.extendedForm = .twoHours
                    $0.extendedMinutes = 120
                }, "always 120 minutes"
            ),
            (Self.flags(.extended) { $0.cancelAfterSeconds = 1801 }, "1 to 1800 seconds"),
            (
                Self.flags(.extended) {
                    $0.extendedForm = .twoHours
                    $0.cancelAfterSeconds = 7201
                }, "1 to 7200 seconds"
            ),
            (Self.flags(.extended) { $0.milliunits = 100 }, "0.05 U now and its form"),
            (
                Self.flags(.units) {
                    $0.drop = .sent
                    $0.milliunits = 1000
                }, "--units above 0.05"
            ),
            (Self.flags(.carb) { $0.milliunits = 100 }, "--units above 0.05")
        ]
        for (flags, expected) in refused {
            let why = flags.conflict()
            #expect(why?.contains(expected) == true, "\(flags): \(why ?? "accepted")")
        }
    }
}
