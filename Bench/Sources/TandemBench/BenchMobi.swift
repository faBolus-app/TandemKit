import Foundation
import TandemLink
import TandemMessages

/// The link the harness drives, and how it picks a pump. Kept out of the executable so it is tested
/// without a pump.
public enum BenchLinkSetup {
    /// The app's link defaults, with the Mobi turned on. The library connects to a t:slim X2 only unless its
    /// caller adds the Mobi, and only the bench adds it here. The model of each connection still comes from
    /// the link's identification (the advertised name, the model stored with the pairing and PumpVersion's
    /// model number, where a disagreement refuses the connection), never from the harness. The Mobi's API
    /// window, its signed-write table and the rest of its policy come with the model.
    public static func configuration() -> LinkConfiguration {
        var config = LinkConfiguration()
        config.supportedModels = [.tslim, .mobi]
        return config
    }

    /// Whether a scan with no `PUMP_PERIPHERAL_ID` connects to a pump it found: one whose advertised name
    /// names a model the link connects to. The first one found is taken, as before for a t:slim alone; the
    /// serial check before every write keeps a write off a pump that isn't the bench pump.
    public static func connects(toDiscovered model: PumpModel?) -> Bool {
        model.map { configuration().supportedModels.contains($0) } ?? false
    }
}

/// Tandem's manufacturer data in a pump's advertisement, printed byte by byte: the pump-type nibble and the
/// pairing step a Mobi advertises. Only the bytes and the library's decode, no meaning of our own.
public enum BenchAdvertisement {
    public static func describe(_ advertisement: PumpAdvertisement?) -> String {
        guard let data = advertisement?.manufacturerData else { return "no manufacturer data heard" }
        var line = "manufacturer data \(Hex.encode(data))"
        guard let advertisement, let byte = advertisement.typeAndStateByte else {
            return line + " (not Tandem's layout: company 0x059D, format 0)"
        }
        line += String(
            format: "; auth byte 0x%02X; type-and-state byte 0x%02X: pump type nibble %d, state nibble %d", data[3],
            byte, byte >> 4, byte & 0x0F)
        if let registration = advertisement.registration { line += " (\(registration))" }
        if let step = advertisement.pairingStep { line += "; Mobi pairing step \(step)" }
        return line
    }
}

/// How a signed reply's signature checked out, printed beside the reply. A t:slim's link requires the HMAC
/// to verify; a Mobi's takes a reply whose HMAC doesn't verify, marked unverified, because nobody has
/// verified a Mobi's yet. Which of the two a Mobi sends is what the bench records.
public enum BenchSignature {
    /// nil for an unsigned reply.
    public static func note(_ reply: LinkReply) -> String? {
        guard reply.message.props.signed else { return nil }
        if reply.unverifiedSignature {
            return "signed reply: HMAC NOT verified (taken unverified: nothing in it is the pump's word)"
        }
        if let time = reply.signedPumpTime { return "signed reply: HMAC verified, stamped pump time \(time)" }
        return "signed reply: no verified stamp"
    }
}

/// Why the pump changed a bolus permission (BolusPermissionChangeReason, op 168/169), read when notice bit 31
/// comes. The names are the reason ordinals Tandem's Mobi app reads; nothing on record says a t:slim uses
/// the same ones.
public enum BenchPermissionChange {
    static let names = [
        "GRANTED", "RELEASED", "REVOKED_PRIORITY", "TIMEOUT", "SETTINGS_CHANGED", "PUMP_SUSPEND", "INVALID_REQUEST"
    ]

    public static func reasonName(_ id: Int) -> String {
        names.indices.contains(id) ? names[id] : "not one of the reasons 0 to 6 Tandem's Mobi app names"
    }

    public static func line(_ r: BolusPermissionChangeReasonResponse) -> String {
        "bolus id \(r.bolusId), acked \(r.isAcked), reason \(r.lastChangeReasonId) "
            + "(\(reasonName(r.lastChangeReasonId))), current holder \(r.currentPermissionHolder)"
    }
}

/// CurrentBasalStatus byte 8, bit by bit. Which bit means suspended or a temp rate on a Mobi is what the
/// bench asks, so the bits are listed, not named.
public enum BenchBasalBits {
    public static func describe(_ bitmask: Int) -> String {
        let set = (0..<8).filter { bitmask & (1 << $0) != 0 }
        return String(format: "byte 8 = 0x%02X, bits set: ", bitmask)
            + (set.isEmpty ? "none" : set.map(String.init).joined(separator: ", "))
    }
}

extension BenchSafetyGate {
    /// SuspendPumping: on a Mobi's signed-write table, not a t:slim's. `PUMP_BENCH_WRITES=1`, a Mobi, no
    /// bolus running (what a suspend does to one isn't the question here), and the serial.
    public static func suspendRefusal(
        environment: [String: String], typed: String, pumpSerial: Int?, model: PumpModel?, bolusActive: Bool?
    ) -> String? {
        if let why = mobiWriteRefusal(model: model, what: "suspend") { return why }
        guard let bolusActive else { return "the pump's bolus status didn't answer, so a bolus may be running" }
        if bolusActive { return "a bolus is active on the pump" }
        return writeRefusal(environment: environment, typed: typed, pumpSerial: pumpSerial)
    }

    /// ResumePumping starts the basal again, so it moves what is in the cartridge: saline attested
    /// (`PUMP_SALINE_ATTESTED=1`) as well as `PUMP_BENCH_WRITES=1`, a Mobi, and the serial.
    public static func resumeRefusal(
        environment: [String: String], typed: String, pumpSerial: Int?, model: PumpModel?
    ) -> String? {
        if let why = mobiWriteRefusal(model: model, what: "resume") { return why }
        guard environment["PUMP_SALINE_ATTESTED"] == "1" else {
            return "set PUMP_SALINE_ATTESTED=1 (a saline cartridge, tubing into a container, on no one): resume "
                + "starts the basal again"
        }
        return writeRefusal(environment: environment, typed: typed, pumpSerial: pumpSerial)
    }

    static func mobiWriteRefusal(model: PumpModel?, what: String) -> String? {
        guard let model else { return "the link hasn't identified the pump's model" }
        return model == .mobi ? nil : "\(what) goes to a Mobi only: a t:slim's signed-write table doesn't have it"
    }
}
