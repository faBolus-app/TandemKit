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

    /// CGMHardwareInfo's byte 16 is the CGM sound profile (pumpX2's capture: 0, vibrate); a reply too short to
    /// hold it has none.
    @Test func cgmHardwareInfoNamesTheSoundProfile() throws {
        let info = try #require(
            try parse("00036103113852523233390000000000000000000000a2a3") as? CGMHardwareInfoResponse)
        #expect(info.cgmAnnunciationProfile == 0)
        var cargo = info.cargo
        cargo[16] = 3
        #expect(CGMHardwareInfoResponse(cargo: cargo).cgmAnnunciationProfile == 3)
        #expect(CGMHardwareInfoResponse(cargo: Array(cargo.prefix(16))).cgmAnnunciationProfile == nil)
    }
}

/// The write replies as Tandem's Mobi app reads them: what counts as accepted, and fail-closed short replies.
@Suite struct MobiParityReplyTests {
    /// An IDP write is done only on ACK with status type 2, as pumpX2's captured replies read (`00 02`).
    @Test func anIDPWriteIsAcceptedOnlyOnStatusTypeTwo() {
        let ok: [UInt8] = [0, 2]
        #expect(CreateIDPResponse(cargo: ok).accepted && DeleteIDPResponse(cargo: ok).accepted)
        #expect(RenameIDPResponse(cargo: ok).accepted && SetIDPSegmentResponse(cargo: ok).accepted)
        #expect(SetIDPSettingsResponse(cargo: ok).accepted)
        for refused: [UInt8] in [[0, 1], [0, 0], [1, 2], []] {
            #expect(!CreateIDPResponse(cargo: refused).accepted, "\(refused)")
            #expect(!DeleteIDPResponse(cargo: refused).accepted, "\(refused)")
            #expect(!RenameIDPResponse(cargo: refused).accepted, "\(refused)")
            #expect(!SetIDPSegmentResponse(cargo: refused).accepted, "\(refused)")
            #expect(!SetIDPSettingsResponse(cargo: refused).accepted, "\(refused)")
        }
        // "Data not in range" is ACK in byte 0, so a caller checking status alone would take it as done.
        #expect(CreateIDPResponse(cargo: [0, 1]).status == 0 && CreateIDPResponse(cargo: [0, 1]).statusType == 1)
        #expect(SetIDPSegmentResponse(cargo: []).status != 0 && SetIDPSettingsResponse(cargo: []).status != 0)
    }

    @Test func theTempRateReplyCarriesItsResultType() {
        let ok = SetTempRateResponse(cargo: [0, 7, 0, 0])
        #expect(ok.status == 0 && ok.tempRateId == 7 && ok.temporaryBasalType == 0)
        #expect(SetTempRateResponse(cargo: [1, 0, 0, 3]).temporaryBasalType == 3)
    }

    @Test func theControlIQSettingsReplyNamesWhatIsMissing() {
        let refused = ChangeControlIQSettingsResponse(cargo: [1, 0x60, 0x01])
        #expect(refused.status == 1)
        #expect(refused.refusal == [.bodyWeightMissing, .totalDailyInsulinMissing, .extendedBolusActive])
        #expect(ChangeControlIQSettingsResponse(cargo: [0, 0, 0]).refusal.isEmpty)
        #expect(ChangeControlIQSettingsResponse(cargo: [0]).status != 0)
        // Accepted only with status 0 and no refusal bit.
        #expect(ChangeControlIQSettingsResponse(cargo: [0, 0, 0]).accepted)
        #expect(!ChangeControlIQSettingsResponse(cargo: [0, 0x40, 0]).accepted)
        #expect(!refused.accepted && !ChangeControlIQSettingsResponse(cargo: []).accepted)
    }

    /// The delivery replies built empty read as refused, as their short-buffer path already did.
    @Test func deliveryRepliesBuiltEmptyReadAsRefused() {
        let empty = [
            SetTempRateResponse().status, StopTempRateResponse().status, SetMaxBolusLimitResponse().status,
            SetMaxBasalLimitResponse().status, SetModesResponse().status, SetActiveIDPResponse().status
        ]
        #expect(empty.allSatisfy { $0 != 0 })
    }

