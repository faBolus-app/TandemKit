import Foundation
import Testing
@testable import TandemMessages

/// The reads Tandem's Mobi app's settings screens use, where TandemKit decoded less than the app reads; checked
/// against pumpX2's captured replies (MIT).
@Suite struct MobiParityReadTests {
    private func parse(_ hex: String) throws -> any Message {
        try ResponseParser.parse(frame: Array(try Hex.decode(hex).dropFirst(2)), characteristic: .currentStatus).message
    }

    /// ControlIqInfoB (op 179): the Control-IQ settings screen's weight, unit and total daily insulin, and the
    /// bytes pumpX2 leaves unnamed (pumpX2 `testControlIQInfoV2Response_standard`).
    @Test func controlIQInfoCarriesTheSettings() throws {
        let info = try #require(
            try parse("005ab35a13019600014b000102000300000000000000000034ef") as? ControlIQInfoV2Response)
        #expect(info.closedLoopEnabled && info.weight == 150 && info.weightUnitRaw == 1)
        #expect(info.totalDailyInsulinUnits == 75)
        #expect(info.currentUserModeType == 0 && info.previousUserModeType == 1 && info.lastUserModeRequest == 2)
        #expect(info.suggestedDeliveryStatus == 0 && info.controlStateType == 3)
        #expect(info.exerciseChoice == 0 && info.exerciseDurationSeconds == 0 && info.exerciseTimeRemainingSeconds == 0)
        #expect(Int(ChangeControlIQSettingsRequest.WeightUnit.pounds.rawValue) == info.weightUnitRaw)
    }

    /// Reminders (op 89): the nine reminder records behind the reminder screens (pumpX2
    /// `testRemindersResponse1`).
    @Test func remindersCarryTheNineRecords() throws {
        let hex =
            "000459046914000000000000000001037800000000000000000000ec04000000000000000003000000000000000000000000"
            + "00000000000000000000000000000000000000000000000000000000000000005a0000000000000000000000000000000000"
            + "000001005000c80003052efa"
        let reminders = try #require(try parse(hex) as? RemindersResponse)
        #expect(reminders.reminders.count == 9)
        let low = try #require(reminders.lowBGReminder)
        #expect(low.frequency == 20 && low.enabled && low.validity == 3 && low.startMinutes == 0 && low.endMinutes == 0)
        #expect(reminders.highBGReminder?.frequency == 120 && reminders.highBGReminder?.enabled == false)
        #expect(reminders.siteChangeReminder?.frequency == 1260 && reminders.siteChangeReminder?.validity == 3)
        #expect(reminders.missedMealReminders.count == 4 && reminders.missedMealReminders.allSatisfy { !$0.enabled })
        #expect(reminders.afterBolusReminder?.frequency == 90)
        #expect(reminders.additionalBolusReminder?.enabled == true)
        #expect(reminders.lowBGThreshold == 80 && reminders.highBGThreshold == 200 && reminders.siteChangeDays == 3)
        #expect(RemindersResponse(cargo: [UInt8](repeating: 0, count: 104)).reminders.isEmpty)
        #expect(RemindersResponse(cargo: [UInt8](repeating: 0, count: 104)).lowBGReminder == nil)
    }

    /// A reminder's start, end and days, at their offsets in a record.
    @Test func aReminderRecordDecodesEachField() {
        var cargo = [UInt8](repeating: 0, count: 105)
        let missedMeal2 = 5 * 11
        cargo.replaceSubrange(missedMeal2..<(missedMeal2 + 11), with: [0, 0, 0, 0, 0x94, 0x02, 0x48, 0x03, 62, 1, 7])
        let reminders = RemindersResponse(cargo: cargo)
        let record = reminders.missedMealReminders[2]
        #expect(record.startMinutes == 660 && record.endMinutes == 840 && record.activeDays == 62)
        #expect(record.enabled && record.validity == 7)
    }

    /// CGMHardwareInfo's byte 16 is the CGM sound profile (pumpX2's capture: 0, vibrate).
    @Test func cgmHardwareInfoNamesTheSoundProfile() throws {
        let info = try #require(
            try parse("00036103113852523233390000000000000000000000a2a3") as? CGMHardwareInfoResponse)
        #expect(info.cgmAnnunciationProfile == info.lastByte)
    }
}
