import Testing
@testable import TandemMessages

/// The trend comes from the pump's own `HomeScreenMirrorResponse.cgmTrendIconId`, which has an explicit
/// `noArrow` state, and never from `trendRate`; the rate itself must keep its sign.
@Suite struct TrendProvenanceTests {

    // MARK: The pump's own icon (authoritative)

    /// Ids match upstream `HomeScreenMirrorResponse.CGMTrendIcon`.
    @Test func pumpTrendIconMapsEveryDeclaredId() {
        let expected: [(Int, String)] = [
            (0, ""),  // NO_ARROW
            (1, "⇈"),  // DOUBLE_UP
            (2, "↑"),  // UP
            (3, "↗"),  // UP_RIGHT
            (4, "→"),  // FLAT
            (5, "↘"),  // DOWN_RIGHT
            (6, "↓"),  // DOWN
            (7, "⇊")  // DOUBLE_DOWN
        ]
        for (id, arrow) in expected {
            var cargo = [UInt8](repeating: 0, count: 9)
            cargo[0] = UInt8(id)
            let m = HomeScreenMirrorResponse(cargo: cargo)
            #expect(m.cgmTrendIconId == id)
            #expect(m.cgmTrendArrow == arrow, "icon id \(id) should render \(arrow.isEmpty ? "no arrow" : arrow)")
        }
    }

    /// An id the pump firmware might add later must degrade to "no arrow", never to a guessed direction.
    @Test func unknownPumpTrendIconRendersNoArrow() {
        for id: UInt8 in [14, 200, 255] {
            var cargo = [UInt8](repeating: 0, count: 9)
            cargo[0] = id
            let m = HomeScreenMirrorResponse(cargo: cargo)
            #expect(m.cgmTrendIcon == nil)
            #expect(m.cgmTrendArrow == "")
        }
    }

    // MARK: The V1 rate (op 35), used on older firmware that rejects the V2 request (op 192)

    /// Builds an 8-byte EGV V1 cargo: reading @4 (short), status @6, signed trend rate @7.
    private func egvV1(reading: Int, status: UInt8, rate: Int8) -> CurrentEGVGuiDataResponse {
        var cargo = [UInt8](repeating: 0, count: 8)
        let r = Bytes.firstTwoBytesLittleEndian(reading)
        cargo[4] = r[0]
        cargo[5] = r[1]
        cargo[6] = status
        cargo[7] = UInt8(bitPattern: rate)
        return CurrentEGVGuiDataResponse(cargo: cargo)
    }

    /// The V1 decoder read `trendRate` UNSIGNED (`Int(raw[7])`) while the reference sign-extends
    /// (Java `byte`), so a falling rate decoded as a large positive one.
    @Test func v1TrendRateIsSigned() {
        #expect(egvV1(reading: 300, status: 1, rate: -1).cgmReading == 300)
        #expect(egvV1(reading: 120, status: 1, rate: -1).trendRate == -1)
        #expect(egvV1(reading: 120, status: 1, rate: -30).trendRate == -30)
        #expect(egvV1(reading: 120, status: 1, rate: -30).trendRateMgDlPerMin == -3.0)
        // The exact misread the unsigned decode produced: 0xFF -> 255 -> +25.5 mg/dL/min.
        #expect(egvV1(reading: 120, status: 1, rate: -1).trendRate != 255)
    }
}
