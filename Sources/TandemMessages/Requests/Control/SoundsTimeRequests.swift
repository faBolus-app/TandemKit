import Foundation

/// Sounds / find-my-pump / time-date control commands (A2). Signed CONTROL writes that don't touch
/// insulin delivery. Ports of `request/control/{PlaySound,SetPumpSounds,ChangeTimeDate}Request`.

/// Plays the "find my pump" sound (opcode 0xF4 → 0xF5). Empty cargo. Tandem's Mobi and t:slim apps name it
/// `FindMyPumpRequest` (upstream pumpX2's doc-comment); in Tandem's Mobi app it is Settings > Paired Pump >
/// Find My Pump. Its opcode and signing are set in that app's native code, so the bytes rest on pumpX2's
/// capture of Tandem's app sending it (empty cargo, signed) and the pump's status-0 reply.
public struct PlaySoundRequest: Message {
    public static let props = MessageProps(
        opCode: 0xF4, size: 0, signed: true, type: .request,
        characteristic: .control, risk: .benign, responseOpCode: 0xF5)
    public var cargo: [UInt8]
    public init() { cargo = [] }
    public mutating func parse(_ raw: [UInt8]) { cargo = [] }
}

/// Tandem's apps' name for `PlaySoundRequest`.
public typealias FindMyPumpRequest = PlaySoundRequest
/// Tandem's apps' name for `PlaySoundResponse`.
public typealias FindMyPumpResponse = PlaySoundResponse

