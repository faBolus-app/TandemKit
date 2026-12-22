import Foundation
import TandemMessages

/// The bench's bolus kinds, each sent as one 0.05 U bolus of saline (or refused, with no cartridge).
///
/// The cargo layouts follow pumpX2's captures of a t:slim where one exists (`InitiateBolusRequestTest`):
/// units-only is the 1 U override capture's form (mask 8, every other field 0), and carb is the 13 g
/// capture's form (mask 1, the whole dose as food, carbs and BG filled in). Correction-only is in no
/// capture: its mask is the library's rule for a dose with no carbs and a correction (FOOD2 | CORRECTION,
/// 10), and the bench run is what confirms the pump takes it. Every mask comes from
/// `InitiateBolusRequest.typeBitmask`, the one the app uses too. `cancel` is a units-only bolus
/// cancelled as soon as the pump accepts it. `extended` is Tandem's Mobi app's captured extended form, at the
/// bench's larger finished doses (`BenchExtendedBolus`).
/// A bench dose outside 0.05 to 1 U.
public struct BenchDoseOutOfRange: Error, Equatable {
    public let milliunits: UInt32
}

public enum BenchBolusKind: String, CaseIterable, Sendable {
    case units, carb, correction, cancel, extended

    /// 0.05 U, the pump's smallest bolus, and the default.
    public static let milliunits: UInt32 = InitiateBolusRequest.minBolusMilliunits
    /// The largest bench bolus, saline only: 1 U, and only for one stopped as it starts (see `allows`).
    public static let maxMilliunits: UInt32 = 1000

    /// `units` as milliunits, or nil unless it is 0.05 to 1 U in 0.05 U steps.
    public static func milliunits(forUnits units: Double) -> UInt32? {
        guard units.isFinite else { return nil }
        let steps = (units * 20).rounded()
        guard abs(units * 20 - steps) < 1e-6 else { return nil }
        let mu = UInt32(clamping: Int(steps) * 50)
        return (milliunits...maxMilliunits).contains(mu) ? mu : nil
    }

    /// Whether this bolus may be `milliunits` (the part delivered now). The bench's saline is limited, so a
    /// bolus left to finish is 0.05 U. Up to 1 U only for one stopped as it starts, so that it is still running
    /// when the stop lands: `cancel`, or a link the bench drops once the pump has the request and then cancels
    /// the bolus on reconnecting (`stoppedAfterDrop`). The extended bolus is 0.05 U now whatever else is asked,
    /// with the later part of its form (`BenchExtendedBolus`).
    public func allows(milliunits: UInt32, stoppedAfterDrop: Bool) -> Bool {
        if self == .extended { return milliunits == BenchExtendedBolus.nowMilliunits }
        return milliunits <= (self == .cancel || stoppedAfterDrop ? Self.maxMilliunits : Self.milliunits)
    }

    public var mask: Int {
        InitiateBolusRequest.typeBitmask(
            hasCarbs: self == .carb, hasCorrection: self == .correction, isExtended: self == .extended)
    }

    /// Where the layout comes from, printed with the request.
    public var source: String {
        switch self {
        case .units, .cancel: return "pumpX2 capture form (1 U override: mask 8, no food, correction, carbs or BG)"
        case .carb: return "pumpX2 capture form (13 g carbs: mask 1, the dose as food, carbs and BG)"
        case .correction:
            return "no capture: mask 10 (FOOD2 | CORRECTION), the dose as correction, with the BG; this run confirms it"
        case .extended:
            return "Tandem's Mobi app capture form (0.5 U half over 2 h: mask 12, the now part as the total, the later "
                + "part as extended volume, its duration in seconds, the BG; no food, correction or carbs)"
        }
    }

