import Foundation
import Testing
@testable import TandemMessages

/// The settings writes Tandem's Mobi app sends from its screens. Those a real Mobi is on record accepting are
/// checked against pumpX2's captures of the app sending them (MIT); the rest against the layout the app's
/// readable cargo class builds. Every one is checked against the oracle below.
@Suite struct MobiParityWriteTests {
    private func frame(_ packets: [String]) throws -> [UInt8] {
        try packets.flatMap { Array(try Hex.decode($0).dropFirst(2)) }
    }

    /// Ours at the capture's txId and stamp against the capture: the same frame up to the HMAC and CRC, and the
    /// same packet headers when split as Tandem's app splits a write (18-byte chunks).
    private func expectMatchesCapture(
        _ message: some Message, _ captured: [String], sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let capturedPackets = try captured.map { try Hex.decode($0) }
        let capturedFrame = try frame(captured)
        let cargoLength = Int(capturedFrame[2]) - 24
        try #require(cargoLength >= 0, sourceLocation: sourceLocation)
        let ours = try Packetize.packetize(
            message, authenticationKey: Array("not the capture's key".utf8), txId: capturedPackets[0][1],
            pumpTimeSinceReset: Bytes.readUint32(capturedFrame, 3 + cargoLength),
            actionsAffectingInsulinDeliveryEnabled: true, maxChunkSize: 18
        ).map { $0.build() }
        #expect(
            ours.map { Array($0.prefix(2)) } == capturedPackets.map { Array($0.prefix(2)) },
            sourceLocation: sourceLocation)
        let ourFrame = ours.flatMap { $0.dropFirst(2) }
        #expect(Array(ourFrame.dropLast(22)) == Array(capturedFrame.dropLast(22)), sourceLocation: sourceLocation)
        #expect(Array(capturedFrame[3..<(3 + cargoLength)]) == message.cargo, sourceLocation: sourceLocation)
    }

    // MARK: Recorded: pumpX2's captures of Tandem's Mobi app

    @Test func tempRateMatchesTheCaptures() throws {
        try expectMatchesCapture(
            try SetTempRateRequest(minutes: 15, percent: 0),
            ["0151a4511ea0bb0d0000005f6ef01fd2ed2a3276", "005179ee6512fde74533e1f1b7d863347d27bf"])
        try expectMatchesCapture(
            try SetTempRateRequest(minutes: 15, percent: 1),
            ["017da47d1ea0bb0d000100936ef01fa736f5a248", "007d1af9111b009e52e04b30d22241635de6bf"])
        // pumpX2's `testStopTempRateRequest_2`, from "2024-12-22-mobi-screenrec".
        try expectMatchesCapture(
            StopTempRateRequest(), ["0151a651181eeaee1ffbff278a74c8692c24136b", "00513e473b93df7f77e6fb867d"])
    }

    @Test func controlIQWritesMatchTheCaptures() throws {
        try expectMatchesCapture(
            SetModesRequest(mode: .exerciseModeOn),
            ["0179cc7919034d978b1e32c70c65d5b530fdf45a", "0079b59d63358bab1b849bb1a4e4"])
        try expectMatchesCapture(
            try #require(
                SetSleepScheduleRequest(
                    slot: 0, enabled: true, activeDays: 127, startMinutes: 0, endMinutes: 1439, changes: [.enabled])),
            ["02a2cea22000017f00009f0503ff978b1e828836", "01a222d3b77a25443cc291be989dc841df1a8a75", "00a266"])
        try expectMatchesCapture(
            try #require(ChangeControlIQSettingsRequest(enabled: true, weightLbs: 150, totalDailyInsulinUnits: 75)),
            ["0157ca571e019600014b0127eaee1fe2a83a5338", "00578298cbe960ee83e35b3d3fde85b38d7eba"])
        // The same bytes through the weight-unit form: 1 is pounds.
        #expect(
            ChangeControlIQSettingsRequest(enabled: true, weight: 150, weightUnit: .pounds, totalDailyInsulinUnits: 75)?
                .cargo == [1, 150, 0, 1, 75, 1])
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weight: 68, weightUnit: .kilograms, totalDailyInsulinUnits: 75
            )?
            .cargo == [1, 68, 0, 2, 75, 1])
    }

    @Test func profileWritesMatchTheCaptures() throws {
        try expectMatchesCapture(
            try #require(
                CreateIDPRequest(
                    name: "testprofile", firstSegmentProfileCarbRatio: 3000, firstSegmentProfileBasalRate: 1000,
                    firstSegmentProfileTargetBG: 100, firstSegmentProfileISF: 2, profileInsulinDuration: 300,
                    timeSegmentBitmask: 31, bolusSettingsBitmask: 5, carbEntry: 1, idpSourceId: 0xFF)),
            [
                "03c9e6c93b7465737470726f66696c6500000000", "02c90000b80b00000000e803640002002c011f05",
                "01c9ff01b5483e20f4256e953cbe7320b25c5de0", "00c9f9e8fc891764dd51b865"
            ])
        try expectMatchesCapture(
            try #require(DeleteIDPRequest(idpId: 2, profileIndex: 1)),
            ["014dae4d1a0201c0493e208cb42b3ffcb6f3f0a9", "004de51d3ea637ac1b02df4cce79c8"])
        try expectMatchesCapture(
            try #require(SetActiveIDPRequest(idpId: 1, profileIndex: 1)),
            ["0119ec191a010165493e2009a33736acb3713492", "00199d7598653853bd78abd443ec3b"])
        try expectMatchesCapture(
            try #require(RenameIDPRequest(idpId: 1, profileIndex: 1, profileName: "testprofil2")),
            [
                "02d6a8d62b01017465737470726f66696c320000", "01d600000000e4483e2065ee618e7bd6a980f0a6",
                "00d60656ac383c1140bccf5a20be"
            ])
        try expectMatchesCapture(
            try #require(
                SetIDPSegmentRequest(
                    idpId: 1, profileIndex: 1, segmentIndex: 0, operationId: 0, profileStartTime: 0,
                    profileBasalRate: 2000, profileCarbRatio: 3000, profileTargetBG: 100, profileISF: 2, idpStatusId: 1)
            ),
            [
                "022daa2d29010100000000d007b80b0000640002", "012d00018f493e20e5c9cdb2d482ccc51cb25c03",
                "002dbc127447c7c401957f01"
            ])
        // Captured too, though no reply of a Mobi is on record for it (it stays an untested write).
        try expectMatchesCapture(
            try #require(
                SetIDPSettingsRequest(
                    idpId: 1, profileIndex: 1, profileInsulinDuration: 240, profileCarbEntry: 1, changeTypeId: 4)),
            ["0109ac091e0101f00001043d493e20068b9bf3e9", "0009a18a33a4d6cb387d989b15ea9fceda7fc7"])
    }

    @Test func limitAndPumpSettingWritesMatchTheCaptures() throws {
        try expectMatchesCapture(
            try SetMaxBolusLimitRequest(maxBolusMilliunits: 20000),
            ["016186611a204e92e14920c2f4aee8ca1b7d1960", "006175ffd49542eeb8c009ed2022f2"])
        try expectMatchesCapture(
            try SetMaxBasalLimitRequest(maxHourlyBasalMilliunits: 5000),
            ["017588751c881300003ee34920d580d42e829ec9", "00754d9fdc7a1f65f92b9b1f7c227bbb56"])
        try expectMatchesCapture(
            try #require(
                SetQuickBolusSettingsRequest(
                    enabled: false, increment: .insulinUnits, unitsIncrementMilliunits: 500,
                    carbsIncrementMilligrams: 2000, changeBitmask: 1)),
            ["0127d2271f0000f401d0070192b3f01f4553dc52", "0027653feef6a3f69bbed8a924ba965729772f31"])
        try expectMatchesCapture(
            try #require(SetPumpAlertSnoozeRequest(snoozeEnabled: true, snoozeDurationMins: 10)),
            ["0116d4161a010a0db76820eabe11bbaf518d5a06", "0016ef31958dafac47f38327cad7f7"])
        try expectMatchesCapture(
            try #require(
                SetPumpSoundsRequest(
                    quickBolusAnnunRaw: 0, generalAnnunRaw: 0, reminderAnnunRaw: 0, alertAnnunRaw: 0, alarmAnnunRaw: 0,
                    cgmAlertAnnunA: 0, cgmAlertAnnunB: 2, changeBitmaskRaw: 182)),
            ["0282e482210000000000000002b68abd68206095", "0182305a4bf21a40e5554d391ed6f3eaa0d63126", "00829bd3"])
    }

    // MARK: Untested: the layout Tandem's readable cargo class builds

    /// Each against its `…RequestCargo` (readable Java): one-byte booleans and enums, u16 and u32 LE, one-byte
    /// bitmasks.
    @Test func unrecordedWritesFollowTandemsCargoClasses() {
        // SetLowInsulinAlert: the threshold as one byte (`Short_ExtKt.toByteArray`).
        #expect(SetLowInsulinAlertRequest(insulinThreshold: 20)?.cargo == [20])
        // SetAutoOffAlert: enabled, u16 duration in hours, bitmask 0x03, as the app sends it.
        #expect(SetAutoOffAlertRequest(enabled: true, hours: 12)?.cargo == [1, 12, 0, 3])
        #expect(SetAutoOffAlertRequest(enableAutoOff: true, autoOffDuration: 24, bitmask: 3)?.cargo == [1, 24, 0, 3])
        // SetSiteChangeReminder: enabled, day count, u32 minutes since midnight, bitmask.
        #expect(
            SetSiteChangeReminderRequest(enable: true, dayCount: 3, timeOfDayMinutes: 480, bitmask: 7)?.cargo
                == [1, 3, 0xE0, 0x01, 0, 0, 7])
        // SetBGReminder: type, enabled, u16 threshold, u32 minutes, bitmask.
        #expect(
            SetBgReminderRequest(
                reminderType: 1, enabledBGReminder: true, reminderThreshold: 200, reminderMinutes: 90, bitmask: 3
            )?.cargo == [1, 1, 200, 0, 90, 0, 0, 0, 3])
        // SetMissedMealBolusReminder: index, enabled, u16 start, u16 end, days, bitmask.
        #expect(
            SetMissedMealBolusReminderRequest(
                reminderIndex: 2, enabledReminder: true, startTime: 660, endTime: 840, selectedDays: 62, bitmask: 15
            )?.cargo == [2, 1, 0x94, 0x02, 0x48, 0x03, 62, 15])
        // CGMHighLowAlert: u16 threshold, u16 repeat minutes, type, enabled, bitmask.
        #expect(
            CgmHighLowAlertRequest(
                alertType: 1, threshold: 250, repeatDurationMinutes: 60, enableAlert: true, bitmask: 7
            )?
            .cargo == [250, 0, 60, 0, 1, 1, 7])
        // CGMRiseFallAlert: type, enabled, rate, bitmask.
        #expect(CgmRiseFallAlertRequest(alertType: 0, enable: true, mgPerDl: 3, bitmask: 3)?.cargo == [0, 1, 3, 3])
        // CGMOutOfRangeAlert: enabled, minutes, bitmask.
        #expect(CgmOutOfRangeAlertRequest(enable: true, alertDelay: 20, bitmask: 3)?.cargo == [1, 20, 3])
        // SetCGMSensorType: the sensor type's ordinal.
        #expect(SetSensorTypeRequest(cgmSensorType: 2)?.cargo == [2])
        // SetIDPBolusSettings: profile id, index, u16 insulin duration (minutes), carb entry, change mask.
        #expect(
            SetIDPSettingsRequest(
                idpId: 1, profileIndex: 1, profileInsulinDuration: 240, profileCarbEntry: 1, changeTypeId: 4
            )?
            .cargo == [1, 1, 240, 0, 1, 4])
    }

    /// The typed forms refuse a value they would otherwise wrap.
    @Test func theTypedFormsRefuseOutOfRangeValues() {
        #expect(
            SetSleepScheduleRequest(
                slot: 0, enabled: true, activeDays: 127, startMinutes: 0, endMinutes: 1440, changes: [])
                == nil)
        #expect(
            SetSleepScheduleRequest(
                slot: 0, enabled: true, activeDays: 128, startMinutes: 0, endMinutes: 60, changes: [])
                == nil)
        func quick(_ units: Int, _ carbs: Int, mask: Int = 1) -> SetQuickBolusSettingsRequest? {
            SetQuickBolusSettingsRequest(
                enabled: true, increment: .insulinUnits, unitsIncrementMilliunits: units,
                carbsIncrementMilligrams: carbs, changeBitmask: mask)
        }
        // Only the steps Tandem's app offers: 0.5, 1, 2 or 5 U, and 2, 5, 10 or 15 g.
        #expect(quick(70000, 2000) == nil && quick(10000, 2000) == nil && quick(0, 2000) == nil)
        #expect(quick(750, 2000) == nil && quick(500, 1000) == nil && quick(500, 20000) == nil)
        #expect(quick(500, 2000, mask: 256) == nil)
        #expect(
            [500, 1000, 2000, 5000].allSatisfy { quick($0, 2000) != nil }
                && [2000, 5000, 10000, 15000].allSatisfy { quick(500, $0) != nil })
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weight: 68, weightUnit: .kilograms, totalDailyInsulinUnits: 40
            )?
            .weight == 68)
    }

    /// The pumpX2-form settings writes refuse what they used to wrap, and Auto-Off refuses pumpX2's minutes.
    @Test func theSettingsWritesRefuseWhatTheyWouldWrap() {
        // Auto-Off in hours, 5 to 24: pumpX2's 720 "minutes" for 12 h would be about 30 days.
        #expect(SetAutoOffAlertRequest(enableAutoOff: true, autoOffDuration: 720, bitmask: 3) == nil)
        #expect(SetAutoOffAlertRequest(enabled: true, hours: 4) == nil)
        #expect(SetAutoOffAlertRequest(enabled: true, hours: 25) == nil)
        #expect(SetAutoOffAlertRequest(enabled: true, hours: 5) != nil)
        // Control-IQ: a field the mask names is held to the app's range; one it doesn't name may also be 0
        // (not set), but nothing else outside that range.
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weightLbs: 150, totalDailyInsulinUnits: 0, changeMask: .weight)?
                .cargo == [1, 150, 0, 1, 0, 2])
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: false, weightLbs: 0, totalDailyInsulinUnits: 0, changeMask: .enabled)
                != nil)
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weightLbs: 0, totalDailyInsulinUnits: 40, changeMask: .totalDailyInsulin) != nil)
        #expect(
            ChangeControlIQSettingsRequest(enabled: true, weightLbs: 19, totalDailyInsulinUnits: 0, changeMask: .weight)
                == nil)
        // Out of the mask and out of range: a .delivery write would carry weight 1500 lb or a total of 250 U.
        #expect(ChangeControlIQSettingsRequest(enabled: true, weightLbs: 1500, totalDailyInsulinUnits: 0) == nil)
        #expect(ChangeControlIQSettingsRequest(enabled: true, weightLbs: 0, totalDailyInsulinUnits: 250) == nil)
        #expect(ChangeControlIQSettingsRequest(enabled: true, weightLbs: 1500, totalDailyInsulinUnits: 250) == nil)
        #expect(ChangeControlIQSettingsRequest(enabled: true, weightLbs: 19, totalDailyInsulinUnits: 4) == nil)
        #expect(
            ChangeControlIQSettingsRequest(enabled: true, weightLbs: 150, totalDailyInsulinUnits: 75, changeMask: [])
                != nil)
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weight: 200, weightUnit: .kilograms, totalDailyInsulinUnits: 0) == nil)
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weightLbs: 150, totalDailyInsulinUnits: 256, changeMask: .weight) == nil)
        #expect(
            ChangeControlIQSettingsRequest(
                enabled: true, weightLbs: 65536, totalDailyInsulinUnits: 40, changeMask: .totalDailyInsulin) == nil)
        // Control-IQ, all fields named: a total daily insulin of 300 was sent as 44 (300 & 0xFF); weight 70000 lb
        // wrapped too.
        let all: ChangeControlIQSettingsRequest.ChangeMask = [.enabled, .weight, .totalDailyInsulin]
        func ciq(_ weight: Int, _ tdi: Int, _ unit: ChangeControlIQSettingsRequest.WeightUnit = .pounds)
            -> ChangeControlIQSettingsRequest?
        {
            ChangeControlIQSettingsRequest(
                enabled: true, weight: weight, weightUnit: unit, totalDailyInsulinUnits: tdi, changeMask: all)
        }
        #expect(ciq(150, 300) == nil && ciq(70000, 40) == nil && ciq(19, 40) == nil && ciq(441, 40) == nil)
        #expect(ciq(150, 4) == nil && ciq(200, 40, .kilograms) == nil)
        #expect(ciq(440, 200) != nil && ciq(20, 5) != nil && ciq(199, 40, .kilograms) != nil)
        // Each field past its width, or an enum past Tandem's values.
        #expect(SetLowInsulinAlertRequest(insulinThreshold: 256) == nil)
        #expect(SetPumpAlertSnoozeRequest(snoozeEnabled: true, snoozeDurationMins: 256) == nil)
        #expect(CgmOutOfRangeAlertRequest(enable: true, alertDelay: 300, bitmask: 3) == nil)
        #expect(CgmRiseFallAlertRequest(alertType: 2, enable: true, mgPerDl: 3, bitmask: 3) == nil)
        #expect(CgmRiseFallAlertRequest(alertType: 0, enable: true, mgPerDl: 256, bitmask: 3) == nil)
        #expect(
            CgmHighLowAlertRequest(
                alertType: 0, threshold: 70000, repeatDurationMinutes: 30, enableAlert: true, bitmask: 7)
                == nil)
        #expect(
            CgmHighLowAlertRequest(
                alertType: 2, threshold: 250, repeatDurationMinutes: 30, enableAlert: true, bitmask: 7)
                == nil)
        #expect(
            SetBgReminderRequest(
                reminderType: 3, enabledBGReminder: true, reminderThreshold: 200, reminderMinutes: 90, bitmask: 3)
                == nil)
        #expect(
            SetBgReminderRequest(
                reminderType: 0, enabledBGReminder: true, reminderThreshold: 70000, reminderMinutes: 90, bitmask: 3)
                == nil)
        #expect(SetSiteChangeReminderRequest(enable: true, dayCount: 3, timeOfDayMinutes: 1440, bitmask: 7) == nil)
        #expect(SetSiteChangeReminderRequest(enable: true, dayCount: 256, timeOfDayMinutes: 480, bitmask: 7) == nil)
        #expect(
            SetMissedMealBolusReminderRequest(
                reminderIndex: 4, enabledReminder: true, startTime: 660, endTime: 840, selectedDays: 62, bitmask: 15)
                == nil)
        #expect(
            SetMissedMealBolusReminderRequest(
                reminderIndex: 0, enabledReminder: true, startTime: 660, endTime: 1440, selectedDays: 62, bitmask: 15)
                == nil)
        #expect(
            SetMissedMealBolusReminderRequest(
                reminderIndex: 0, enabledReminder: true, startTime: 660, endTime: 840, selectedDays: 128, bitmask: 15)
                == nil)
        #expect(
            SetPumpSoundsRequest(quickBolus: 5, bolus: 3, reminder: 3, alert: 3, alarm: 3, cgmProfile: 2, changes: [])
                == nil)
        #expect(
            SetPumpSoundsRequest(quickBolus: 3, bolus: 3, reminder: 3, alert: 3, alarm: 3, cgmProfile: 4, changes: [])
                == nil)
        #expect(
            SetPumpSoundsRequest(
                quickBolusAnnunRaw: 9, generalAnnunRaw: 0, reminderAnnunRaw: 0, alertAnnunRaw: 0, alarmAnnunRaw: 0,
                cgmAlertAnnunA: 0, cgmAlertAnnunB: 2, changeBitmaskRaw: 182) == nil)
    }

    /// The profile, mode, active-profile, sensor-type, quick-bolus and sleep-schedule writes refuse a value one
    /// past its field's width, or negative, where they wrapped before (a segment basal of 66000 mU/hr went as 464;
    /// SetModes(bitmap: 256) and SetSensorType(256) went as 0).
    @Test func theProfileAndModeWritesRefuseWhatTheyWouldWrap() {
        func segment(
            idp: Int = 1, index: Int = 0, segment: Int = 0, op: Int = 1, start: Int = 0, basal: Int = 1000,
            target: Int = 100, isf: Int = 2, status: Int = 31
        ) -> SetIDPSegmentRequest? {
            SetIDPSegmentRequest(
                idpId: idp, profileIndex: index, segmentIndex: segment, operationId: op, profileStartTime: start,
                profileBasalRate: basal, profileCarbRatio: 3000, profileTargetBG: target, profileISF: isf,
                idpStatusId: status)
        }
        // The basal may be at most the highest maximum basal limit, 15 U/hr.
        #expect(segment() != nil && segment(basal: 0) != nil && segment(basal: 15000) != nil)
        #expect(segment(basal: 15001) == nil && segment(basal: 0xFFFF) == nil)
        #expect(segment(basal: 66000) == nil && segment(basal: 0x10000) == nil && segment(basal: -1) == nil)
        #expect(segment(idp: 256) == nil && segment(index: 256) == nil && segment(segment: 256) == nil)
        #expect(segment(op: 256) == nil && segment(status: 256) == nil && segment(start: 0x10000) == nil)
        #expect(segment(target: 0x10000) == nil && segment(isf: 0x10000) == nil)

        func create(
            basal: Int = 700, duration: Int = 300, timeBits: Int = 31, carbEntry: Int = 1, source: Int = 0xFF
        ) -> CreateIDPRequest? {
            CreateIDPRequest(
                name: "Weekend", firstSegmentProfileCarbRatio: 8000, firstSegmentProfileBasalRate: basal,
                firstSegmentProfileTargetBG: 110, firstSegmentProfileISF: 40, profileInsulinDuration: duration,
                timeSegmentBitmask: timeBits, bolusSettingsBitmask: 5, carbEntry: carbEntry, idpSourceId: source)
        }
        #expect(create() != nil && create(basal: 15000) != nil)
        #expect(create(basal: 15001) == nil && create(basal: -1) == nil)
        #expect(create(duration: 0x10000) == nil && create(timeBits: 256) == nil)
        #expect(create(carbEntry: 256) == nil && create(source: 256) == nil && create(source: -1) == nil)

        #expect(
            DeleteIDPRequest(idpId: 256, profileIndex: 0) == nil && DeleteIDPRequest(idpId: 0, profileIndex: 256) == nil
        )
        #expect(RenameIDPRequest(idpId: 256, profileIndex: 0, profileName: "Night") == nil)
        #expect(
            SetIDPSettingsRequest(
                idpId: 1, profileIndex: 1, profileInsulinDuration: 0x10000, profileCarbEntry: 1, changeTypeId: 4)
                == nil)
        #expect(
            SetIDPSettingsRequest(
                idpId: 1, profileIndex: 1, profileInsulinDuration: 240, profileCarbEntry: 256, changeTypeId: 4)
                == nil)
        #expect(SetActiveIDPRequest(idpId: 256) == nil && SetActiveIDPRequest(idpId: 1, profileIndex: -1) == nil)
        #expect(SetModesRequest(bitmap: 256) == nil && SetModesRequest(bitmap: -1) == nil)
        #expect(SetModesRequest(bitmap: 1)?.cargo == [1])
        #expect(SetSensorTypeRequest(cgmSensorType: 256) == nil && SetSensorTypeRequest(cgmSensorType: -1) == nil)
        #expect(SetQuickBolusSettingsRequest(enabled: true, modeRaw: 256, magic: [0, 0, 0, 0, 0]) == nil)
        #expect(SetQuickBolusSettingsRequest(enabled: true, modeRaw: 1, magic: [0, 0, 0, 0]) == nil)
        #expect(SetSleepScheduleRequest(slot: 256, schedule: [1, 127, 0, 0, 0, 0], flag: 1) == nil)
        #expect(SetSleepScheduleRequest(slot: 0, schedule: [1, 127, 0, 0, 0, 0], flag: 256) == nil)
        #expect(SetSleepScheduleRequest(slot: 0, schedule: [1, 127, 0, 0, 0], flag: 1) == nil)
    }

    // MARK: Gating

    static let delivery: [any Message] = [
        SetTempRateRequest(), StopTempRateRequest(), SetModesRequest(), SetSleepScheduleRequest(),
        ChangeControlIQSettingsRequest(), CreateIDPRequest(), DeleteIDPRequest(), SetActiveIDPRequest(),
        RenameIDPRequest(), SetIDPSegmentRequest(), SetIDPSettingsRequest(), SetMaxBolusLimitRequest(),
        SetMaxBasalLimitRequest(), SetQuickBolusSettingsRequest(), SetAutoOffAlertRequest()
    ]
    static let settings: [any Message] = [
        SetPumpAlertSnoozeRequest(), SetPumpSoundsRequest(), SetLowInsulinAlertRequest(),
        SetSiteChangeReminderRequest(),
        SetBgReminderRequest(), SetMissedMealBolusReminderRequest(), CgmHighLowAlertRequest(),
        CgmRiseFallAlertRequest(), CgmOutOfRangeAlertRequest(), SetSensorTypeRequest()
    ]

    /// Every one goes to a Mobi only, at its own risk: `.delivery` for what changes insulin delivery, `.settings`
    /// for the rest. A pump of unknown model gets none.
    @Test func eachSettingsWriteIsMobiOnlyAtItsRisk() {
        for message in Self.delivery {
            #expect(message.operationRisk == .delivery, "\(type(of: message))")
        }
        for message in Self.settings {
            #expect(message.operationRisk == .settings, "\(type(of: message))")
        }
        func allowed(_ message: some Message, _ model: PumpModel?) -> Bool {
            SupportMatrix.isAllowedSignedWrite(message, on: model)
        }
        for message in Self.delivery + Self.settings {
            let onModel = [allowed(message, .mobi), allowed(message, .tslim), allowed(message, nil)]
            #expect(onModel == [true, false, false], "\(type(of: message))")
        }
    }

    /// The writes a real Mobi is on record accepting go as recorded writes; the rest as untested ones.
    @Test func recordedAndUntestedWritesAreTheEvidence() {
        let untested: Set<MessageKey> = [
            MessageKey(SetIDPSettingsRequest.self), MessageKey(SetLowInsulinAlertRequest.self),
            MessageKey(SetAutoOffAlertRequest.self), MessageKey(SetSiteChangeReminderRequest.self),
            MessageKey(SetBgReminderRequest.self), MessageKey(SetMissedMealBolusReminderRequest.self),
            MessageKey(CgmHighLowAlertRequest.self), MessageKey(CgmRiseFallAlertRequest.self),
            MessageKey(CgmOutOfRangeAlertRequest.self), MessageKey(SetSensorTypeRequest.self)
        ]
        func status(_ message: some Message) -> (SupportStatus, MessageKey) {
            (
                SupportMatrix().entry(for: message, unit: nil, model: .mobi, apiVersion: .mobi_v3_8).status,
                MessageKey(message)
            )
        }
        for message in Self.delivery + Self.settings {
            let (actual, key) = status(message)
            let expected: SupportStatus = untested.contains(key) ? .untested : .supported
            #expect(actual == expected, "\(type(of: message))")
        }
    }
}

