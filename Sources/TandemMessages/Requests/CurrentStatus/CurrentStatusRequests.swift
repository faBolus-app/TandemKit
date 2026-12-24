import Foundation

/// Empty-cargo status-read requests on the CURRENT_STATUS characteristic. These are the
/// read-only messages the host/harness sends to poll pump state; each has no parameters and
/// a paired response at `opCode + 1`. Ports of the corresponding
/// `request/currentStatus/*Request` classes.
///
/// Byte-parity with the oracle is covered in OracleParityTests.
public protocol EmptyCurrentStatusRequest: Message {
    init(emptyCargo: Void)
}

public extension EmptyCurrentStatusRequest {
    init() { self.init(emptyCargo: ()) }
    mutating func parse(_ raw: [UInt8]) {
        // Request messages are only serialized; empty cargo is expected.
        cargo = raw
    }
}

/// Generates an empty-cargo CURRENT_STATUS request type. `op` is the request opcode; the
/// response opcode is `op &+ 1` by the even/odd convention.
private func statusProps(
    _ op: UInt8,
    supportedDevices: [PumpModel]? = nil,
    minApi: ApiVersion? = nil
) -> MessageProps {
    // Device/API gating is additive-optional: the two trailing args default to nil = unrestricted,
    // so every un-annotated status read stays universally sendable and byte-identical.
    MessageProps(
        opCode: op, size: 0, type: .request,
        characteristic: .currentStatus, responseOpCode: op &+ 1,
        supportedDevices: supportedDevices, minApi: minApi)
}

// Each type is a thin struct: opcode + empty cargo. `init(emptyCargo:)` satisfies the
// protocol extension's `init()`.
public struct ControlIQIOBRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(108)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct NonControlIQIOBRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(38)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct InsulinStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(36)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CurrentBatteryV2Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(0x90, minApi: .v2_5)  // -112
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CurrentBasalStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(40)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct HomeScreenMirrorRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(56)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct PumpVersionRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(84)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct TimeSinceResetRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(54)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CurrentBolusStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(44)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct LastBolusStatusV2Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(0xA4, minApi: .v2_5)  // -92
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct ControlIQInfoV2Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(0xB2)  // -78
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct LastBGRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(50)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CurrentEgvGuiDataV2Request: EmptyCurrentStatusRequest {
    // -64; response 0xC1 (193). V2; upstream minApi API_FUTURE
    public static let props = statusProps(0xC0, minApi: .future)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct PumpGlobalsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(86)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct PumpSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(82)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct BolusCalcDataSnapshotRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(114, minApi: .v2_5)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct AlertStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(68)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct AlarmStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(70)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct MalfunctionStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(118)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}

