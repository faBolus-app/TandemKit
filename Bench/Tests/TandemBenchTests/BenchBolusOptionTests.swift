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
        #expect(r.totalVolume + r.extendedVolume == BenchExtendedBolus.wholeMilliunits)
        #expect(r.operationRisk == .delivery)
    }

    /// Tandem's Mobi app's duration bounds: at least 15 minutes and at most 15 U/h later, at most 8 hours
    /// (2 under Control-IQ 1.0) and at least 0.1 U/h later.
    @Test func extendedDurationsAreTheAppsBounds() {
        #expect(BenchExtendedBolus.minutes == 15...30)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 250) == 15...150)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 2000) == 15...480)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 2000, capabilityMaxMinutes: 120) == 15...120)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 5000) == 20...480)
        #expect(BenchExtendedBolus.minutes(laterMilliunits: 10) == nil)
        for bad in [14, 31, 120] {
            #expect(throws: BenchExtendedDurationOutOfRange(minutes: bad, allowed: 15...30)) {
                try BenchExtendedBolus.request(bolusId: 1, bg: 0, minutes: bad)
            }
        }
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
            (Self.flags(.extended) { $0.milliunits = 100 }, "0.05 U now and 0.05 U later"),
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
