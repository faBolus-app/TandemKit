import Foundation

/// Reminder / quick-bolus / sleep-schedule settings (A2). Signed CONTROL. Ports of the
/// `request/control/Set{BgReminder,SiteChangeReminder,MissedMealBolusReminder,PumpAlertSnooze,
/// QuickBolusSettings,SleepSchedule}Request` classes.

/// Sets a BG-check reminder (opcode 0xD8 → 0xD9). 9-byte cargo: reminderType + enabled +
/// LE uint16 threshold + uint32 minutes + bitmask.
public struct SetBgReminderRequest: Message {
    public static let props = MessageProps(
        opCode: 0xD8, size: 9, signed: true, type: .request, characteristic: .control, responseOpCode: 0xD9)
    public var cargo: [UInt8]
    public private(set) var reminderType = 0, reminderThreshold = 0, bitmask = 0
    public private(set) var enabledBGReminder = false
    public private(set) var reminderMinutes: UInt32 = 0
    public init() { cargo = [] }
    /// Nil for a field that doesn't fit its width, rather than wrapping it, or a type other than Tandem's high 0,
    /// low 1 and after-bolus 2.
    public init?(
        reminderType: Int, enabledBGReminder: Bool, reminderThreshold: Int, reminderMinutes: UInt32, bitmask: Int
    ) {
        guard (0...2).contains(reminderType), (0...0xFFFF).contains(reminderThreshold), (0...0xFF).contains(bitmask)
        else { return nil }
        self.reminderType = reminderType
        self.enabledBGReminder = enabledBGReminder
        self.reminderThreshold = reminderThreshold
        self.reminderMinutes = reminderMinutes
        self.bitmask = bitmask
        self.cargo = Bytes.combine(
            [UInt8(reminderType & 0xFF), enabledBGReminder ? 1 : 0],
            Bytes.firstTwoBytesLittleEndian(reminderThreshold),
            Bytes.toUint32(reminderMinutes), [UInt8(bitmask & 0xFF)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets the site-change reminder (opcode 0xDC → 0xDD). 7-byte cargo: enable + dayCount +
/// uint32 timeOfDayMinutes + bitmask.
public struct SetSiteChangeReminderRequest: Message {
    public static let props = MessageProps(
        opCode: 0xDC, size: 7, signed: true, type: .request, characteristic: .control, responseOpCode: 0xDD)
    public var cargo: [UInt8]
    public private(set) var enable = false
    public private(set) var dayCount = 0, bitmask = 0
    public private(set) var timeOfDayMinutes: UInt32 = 0
    public init() { cargo = [] }
    /// Nil for a day count or bitmask that doesn't fit its byte, rather than wrapping it, or a time of day past
    /// 23:59 (minutes since midnight).
    public init?(enable: Bool, dayCount: Int, timeOfDayMinutes: UInt32, bitmask: Int) {
        guard (0...0xFF).contains(dayCount), timeOfDayMinutes < 1440, (0...0xFF).contains(bitmask) else { return nil }
        self.enable = enable
        self.dayCount = dayCount
        self.timeOfDayMinutes = timeOfDayMinutes
        self.bitmask = bitmask
        self.cargo = Bytes.combine(
            [enable ? 1 : 0, UInt8(dayCount & 0xFF)],
            Bytes.toUint32(timeOfDayMinutes), [UInt8(bitmask & 0xFF)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets a missed-meal-bolus reminder window (opcode 0xDA → 0xDB). 8-byte cargo: reminderIndex +
/// enabled + LE uint16 startTime + LE uint16 endTime + selectedDays + bitmask.
public struct SetMissedMealBolusReminderRequest: Message {
    public static let props = MessageProps(
        opCode: 0xDA, size: 8, signed: true, type: .request, characteristic: .control, responseOpCode: 0xDB)
    public var cargo: [UInt8]
    public private(set) var reminderIndex = 0, startTime = 0, endTime = 0, selectedDays = 0, bitmask = 0
    public private(set) var enabledReminder = false
    public init() { cargo = [] }
    /// Nil for a field that doesn't fit, rather than wrapping it: Tandem's four slots (0 to 3), times as minutes
    /// since midnight (0 to 1439), seven day bits (0 to 127), a bitmask within a byte.
    public init?(
        reminderIndex: Int, enabledReminder: Bool, startTime: Int, endTime: Int, selectedDays: Int, bitmask: Int
    ) {
        guard (0...3).contains(reminderIndex), (0..<1440).contains(startTime), (0..<1440).contains(endTime),
            (0...127).contains(selectedDays), (0...0xFF).contains(bitmask)
        else { return nil }
        self.reminderIndex = reminderIndex
        self.enabledReminder = enabledReminder
        self.startTime = startTime
        self.endTime = endTime
        self.selectedDays = selectedDays
        self.bitmask = bitmask
        self.cargo = Bytes.combine(
            [UInt8(reminderIndex & 0xFF), enabledReminder ? 1 : 0],
            Bytes.firstTwoBytesLittleEndian(startTime),
            Bytes.firstTwoBytesLittleEndian(endTime),
            [UInt8(selectedDays & 0xFF), UInt8(bitmask & 0xFF)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets the pump-alert snooze (opcode 0xD4 → 0xD5). 2-byte cargo: snoozeEnabled + snoozeDurationMins.
public struct SetPumpAlertSnoozeRequest: Message {
    public static let props = MessageProps(
        opCode: 0xD4, size: 2, signed: true, type: .request, characteristic: .control, responseOpCode: 0xD5)
    public var cargo: [UInt8]
    public private(set) var snoozeEnabled = false
    public private(set) var snoozeDurationMins = 0
    public init() { cargo = [] }
    /// Nil for a duration that doesn't fit its byte, rather than wrapping it. Tandem's Mobi app offers off
    /// (sent as `[0, 0]`), 10, 20 and 30 minutes.
    public init?(snoozeEnabled: Bool, snoozeDurationMins: Int) {
        guard (0...0xFF).contains(snoozeDurationMins) else { return nil }
        self.snoozeEnabled = snoozeEnabled
        self.snoozeDurationMins = snoozeDurationMins
        self.cargo = [snoozeEnabled ? 1 : 0, UInt8(snoozeDurationMins)]
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets quick-bolus settings (opcode 0xD2 → 0xD3). 7-byte cargo: enabled + modeRaw + 5-byte `magic`
/// (opaque, echoed from a prior read). Cargo-asserted directly (opaque byte array).
///
/// `.delivery`: it turns the pump's quick-bolus button on and sets the size of every bolus given with it.
public struct SetQuickBolusSettingsRequest: Message {
    public static let props = MessageProps(
        opCode: 0xD2, size: 7, signed: true, type: .request, characteristic: .control, risk: .delivery,
        responseOpCode: 0xD3)
    public var cargo: [UInt8]
    public private(set) var enabled = false
    public private(set) var modeRaw = 0
    public private(set) var magic: [UInt8] = []
    public init() { cargo = [] }
    /// Tandem's Mobi app's increment the pump button steps by (`BolusIncrement`, readable Java).
    public enum Increment: UInt8, Sendable {
        case insulinUnits = 0
        case carbGrams = 1
    }

    /// The units steps Tandem's Mobi app offers, in milliunits: its `BolusUnitsIncrementAmount` values (MIN,
    /// MU1000, MU2000, MAX; read from the app's bytecode, which the decompiled Java leaves out).
    public static let unitsIncrementsMilliunits: Set<Int> = [500, 1000, 2000, 5000]
    /// The carbs steps Tandem's Mobi app offers, in milligrams: its `BolusCarbsIncrementAmount` values (MIN,
    /// MG_5000, MG_10000, MAX), from the same bytecode.
    public static let carbsIncrementsMilligrams: Set<Int> = [2000, 5000, 10000, 15000]

    /// The fields as Tandem's Mobi app builds them (`QuickBolusRequestCargo`, readable Java): enabled, the
    /// increment type, the units step in milliunits and the carbs step in milligrams, and which settings changed.
    /// The app always sends both steps, each one of its enum's values (`unitsIncrementsMilliunits`,
    /// `carbsIncrementsMilligrams`), so any other step is nil: every quick bolus is a whole number of steps. The
    /// change mask's bits aren't named in readable code beyond the byte it fills; nil for one past its byte.
    public init?(
        enabled: Bool, increment: Increment, unitsIncrementMilliunits: Int, carbsIncrementMilligrams: Int,
        changeBitmask: Int
    ) {
        guard Self.unitsIncrementsMilliunits.contains(unitsIncrementMilliunits),
            Self.carbsIncrementsMilligrams.contains(carbsIncrementMilligrams), Bytes.fitByte(changeBitmask)
        else { return nil }
        self.init(
            enabled: enabled, modeRaw: Int(increment.rawValue),
            magic: Bytes.combine(
                Bytes.firstTwoBytesLittleEndian(unitsIncrementMilliunits),
                Bytes.firstTwoBytesLittleEndian(carbsIncrementMilligrams), [UInt8(changeBitmask & 0xFF)]))
    }

    /// pumpX2's form. Nil for a mode past its byte or `magic` other than 5 bytes, rather than wrapping or
    /// stopping.
    public init?(enabled: Bool, modeRaw: Int, magic: [UInt8]) {
        guard Bytes.fitByte(modeRaw), magic.count == 5 else { return nil }
        self.enabled = enabled
        self.modeRaw = modeRaw
        self.magic = magic
        self.cargo = Bytes.combine([enabled ? 1 : 0, UInt8(modeRaw)], magic)
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}

/// Sets a sleep-schedule slot (opcode 0xCE → 0xCF). 8-byte cargo: slot + 6-byte schedule + flag.
public struct SetSleepScheduleRequest: Message {
    // Device/API gating: upstream @MessageProps tags this MOBI_ONLY + minApi MOBI_API_V3_5.
    public static let props = MessageProps(
        opCode: 0xCE, size: 8, signed: true, type: .request, characteristic: .control, risk: .delivery,
        responseOpCode: 0xCF,
        supportedDevices: [.mobi], minApi: .mobi_v3_5)
    public var cargo: [UInt8]
    public private(set) var slot = 0, flag = 0
    public private(set) var schedule: [UInt8] = []
    public init() { cargo = [] }
    /// Which fields of the schedule the pump applies (pumpX2's `ChangeBitmask`, from Tandem's Mobi app's
    /// captured requests; the app's own builder is native). `base` goes with every request.
    public struct ChangeMask: OptionSet, Sendable, Hashable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let base = ChangeMask(rawValue: 1)
        public static let enabled = ChangeMask(rawValue: 2)
        public static let activeDays = ChangeMask(rawValue: 4)
        public static let startTime = ChangeMask(rawValue: 8)
        public static let endTime = ChangeMask(rawValue: 16)
    }

    /// One slot's schedule: on or off, the active days (127 is every day in the captures), start and end in
    /// minutes after midnight (u16 LE), and the fields that changed (`base` is always added). Nil for a time
    /// outside 0 to 1439, days outside 0 to 127, or a slot outside a byte, rather than a wrapped value.
    public init?(slot: Int, enabled: Bool, activeDays: Int, startMinutes: Int, endMinutes: Int, changes: ChangeMask) {
        guard (0...0xFF).contains(slot), (0...127).contains(activeDays), (0...1439).contains(startMinutes),
            (0...1439).contains(endMinutes)
        else { return nil }
        self.init(
            slot: slot,
            schedule: Bytes.combine(
                [enabled ? 1 : 0, UInt8(activeDays & 0xFF)], Bytes.firstTwoBytesLittleEndian(startMinutes),
                Bytes.firstTwoBytesLittleEndian(endMinutes)),
            flag: Int(changes.union(.base).rawValue))
    }

    /// pumpX2's form. Nil for a slot or flag past its byte or a schedule other than 6 bytes, rather than wrapping
    /// or stopping.
    public init?(slot: Int, schedule: [UInt8], flag: Int) {
        guard Bytes.fitByte(slot, flag), schedule.count == 6 else { return nil }
        self.slot = slot
        self.schedule = schedule
        self.flag = flag
        self.cargo = Bytes.combine([UInt8(slot)], schedule, [UInt8(flag)])
    }
    public mutating func parse(_ raw: [UInt8]) { cargo = removeSignedRequestHmacBytes(raw) }
}
