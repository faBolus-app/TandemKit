import Testing
@testable import TandemMessages

/// The writes on the signed-write tables before the Mobi's settings writes: each refuses a value past its field's
/// width, a negative one included, where it wrapped before, and parsing a short request no longer stops the
/// process.
@Suite struct WriteWidthGuardTests {
    /// Each takes the widest value its field holds and refuses one more.
    @Test func eachRefusesAValuePastItsWidth() {
        #expect(StartDexcomG6SensorSessionRequest(sensorCode: 0xFFFF) != nil)
        #expect(StartDexcomG6SensorSessionRequest(sensorCode: 0x10000) == nil)
        #expect(StartDexcomG6SensorSessionRequest(sensorCode: -1) == nil)

        // A G7 code of 70000 went as 4464.
        #expect(SetDexcomG7PairingCodeRequest(pairingCode: 0xFFFF) != nil)
        #expect(SetDexcomG7PairingCodeRequest(pairingCode: 70000) == nil)
        #expect(SetDexcomG7PairingCodeRequest(pairingCode: -1) == nil)

        func carbs(_ grams: Int, unknown: Int = 1, id: Int = 1) -> RemoteCarbEntryRequest? {
            RemoteCarbEntryRequest(carbs: grams, unknown: unknown, pumpTimeSecondsSinceBoot: 0, bolusId: id)
        }
        #expect(carbs(0xFFFF, id: 0xFFFF) != nil)
        #expect(carbs(0x10000) == nil && carbs(-1) == nil && carbs(10, unknown: 256) == nil)
        #expect(carbs(10, id: 0x10000) == nil)

        func bg(_ value: Int, type: Int = 0, source: Int = 1, id: Int = 1) -> RemoteBgEntryRequest? {
            RemoteBgEntryRequest(
                bg: value, useForCgmCalibration: false, entryTypeId: type, sourceId: source,
                pumpTimeSecondsSinceBoot: 0, bolusId: id)
        }
        #expect(bg(0xFFFF, type: 0xFF, source: 0xFF, id: 0xFFFF) != nil)
        #expect(bg(0x10000) == nil && bg(-1) == nil && bg(120, type: 256) == nil)
        #expect(bg(120, source: 256) == nil && bg(120, id: 0x10000) == nil)
        #expect(
            RemoteBgEntryRequest(
                bg: 0x10000, useForCgmCalibration: false, isAutopopBg: true, pumpTimeSecondsSinceBoot: 0, bolusId: 1)
                == nil)

        // A bolus id past 16 bits would have named another bolus.
        #expect(CancelBolusRequest(bolusId: 0xFFFF)?.cargo == [0xFF, 0xFF, 0, 0])
        #expect(CancelBolusRequest(bolusId: 0x10001) == nil && CancelBolusRequest(bolusId: -1) == nil)
        #expect(BolusPermissionReleaseRequest(bolusID: 0xFFFF)?.cargo == [0xFF, 0xFF, 0, 0])
        #expect(BolusPermissionReleaseRequest(bolusID: 0x10000) == nil)
        #expect(BolusPermissionReleaseRequest(bolusID: 1, reserve: 0x10000) == nil)

        // Written so it builds where Int is 32 bits: the largest id and one past it exist only on 64-bit.
        if let largest = Int(exactly: UInt32.max) {
            #expect(
                DismissNotificationRequest(kind: .alert, notificationId: largest)?.cargo == [
                    0xFF, 0xFF, 0xFF, 0xFF, 1, 0
                ])
        }
        if let pastWidth = Int(exactly: UInt64(UInt32.max) + 1) {
            #expect(DismissNotificationRequest(kind: .alert, notificationId: pastWidth) == nil)
        }
        #expect(
            DismissNotificationRequest(kind: .alert, notificationId: Int(Int32.max))?.cargo == [
                0xFF, 0xFF, 0xFF, 0x7F, 1, 0
            ])
        #expect(DismissNotificationRequest(kind: .alert, notificationId: -1) == nil)
        #expect(DismissNotificationRequest(kind: .alert, notificationId: Int.min) == nil)
    }

    /// The bytes are unchanged for every value the writes take.
    @Test func theBytesAreUnchangedForWhatFits() {
        #expect(CancelBolusRequest(bolusId: 10650)?.cargo == [0x9A, 0x29, 0, 0])
        #expect(SetDexcomG7PairingCodeRequest(pairingCode: 3546)?.cargo == [0xDA, 0x0D, 0, 0, 0, 0, 0, 0])
        #expect(
            RemoteCarbEntryRequest(carbs: 30, pumpTimeSecondsSinceBoot: 1, bolusId: 7)?.cargo
                == [30, 0, 1, 1, 0, 0, 0, 7, 0])
        #expect(DismissNotificationRequest(kind: .alert, notificationId: 9)?.cargo == [9, 0, 0, 0, 1, 0])
    }

    /// Parsing a short request keeps its bytes and reads no field, where it stopped the process.
    @Test func parsingAShortRequestDoesNotStopTheProcess() {
        var cancel = CancelBolusRequest()
        cancel.parse([1])
        #expect(cancel.cargo == [1] && cancel.bolusId == 0)
        var release = BolusPermissionReleaseRequest()
        release.parse([1, 2])
        #expect(release.cargo == [1, 2] && release.bolusID == 0)
        var initiate = InitiateBolusRequest()
        initiate.parse([1, 2, 3])
        #expect(initiate.cargo == [1, 2, 3] && initiate.bolusID == 0)
        var dismiss = DismissNotificationRequest()
        dismiss.parse([1, 2])
        #expect(dismiss.notificationId == 0)
        // An id of 2^31 or more parses without stopping the process: itself where Int is 64 bits, -1 where 32.
        var large = DismissNotificationRequest()
        large.parse([0xFF, 0xFF, 0xFF, 0xFF, 1, 0])
        #expect(large.notificationId == Int(exactly: UInt32.max) ?? -1)
        #expect(large.cargo == [0xFF, 0xFF, 0xFF, 0xFF, 1, 0] && large.kind == .alert)
    }
}