// A1 read batch: profile overview + safety limits (all empty-cargo CURRENT_STATUS reads).
public struct ProfileStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(62)  // response 63
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CurrentActiveIdpValuesRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0x96)  // -106; response 0x97 (151)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct GlobalMaxBolusSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0x8C)  // -116; response 0x8D (141)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct BasalLimitSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0x8A)  // -118; response 0x8B (139)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct ControlIQInfoV1Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(104)  // response 105
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct PumpFeaturesV1Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(78)  // response 79
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct LoadStatusRequest: EmptyCurrentStatusRequest {
    // response 21; CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
    public static let props = statusProps(20)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct ExtendedBolusStatusV2Request: EmptyCurrentStatusRequest {
    // -74; response 0xB7 (183); CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
    public static let props = statusProps(0xB6)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CGMStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(80)  // response 81
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CgmStatusV2Request: EmptyCurrentStatusRequest {
    // CGM status B (190 -> 191). For a t:slim at API 3.2 or later, or after a G7 grace-period alert at any API
    // below 4.1; when to send it is the caller's choice. For a Mobi, unless it takes status C; never the original
    // form (op 80). The 20-byte layout is pumpX2's, for both models.
    public static let props = statusProps(0xBE)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CGMStatusCRequest: EmptyCurrentStatusRequest {
    // CGM status C (204 -> 205): status B with the sensor warm-up appended. For use in place of B when the pump
    // reports dynamic CGM warm-up (`PumpFeaturesV2Response.dynamicCGMWarmupSupported`), expected from pump API
    // 4.1 (not confirmed on a pump). pumpX2 gates it at Mobi API 3.8.
    public static let props = statusProps(0xCC, minApi: .mobi_v3_8)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}
public struct CGMHardwareInfoRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(96)  // response 97
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { self.cargo = [] }
}

// Remaining empty-cargo reads (software info, Basal-IQ, CGM alert-settings reads, misc).
public struct CurrentBatteryV1Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(52)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct CurrentEGVGuiDataRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(34)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct ExtendedBolusStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(46)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct LastBolusStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(48)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct LastBolusStatusV3Request: EmptyCurrentStatusRequest {
    // For a t:slim at API 3.1 or later (LastBolusStatusV2 at 2.2 or later), and for any Mobi. Whether a
    // t:slim answers it is unverified until a bench read.
    public static let props = statusProps(0xBA, minApi: .v3_1)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct TempRateRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(42)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct TempRateStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(30)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }  // CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
}
public struct RemindersRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(88)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct ControlIQSleepScheduleRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(106)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct BasalIQStatusRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(112)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }  // CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
}
public struct BasalIQSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(98)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }  // CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
}
public struct BasalIQAlertInfoRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(102)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }  // CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
}
public struct CGMGlucoseAlertSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(90)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct CGMRateAlertSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(92)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct CGMOORAlertSettingsRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(94)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct BleSoftwareInfoRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0x88)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }  // CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
}
public struct GetG6TransmitterHardwareInfoRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0xC4)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct GetSavedG7PairingCodeRequest: EmptyCurrentStatusRequest {
    // pumpX2 reads op 116 as the saved G7 pairing code; on a Mobi it may be the snooze-settings read instead.
    // The reply means one or the other on a Mobi, and nothing settles which, so the Mobi's link policy
    // (`ModelLinkPolicy.refused`) doesn't send it to one; a Mobi gets `SnoozeSettingsRequest` on 116 instead.
    // Any other pump gets it as before.
    public static let props = statusProps(116)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct HighestAamRequest: EmptyCurrentStatusRequest {
    // op120 → response 121. Auto-adjustment-mode (AAM) read. Upstream carries no floor; this is the floor of its
    // sibling `ActiveAamBitsRequest`, since AAM is a Control-IQ-era capability. No `[.mobi]` tag, which
    // `MessagePropsGatingTests.aamReadsCarryTheControlIQEraFloor()` asserts: a Control-IQ t:slim at a high-enough
    // API may support it, and upstream doesn't mark it Mobi-only. The floor doesn't stop the link sending it (see
    // `MessageProps`). An earlier app's polling drew op-77 and a link drop on a Control-IQ-off t:slim X2 at API 2.5,
    // though that pump answered it on the bench (`SupportMatrix.classEvidence`).
    public static let props = statusProps(120, minApi: .mobi_v3_5)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct LocalizationRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0xA6)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct PumpVersionBRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0x84)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}
public struct SecretMenuRequest: EmptyCurrentStatusRequest {
    public static let props = statusProps(0xBC)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }  // CONSERVATIVE/UNVERIFIED bench floor (T-1 op-77, >2.5 only)
}
/// PumpStatus (op 110); pumpX2 names it UnknownMobiOpcode110Request. A real Mobi's reply is captured
/// (`PumpStatusResponse`).
public struct UnknownMobiOpcode110Request: EmptyCurrentStatusRequest {
    public static let props = statusProps(110, supportedDevices: [.mobi], minApi: .mobi_v3_5)
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }
}

/// The snooze settings (op 116 → 117). pumpX2 has op 116 as the saved G7 pairing code
/// (`GetSavedG7PairingCodeRequest`), which the t:slim keeps and the Mobi never gets; this is taken as the
/// Mobi's meaning, sent only to a Mobi. No record of a real Mobi answering it: on a Mobi it starts
/// untested, so the link sends it as a careful probe.
public struct SnoozeSettingsRequest: EmptyCurrentStatusRequest, SharedOpcodeRequest {
    public static let props = statusProps(116, supportedDevices: [.mobi])
    public var cargo: [UInt8] = []
    public init(emptyCargo: Void = ()) { cargo = [] }

    /// The parser decodes op 117 as `GetSavedG7PairingCodeResponse`; a reply to this request is the snooze
    /// settings in the same two bytes.
    public static func ownReply(from parsed: any Message) -> any Message {
        parsed is GetSavedG7PairingCodeResponse ? SnoozeSettingsResponse(cargo: parsed.cargo) : parsed
    }
}

/// The name used here for op 110.
public typealias PumpStatusRequest = UnknownMobiOpcode110Request