    public func request(
        bolusId: Int, carbs: Int, bg: Int, milliunits: UInt32 = Self.milliunits,
        extendedMinutes: Int? = nil, extendedForm: BenchExtendedBolus.Form = .short
    ) throws -> InitiateBolusRequest {
        guard (Self.milliunits...Self.maxMilliunits).contains(milliunits) else {
            throw BenchDoseOutOfRange(milliunits: milliunits)
        }
        let total = milliunits
        switch self {
        case .extended:
            return try BenchExtendedBolus.request(
                bolusId: bolusId, bg: bg, minutes: extendedMinutes ?? extendedForm.minutes.lowerBound,
                form: extendedForm)
        case .units, .cancel:
            return try InitiateBolusRequest(validating: total, bolusID: bolusId, bolusTypeBitmask: mask)
        case .carb:
            return try InitiateBolusRequest(
                validating: total, bolusID: bolusId, bolusTypeBitmask: mask, foodVolume: total, bolusCarbs: carbs,
                bolusBG: bg)
        case .correction:
            return try InitiateBolusRequest(
                validating: total, bolusID: bolusId, bolusTypeBitmask: mask, correctionVolume: total, bolusBG: bg)
        }
    }
}

/// The bench's extended bolus: 0.05 U now and a later part, in one of two forms the owner allowed, each the
/// only finished doses above 0.05 U. The cargo is the form of Tandem's Mobi app's captured extended
/// InitiateBolus (the now part as the total, the later part as extended volume, the duration in seconds, mask
/// 12), so the library's bytes are the captured ones.
public enum BenchExtendedBolus {
    public static let nowMilliunits: UInt32 = 50
    /// The longest extended duration Tandem's Mobi app offers under Control-IQ 1.0, the strictest of its limits
    /// (8 hours with Control-IQ off or 1.5). The bench keeps to it, so every duration it sends is one the app
    /// offers whatever Control-IQ is set to.
    public static let capabilityMaxMinutes = 120

    public enum Form: String, Sendable, Equatable, CaseIterable {
        /// 0.05 U later over 15 to 30 minutes: 0.10 U in all. The default.
        case short
        /// 0.2 U later over exactly 2 hours: 0.25 U in all, for the two-hour step only. 0.2 U is the smallest
        /// later part the app offers for 2 hours (a later rate of at least 0.1 U/h).
        case twoHours = "two-hours"

        public var laterMilliunits: UInt32 { self == .short ? 50 : 200 }
        public var wholeMilliunits: UInt32 { nowMilliunits + laterMilliunits }

        /// The durations the bench sends for this form, each inside what the app offers for its later part.
        public var minutes: ClosedRange<Int> {
            switch self {
            case .short: return BenchExtendedBolus.minutes(laterMilliunits: laterMilliunits) ?? 15...15
            case .twoHours: return 120...120
            }
        }
    }

    /// The durations Tandem's Mobi app offers for a later part of `laterMilliunits`, in whole minutes: at least
    /// 15 minutes and a later rate of at most 15 U/h, at most `capabilityMaxMinutes` (8 hours with Control-IQ off,
    /// 2 under Control-IQ 1.0) and a later rate of at least 0.1 U/h. Nil when no duration fits. These are the
    /// app's bounds; whether the pump takes a duration outside them isn't on record, so the harness doesn't
    /// send one.
    public static func minutes(
        laterMilliunits: UInt32, capabilityMaxMinutes: Int = BenchExtendedBolus.capabilityMaxMinutes
    ) -> ClosedRange<Int>? {
        let units = Double(laterMilliunits) / 1000
        let low = max(Int((units * 60 / 15).rounded(.up)), 15)
        let high = min(Int((units * 60 / 0.1 + 1e-9).rounded(.down)), capabilityMaxMinutes)
        return low <= high ? low...high : nil
    }

    public static func request(bolusId: Int, bg: Int, minutes: Int, form: Form = .short) throws
        -> InitiateBolusRequest
    {
        // The form's own durations, and, as a second check, the app's bounds for its later part.
        let appOffers = Self.minutes(laterMilliunits: form.laterMilliunits)
        guard form.minutes.contains(minutes), appOffers?.contains(minutes) == true else {
            throw BenchExtendedDurationOutOfRange(minutes: minutes, allowed: form.minutes)
        }
        return try InitiateBolusRequest(
            validating: nowMilliunits, bolusID: bolusId, bolusTypeBitmask: BenchBolusKind.extended.mask, bolusBG: bg,
            extendedVolume: form.laterMilliunits, extendedSeconds: UInt32(minutes * 60))
    }
}