    @Test func emptySleepAndQuickBolusRepliesFailClosed() {
        #expect(SetSleepScheduleResponse(cargo: []).status != 0 && SetSleepScheduleResponse(cargo: [0]).status == 0)
        #expect(SetQuickBolusSettingsResponse(cargo: []).status != 0)
        #expect(SetQuickBolusSettingsResponse(cargo: [0]).status == 0)
    }

    /// The alert, reminder and snooze replies: an empty reply is refused, `[0]` accepted.
    @Test func emptyAlertReminderAndSnoozeRepliesFailClosed() {
        let empty = [
            SetPumpAlertSnoozeResponse(cargo: []).status, SetSiteChangeReminderResponse(cargo: []).status,
            SetBgReminderResponse(cargo: []).status, SetMissedMealBolusReminderResponse(cargo: []).status,
            CgmHighLowAlertResponse(cargo: []).status, CgmOutOfRangeAlertResponse(cargo: []).status,
            CgmRiseFallAlertResponse(cargo: []).status
        ]
        #expect(empty.allSatisfy { $0 != 0 })
        let ok = [
            SetPumpAlertSnoozeResponse(cargo: [0]).status, SetSiteChangeReminderResponse(cargo: [0]).status,
            SetBgReminderResponse(cargo: [0]).status, SetMissedMealBolusReminderResponse(cargo: [0]).status,
            CgmHighLowAlertResponse(cargo: [0]).status, CgmOutOfRangeAlertResponse(cargo: [0]).status,
            CgmRiseFallAlertResponse(cargo: [0]).status
        ]
        #expect(ok.allSatisfy { $0 == 0 })
    }

    /// A sensor-type change is accepted only when byte 1, Tandem's status acknowledgement, is 0 too: `00 02` is
    /// an invalid type, `00 01` a session active.
    @Test func aSensorTypeChangeIsAcceptedOnlyWithASuccessAcknowledgement() {
        #expect(SetSensorTypeResponse(cargo: [0, 0]).accepted)
        #expect(!SetSensorTypeResponse(cargo: [0, 2]).accepted)
        #expect(!SetSensorTypeResponse(cargo: [0, 1]).accepted)
        #expect(!SetSensorTypeResponse(cargo: [1, 0]).accepted)
        #expect(!SetSensorTypeResponse(cargo: [0]).accepted)
        #expect(!SetSensorTypeResponse().accepted)
        #expect(
            [SetLowInsulinAlertResponse().status, SetAutoOffAlertResponse().status, SetPumpSoundsResponse().status]
                .allSatisfy { $0 != 0 })
    }

    /// The pump-sounds form with Tandem's names: the button and fill-tubing sounds default to 0, as in pumpX2's
    /// captures of the app (the one with a status-0 reply among them), with their bits clear; this app version
    /// sends 4 there (`unchangedOption`), which no record shows a Mobi taking. The CGM bit is 0x80, as the
    /// captures show (`… 00 02 90`: the CGM and alert bits).
    @Test func thePumpSoundsFormFollowsTandemsBuilder() {
        let mobi = SetPumpSoundsRequest(
            quickBolus: 3, bolus: 3, reminder: 3, alert: 3, alarm: 3, cgmProfile: 2, changes: [.alerts, .cgm])
        #expect(mobi?.cargo == [0, 3, 3, 3, 3, 3, 0, 2, 0x90])
        let appForm = SetPumpSoundsRequest(
            button: SetPumpSoundsRequest.unchangedOption, quickBolus: 3, bolus: 3, reminder: 3, alert: 3, alarm: 3,
            fillTubing: SetPumpSoundsRequest.unchangedOption, cgmProfile: 2, changes: [.alerts, .cgm])
        #expect(appForm?.cargo == [4, 3, 3, 3, 3, 3, 4, 2, 0x90])
    }
}