/// Sets per-category annunciation (audio/vibrate) modes (opcode 0xE4 → 0xE5). 9-byte cargo:
/// firstByteUnknown(0) + quickBolus + general + reminder + alert + alarm + cgmA + cgmB + changeBitmask.
/// Tandem's Mobi app names the same nine bytes button, quick bolus, bolus, reminder, alert, alarm, fill tubing,
/// CGM annunciation profile and change mask (`AnnunciationSettingsRequestCargo`, readable Java); the bytes are
/// the same, and pumpX2's names are kept.
/// Annunciation values per PumpGlobalsResponse.AnnunciationEnum (0=audioHigh…3=vibrate).
public struct SetPumpSoundsRequest: Message {
    public static let props = MessageProps(
        opCode: 0xE4, size: 9, signed: true, type: .request,
        characteristic: .control, responseOpCode: 0xE5)
    public var cargo: [UInt8]
    public private(set) var quickBolusAnnunRaw = 0
    public private(set) var generalAnnunRaw = 0
    public private(set) var reminderAnnunRaw = 0
    public private(set) var alertAnnunRaw = 0
    public private(set) var alarmAnnunRaw = 0
    public private(set) var cgmAlertAnnunA = 0
    public private(set) var cgmAlertAnnunB = 0
    public private(set) var changeBitmaskRaw = 0
    public init() { cargo = [] }
    /// Which settings changed, as Tandem's Mobi app numbers them (`AnnunciationSettingsModifiedBitmask`,
    /// readable Java): bit 0 button through bit 7 CGM. pumpX2's enum gives the CGM bit as 64, but its own
    /// captures of Tandem's app use 0x80, as the app does; 0x40 is fill tubing.
    public struct ChangeMask: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let button = ChangeMask(rawValue: 1 << 0)
        public static let quickBolus = ChangeMask(rawValue: 1 << 1)
        public static let bolus = ChangeMask(rawValue: 1 << 2)
        public static let reminders = ChangeMask(rawValue: 1 << 3)
        public static let alerts = ChangeMask(rawValue: 1 << 4)
        public static let alarms = ChangeMask(rawValue: 1 << 5)
        public static let fillTubing = ChangeMask(rawValue: 1 << 6)
        public static let cgm = ChangeMask(rawValue: 1 << 7)
    }

    /// Tandem's Mobi app's `UNKNOWN` option (4), which this app version sends for the button and fill-tubing
    /// sounds it doesn't change, with their bits clear. pumpX2's captures of the app, the one with a status-0
    /// reply among them, send 0 there; whether a Mobi takes 4 is on no record, so the typed form defaults to 0.
    public static let unchangedOption = 4

    /// The sounds' range: 0 audio high, 1 medium, 2 low, 3 vibrate, 4 unknown.
    static let sounds = 0...4
    /// The CGM profile's range: 0 vibrate, 1 soft, 2 normal, 3 hypo-repeat.
    static let cgmProfiles = 0...3

    /// The nine bytes in the order Tandem's Mobi app builds them (`AnnunciationSettingsRequestCargo`): the
    /// button, quick-bolus, bolus, reminder, alert, alarm and fill-tubing sounds (`sounds`), the CGM profile
    /// (`cgmProfiles`) and what changed. The button and fill-tubing sounds default to 0, as in the captures with
    /// a status-0 reply (`unchangedOption`). Nil for a value outside its range, rather than wrapping it.
    public init?(
        button: Int = 0, quickBolus: Int, bolus: Int, reminder: Int, alert: Int,
        alarm: Int, fillTubing: Int = 0, cgmProfile: Int, changes: ChangeMask
    ) {
        guard [button, quickBolus, bolus, reminder, alert, alarm, fillTubing].allSatisfy(Self.sounds.contains),
            Self.cgmProfiles.contains(cgmProfile)
        else { return nil }
        self.quickBolusAnnunRaw = quickBolus
        self.generalAnnunRaw = bolus
        self.reminderAnnunRaw = reminder
        self.alertAnnunRaw = alert
        self.alarmAnnunRaw = alarm
        self.cgmAlertAnnunA = fillTubing
        self.cgmAlertAnnunB = cgmProfile
        self.changeBitmaskRaw = Int(changes.rawValue)
        self.cargo =
            [button, quickBolus, bolus, reminder, alert, alarm, fillTubing, cgmProfile].map { UInt8($0) }
            + [changes.rawValue]
    }

    /// pumpX2's form (byte 0 always 0). Nil for a value outside its range (`sounds`, `cgmProfiles`, a bitmask
    /// within a byte), rather than wrapping it.
    public init?(
        quickBolusAnnunRaw: Int, generalAnnunRaw: Int, reminderAnnunRaw: Int,
        alertAnnunRaw: Int, alarmAnnunRaw: Int, cgmAlertAnnunA: Int, cgmAlertAnnunB: Int,
        changeBitmaskRaw: Int
    ) {
        guard
            [quickBolusAnnunRaw, generalAnnunRaw, reminderAnnunRaw, alertAnnunRaw, alarmAnnunRaw, cgmAlertAnnunA]
                .allSatisfy(Self.sounds.contains), Self.cgmProfiles.contains(cgmAlertAnnunB),
            (0...0xFF).contains(changeBitmaskRaw)
        else { return nil }
        self.quickBolusAnnunRaw = quickBolusAnnunRaw
        self.generalAnnunRaw = generalAnnunRaw
        self.reminderAnnunRaw = reminderAnnunRaw
        self.alertAnnunRaw = alertAnnunRaw
        self.alarmAnnunRaw = alarmAnnunRaw
        self.cgmAlertAnnunA = cgmAlertAnnunA
        self.cgmAlertAnnunB = cgmAlertAnnunB
        self.changeBitmaskRaw = changeBitmaskRaw
        self.cargo = [
            0, UInt8(quickBolusAnnunRaw & 0xFF), UInt8(generalAnnunRaw & 0xFF),
            UInt8(reminderAnnunRaw & 0xFF), UInt8(alertAnnunRaw & 0xFF),
            UInt8(alarmAnnunRaw & 0xFF), UInt8(cgmAlertAnnunA & 0xFF),
            UInt8(cgmAlertAnnunB & 0xFF), UInt8(changeBitmaskRaw & 0xFF)
        ]
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        guard body.count >= 9 else { return }
        quickBolusAnnunRaw = Int(body[1])
        generalAnnunRaw = Int(body[2])
        reminderAnnunRaw = Int(body[3])
        alertAnnunRaw = Int(body[4])
        alarmAnnunRaw = Int(body[5])
        cgmAlertAnnunA = Int(body[6])
        cgmAlertAnnunB = Int(body[7])
        changeBitmaskRaw = Int(body[8])
    }
}

/// Sets the pump clock (opcode 0xD6 → 0xD7). 4-byte cargo: uint32 Tandem-epoch seconds
/// (seconds since Jan 1 2008 — see `HistoryLog.jan12008UnixEpoch`).
public struct ChangeTimeDateRequest: Message {
    public static let props = MessageProps(
        opCode: 0xD6, size: 4, signed: true, type: .request,
        characteristic: .control, responseOpCode: 0xD7)
    public var cargo: [UInt8]
    public private(set) var tandemEpochTime: UInt32 = 0
    public init() { cargo = [] }
    public init(tandemEpochTime: UInt32) {
        self.tandemEpochTime = tandemEpochTime
        self.cargo = Bytes.toUint32(tandemEpochTime)
    }
    public mutating func parse(_ raw: [UInt8]) {
        let body = removeSignedRequestHmacBytes(raw)
        cargo = body
        if body.count >= 4 { tandemEpochTime = Bytes.readUint32(body, 0) }
    }
}