/// An extended duration outside what Tandem's Mobi app offers for the bench's later part.
public struct BenchExtendedDurationOutOfRange: Error, Equatable {
    public let minutes: Int
    public let allowed: ClosedRange<Int>
}

/// How the bench drops the link during a bolus: once the InitiateBolus write is out (`sent`, 250 ms later),
/// once the pump accepts it (`accepted`), or on the first packet of its reply, which the link then never sees
/// (`beforeReply`): the request certainly reached the pump, and its answer is lost.
public enum BenchDrop: String, CaseIterable, Sendable {
    case sent, accepted
    case beforeReply = "before-reply"

    /// Whether a dose above 0.05 U may go with this drop: the bench then cancels the bolus as soon as the link
    /// is back if the pump still runs it (a Mobi has no screen to stop it on). After `sent` the bolus is 0.05 U
    /// and is left to finish, as before; a 0.05 U bolus is left to finish after any drop, so the run shows
    /// whether the pump completes it.
    public var cancelsOnReconnect: Bool { self != .sent }
}

/// The options of one bench bolus, and which go together. The checks are the ones made before anything is
/// sent; what depends on the pump (its model's queue) is checked once the link is ready.
public struct BenchBolusFlags: Sendable, Equatable {
    public var kind: BenchBolusKind
    public var milliunits: UInt32 = BenchBolusKind.milliunits
    public var noCartridge = false
    public var overlap = false
    public var onceDelivering = false
    public var drop: BenchDrop?
    /// The BG and carb entries after InitiateBolus's answer, as Tandem's Mobi app sends them.
    public var entriesAfter = false
    /// Release the permission, then send InitiateBolus with the released id.
    public var releasedId = false
    /// `cancel`: CancelBolus written as soon as InitiateBolus's write is out, before its reply.
    public var cancelBeforeReply = false
    /// `extended`: its form, the later part's duration, and an optional cancel this long after the pump accepts it.
    public var extendedForm: BenchExtendedBolus.Form = .short
    public var extendedMinutes: Int?
    public var cancelAfterSeconds: Double?

    public init(kind: BenchBolusKind) { self.kind = kind }

    /// Why these options can't go together, or nil.
    public func conflict() -> String? {
        if overlap, kind != .cancel { return "--overlap is for `bolus cancel` only" }
        if onceDelivering, kind != .cancel { return "--once-delivering is for `bolus cancel` only" }
        if cancelBeforeReply {
            if kind != .cancel { return "--before-reply is for `bolus cancel` only" }
            if overlap || onceDelivering { return "--before-reply goes alone, without --overlap or --once-delivering" }
        }
        if drop != nil {
            // A cancel after the drop would go out on a link that may still be closing; drop a bolus, not a cancel.
            if noCartridge || kind == .cancel || kind == .extended {
                return
                    "--drop goes with a saline units, carb or correction bolus, not --no-cartridge, cancel or extended"
            }
            if entriesAfter { return "--entries after waits for InitiateBolus's answer, which a drop takes away" }
        }
        if releasedId {
            if kind != .units { return "--released-id is for `bolus units` only" }
            if noCartridge || drop != nil { return "--released-id goes without --no-cartridge or --drop" }
        }
        if entriesAfter, kind == .units || kind == .cancel {
            return "--entries after needs a bolus with entries: carb, correction, or extended with --bg"
        }
        if kind == .extended {
            if noCartridge { return "the extended bolus is saline only, not --no-cartridge" }
            if extendedForm == .twoHours, extendedMinutes != nil {
                return "--two-hours is always 120 minutes; --minutes is for the default form"
            }
            if let m = extendedMinutes, !extendedForm.minutes.contains(m) {
                let range = extendedForm.minutes
                return
                    "--minutes must be \(range.lowerBound) to \(range.upperBound): what Tandem's Mobi app offers for "
                    + "0.05 U later"
            }
            let longest = Double(extendedForm.minutes.upperBound * 60)
            if let c = cancelAfterSeconds, !(1...longest).contains(c) {
                return "--cancel-after must be 1 to \(Int(longest)) seconds"
            }
        } else if extendedMinutes != nil || cancelAfterSeconds != nil || extendedForm != .short {
            return "--minutes, --cancel-after and --two-hours are for `bolus extended` only"
        }
        if !kind.allows(milliunits: milliunits, stoppedAfterDrop: drop?.cancelsOnReconnect == true) {
            return kind == .extended
                ? "the extended bolus is 0.05 U now and its form's later part; --units doesn't apply"
                : "--units above 0.05 is for a bolus stopped as it starts: `bolus cancel`, or --drop accepted or before-reply"
        }
        return nil
    }
}