/// Every settings write against the oracle: pumpX2 decodes our signed packets (checking CRC and HMAC) as the
/// message it names, with our cargo.
@Suite(.enabled(if: OracleRunner.isAvailable))
struct MobiParityWriteOracleTests {
    static let writes: [any Message] = {
        // swiftlint:disable:next force_try - fixed, valid arguments
        let tempRate = try! SetTempRateRequest(minutes: 30, percent: 120)
        let fixed: [any Message] = [
            tempRate, StopTempRateRequest(),
            SetModesRequest(mode: .sleepModeOn),
            SetSleepScheduleRequest(
                slot: 1, enabled: true, activeDays: 62, startMinutes: 1320, endMinutes: 420, changes: [.startTime])!,
            ChangeControlIQSettingsRequest(
                enabled: true, weight: 68, weightUnit: .kilograms, totalDailyInsulinUnits: 40)!,
            DeleteIDPRequest(idpId: 3, profileIndex: 2)!, SetActiveIDPRequest(idpId: 3, profileIndex: 2)!,
            SetIDPSegmentRequest(
                idpId: 3, profileIndex: 2, segmentIndex: 1, operationId: 1, profileStartTime: 360,
                profileBasalRate: 850,
                profileCarbRatio: 10000, profileTargetBG: 110, profileISF: 45, idpStatusId: 31)!,
            SetIDPSettingsRequest(
                idpId: 3, profileIndex: 2, profileInsulinDuration: 300, profileCarbEntry: 0, changeTypeId: 1)!,
            SetQuickBolusSettingsRequest(
                enabled: true, increment: .carbGrams, unitsIncrementMilliunits: 1000, carbsIncrementMilligrams: 5000,
                changeBitmask: 3)!,
            SetPumpAlertSnoozeRequest(snoozeEnabled: true, snoozeDurationMins: 20)!,
            SetPumpSoundsRequest(
                quickBolusAnnunRaw: 1, generalAnnunRaw: 2, reminderAnnunRaw: 3, alertAnnunRaw: 0, alarmAnnunRaw: 1,
                cgmAlertAnnunA: 2, cgmAlertAnnunB: 1, changeBitmaskRaw: 255)!,
            SetLowInsulinAlertRequest(insulinThreshold: 25)!,
            SetAutoOffAlertRequest(enabled: true, hours: 12)!,
            SetSiteChangeReminderRequest(enable: true, dayCount: 2, timeOfDayMinutes: 540, bitmask: 7)!,
            SetBgReminderRequest(
                reminderType: 0, enabledBGReminder: true, reminderThreshold: 70, reminderMinutes: 15, bitmask: 7)!,
            SetMissedMealBolusReminderRequest(
                reminderIndex: 1, enabledReminder: true, startTime: 420, endTime: 540, selectedDays: 127, bitmask: 15)!,
            CgmHighLowAlertRequest(
                alertType: 0, threshold: 70, repeatDurationMinutes: 30, enableAlert: true, bitmask: 7)!,
            CgmRiseFallAlertRequest(alertType: 1, enable: true, mgPerDl: 2, bitmask: 3)!,
            CgmOutOfRangeAlertRequest(enable: true, alertDelay: 30, bitmask: 3)!,
            SetSensorTypeRequest(cgmSensorType: 1)!
        ]
        var all = fixed
        // swiftlint:disable force_try - fixed, valid arguments
        all.append(try! SetMaxBolusLimitRequest(maxBolusMilliunits: 15000))
        all.append(try! SetMaxBasalLimitRequest(maxHourlyBasalMilliunits: 3000))
        // swiftlint:enable force_try
        if let create = CreateIDPRequest(
            name: "Weekend", firstSegmentProfileCarbRatio: 8000, firstSegmentProfileBasalRate: 700,
            firstSegmentProfileTargetBG: 110, firstSegmentProfileISF: 40, profileInsulinDuration: 300,
            timeSegmentBitmask: 31, bolusSettingsBitmask: 5, carbEntry: 1, idpSourceId: 0xFF)
        {
            all.append(create)
        }
        if let rename = RenameIDPRequest(idpId: 3, profileIndex: 2, profileName: "Night") { all.append(rename) }
        return all
    }()

    private func javaBytes(_ cargo: [UInt8]) -> String {
        "{" + cargo.map { String(Int8(bitPattern: $0)) }.joined(separator: ",") + "}"
    }

    @Test func everySettingsWriteDecodesAsItselfInTheOracle() throws {
        #expect(Self.writes.count == 25)
        for (i, message) in Self.writes.enumerated() {
            let packets = try Packetize.packetize(
                message, authenticationKey: Array(OracleRunner.testPairingCode.utf8), txId: UInt8(60 + i),
                pumpTimeSinceReset: OracleRunner.testPumpTimeSinceReset, actionsAffectingInsulinDeliveryEnabled: true
            ).map { Hex.encode($0.build()) }
            let decoded = try OracleRunner.parseRequest(packets: packets, pairingCode: OracleRunner.testPairingCode)
            let name = String(describing: type(of: message))
            #expect(decoded.hasPrefix(name + "["), "\(name): \(decoded)")
            #expect(decoded.contains("cargo=\(javaBytes(message.cargo))"), "\(name): \(decoded)")
        }
    }
}