/// Every bench bolus sent, kept between runs so a restart can't repeat one: a bolus whose outcome
/// wasn't settled blocks the next until the person at the bench has checked the pump, and at most
/// `perHour` go out in any hour.
public struct BenchBolusLog: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public var date: Date
        public var serial: Int
        public var kind: String
        public var bolusId: Int
        /// nil until the outcome is known: from the pump's replies, or `bolus settle` after a check.
        public var outcome: String?

        /// `date` is kept to the whole second, as the log file stores it, so the copy in memory and the
        /// copy read back from disk are the same entry.
        public init(date: Date, serial: Int, kind: String, bolusId: Int, outcome: String? = nil) {
            self.date = Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down))
            self.serial = serial
            self.kind = kind
            self.bolusId = bolusId
            self.outcome = outcome
        }
    }

    public static let perHour = 12

    public var entries: [Entry] = []

    public init(entries: [Entry] = []) { self.entries = entries }

    /// The log a file holds: empty when there is no file yet, nil when there is one that doesn't read. That one may
    /// hold a bolus with no settled outcome, so it never counts as an empty log.
    public static func read(_ data: Data?) -> BenchBolusLog? {
        guard let data else { return BenchBolusLog() }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(BenchBolusLog.self, from: data)
    }

    /// Why no bolus may go out now, or nil.
    public func refusal(now: Date) -> String? {
        if let open = entries.last(where: { $0.outcome == nil }) {
            return "bench bolus \(open.bolusId) (\(open.kind), \(open.date)) has no settled outcome: check the pump's "
                + "history, then run `bolus settle`"
        }
        let recent = entries.filter { now.timeIntervalSince($0.date) < 3600 }.count
        if recent >= Self.perHour { return "\(recent) bench boluses in the last hour; the limit is \(Self.perHour)" }
        return nil
    }

    /// This log with `other`'s entries added (the copy on disk, which another run may have written to
    /// meanwhile). An entry is one bolus (serial, bolus id, date); where both have it, a settled outcome
    /// wins over none, and this log's wins over `other`'s.
    public func merging(_ other: BenchBolusLog) -> BenchBolusLog {
        func key(_ e: Entry) -> String {
            "\(e.serial)/\(e.bolusId)/\(Int64(e.date.timeIntervalSince1970.rounded(.down)))"
        }
        var byKey: [String: Entry] = [:]
        for e in other.entries { byKey[key(e)] = e }
        for e in entries {
            if let theirs = byKey[key(e)], e.outcome == nil, theirs.outcome != nil { continue }
            byKey[key(e)] = e
        }
        return BenchBolusLog(entries: byKey.values.sorted { $0.date < $1.date })
    }

    /// How bolus `bolusId` ended by the pump's BolusCompleted record among `events`, or nil if none is there.
    /// The pump's own record settles a bolus, as in the app, even one that never showed as active.
    public static func outcomeFromHistory(bolusId: Int, events: [any HistoryLogEvent]) -> String? {
        for case let e as BolusCompletedHistoryLog in events where e.bolusId == bolusId {
            let how = e.completionStatus.map { "\($0)" } ?? "status \(e.completionStatusId)"
            return String(
                format: "history: BolusCompleted %@, %.2f U delivered of %.2f U", how, Double(e.insulinDelivered),
                Double(e.insulinRequested))
        }
        return nil
    }

    public mutating func settleLast(_ outcome: String) -> Bool {
        guard let i = entries.lastIndex(where: { $0.outcome == nil }) else { return false }
        entries[i].outcome = outcome
        return true
    }
}

/// The checks before a bench write or bolus goes out. Each returns why it may not, or nil.
public enum BenchSafetyGate {
    /// The serial a write is checked against when `PUMP_BENCH_SERIAL` names it (a session script sets it
    /// for its one bench pump), so nothing is typed; nil means it's asked for at the prompt. Either way it
    /// has to match the pump the link reached.
    public static func presetSerial(environment: [String: String]) -> String? {
        guard let s = environment["PUMP_BENCH_SERIAL"]?.trimmingCharacters(in: .whitespaces), !s.isEmpty else {
            return nil
        }
        return s
    }

    /// The serial typed at the prompt has to be this pump's, so a write never reaches the wrong pump.
    public static func serialRefusal(typed: String, pumpSerial: Int?) -> String? {
        guard let pumpSerial else { return "this pump's serial number isn't known yet" }
        let digits = typed.trimmingCharacters(in: .whitespaces)
        return digits == String(pumpSerial) ? nil : "the typed serial isn't this pump's (\(pumpSerial)); nothing sent"
    }

    /// UserInteraction and ChangeTimeDate: `PUMP_BENCH_WRITES=1` and the serial.
    public static func writeRefusal(environment: [String: String], typed: String, pumpSerial: Int?) -> String? {
        guard environment["PUMP_BENCH_WRITES"] == "1" else { return "set PUMP_BENCH_WRITES=1 to send a bench write" }
        return serialRefusal(typed: typed, pumpSerial: pumpSerial)
    }

    /// A bolus: either the rejection test with no cartridge (attested with `PUMP_NO_CARTRIDGE_ATTESTED=1`,
    /// and the pump reports no insulin), or saline attested with `PUMP_SALINE_ATTESTED=1`; and the serial.
    /// The pump's reading alone never stands for "no cartridge": it is whole units, and a nearly empty
    /// cartridge of insulin reads 0 too.
    public static func bolusRefusal(
        environment: [String: String], typed: String, pumpSerial: Int?, noCartridge: Bool, reservoirUnits: Int?
    ) -> String? {
        if noCartridge {
            guard environment["PUMP_NO_CARTRIDGE_ATTESTED"] == "1" else {
                return "set PUMP_NO_CARTRIDGE_ATTESTED=1 (no cartridge loaded, the pump on no one) for --no-cartridge"
            }
            guard let reservoirUnits else {
                return "--no-cartridge needs the pump's InsulinStatus, which didn't answer"
            }
            if reservoirUnits != 0 { return "--no-cartridge, but the pump reports \(reservoirUnits) U in a cartridge" }
        } else if environment["PUMP_SALINE_ATTESTED"] != "1" {
            return "set PUMP_SALINE_ATTESTED=1 (a saline cartridge, tubing into a container, on no one) or use "
                + "--no-cartridge"
        }
        return serialRefusal(typed: typed, pumpSerial: pumpSerial)
    }
}

/// A clock-set target: the pump's time when it was read, moved on by the time since, plus `offset`.
public enum BenchClock {
    public static func target(pumpTime: UInt32, readAt: Double, now: Double, offset: Int) -> UInt32 {
        let elapsed = max(0, now - readAt)
        let t = Int64(pumpTime) + Int64(elapsed.rounded()) + Int64(offset)
        return UInt32(clamping: max(0, t))
    }
}
