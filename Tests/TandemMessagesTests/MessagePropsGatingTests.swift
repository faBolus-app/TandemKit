import Testing
@testable import TandemMessages

/// The pump tags on the messages: which models each is for, and the API version it is expected from. What the
/// link does with them is in `RequestTests` and `ModelPolicyTests`.
@Suite struct MessagePropsGatingTests {

    /// Upstream marks these Mobi-only from API 3.5. The restriction must be the model tag, not the floor alone: a
    /// t:slim X2 has reported API 4.0, above it.
    @Test func mobiOnlyMessagesCarryTheModelTag() {
        let mobiOnly: [MessageProps] = [
            SetG6TransmitterIdRequest.props, DisconnectPumpRequest.props, SetSleepScheduleRequest.props
        ]
        for props in mobiOnly {
            #expect(props.supportedDevices == [.mobi], "op \(props.opCode)")
            #expect(props.minApi == .mobi_v3_5, "op \(props.opCode)")
        }
    }

    /// Reads that go to a t:slim too, so none may carry the Mobi tag. LastBolusStatus C is expected from API 3.1,
    /// CGM status C from 3.8 (pumpX2's floor), and CGM status B carries no floor.
    @Test func readsForBothModelsCarryNoModelTag() {
        #expect(LastBolusStatusV3Request.props.supportedDevices == nil)
        #expect(LastBolusStatusV3Request.props.minApi == .v3_1)
        #expect(CGMStatusCRequest.props.supportedDevices == nil)
        #expect(CGMStatusCRequest.props.minApi == .mobi_v3_8)
        #expect(CgmStatusV2Request.props.supportedDevices == nil)
        #expect(CgmStatusV2Request.props.minApi == nil)
    }

    /// ApiVersion ordering is major-then-minor (Comparable).
    @Test func apiVersionOrdering() {
        #expect(ApiVersion.v2_5 < ApiVersion.mobi_v3_5)
        #expect(ApiVersion.v3_2 < ApiVersion.v3_4)
        #expect(ApiVersion.mobi_v3_8 < ApiVersion.future)
        // swiftlint:disable:next identical_operands - checks that < is irreflexive
        #expect(!(ApiVersion.mobi_v3_5 < ApiVersion.mobi_v3_5))
    }

    // MARK: - The 22 commands the old bench floor blocked carry no API floor
    //
    // Upstream leaves all of them unannotated. Whether a pump answers one is now the support matrix's
    // question (per unit and firmware), and no signed write among them is ever sent.
    @Test func formerlyFlooredCommandsCarryNoApiFloor() {
        let props: [MessageProps] = [
            SetLowInsulinAlertRequest.props, SetAutoOffAlertRequest.props, ChangeControlIQSettingsRequest.props,
            UserInteractionRequest.props, SetMaxBolusLimitRequest.props, SetMaxBasalLimitRequest.props,
            PlaySoundRequest.props, SetPumpSoundsRequest.props, ChangeTimeDateRequest.props,
            LoadStatusRequest.props, ExtendedBolusStatusV2Request.props, TempRateStatusRequest.props,
            BasalIQStatusRequest.props, BasalIQSettingsRequest.props, BasalIQAlertInfoRequest.props,
            BleSoftwareInfoRequest.props, SecretMenuRequest.props, HistoryLogRequest.props,
            IDPSettingsRequest.props, IDPSegmentRequest.props, CreateHistoryLogRequest.props,
            StreamDataReadinessRequest.props
        ]
        #expect(props.count == 22)
        for p in props {
            #expect(p.minApi == nil)
        }
    }

    // MARK: - Auto-adjustment-mode reads carry the Control-IQ-era floor
    //
    // `HighestAamRequest` (op120) and `ActiveAamBitsRequest` (op146) are Control-IQ-era reads that
    // op-77 and tear the BLE link on an API-2.5 t:slim. Both carry `.mobi_v3_5`.
    @Test func aamReadsCarryTheControlIQEraFloor() {
        let aamReads: [MessageProps] = [
            HighestAamRequest.props,  // op120 — same AAM family as ActiveAamBits; floored together
            ActiveAamBitsRequest.props  // op146/0x92 — upstream minApi = MOBI_API_V3_5
        ]
        for props in aamReads {
            #expect(props.minApi == .mobi_v3_5)
            // No model tag: a Control-IQ t:slim at a high-enough API may support it.
            #expect(props.supportedDevices == nil)
        }
    }

    // MARK: - CONTROL_STREAM cartridge-fill state responses must be signed+stream
    //
    // Omitting `signed:`/`stream:` on 0xE1/0xE3/0xE5/0xE7/0xE9 silently skips HMAC verification
    // and the 24-byte auth-trailer strip — a forged cartridge-fill progress frame would decode as trusted.
    @Test func controlStreamStateResponsesAreSignedAndStream() {
        let props: [MessageProps] = [
            EnterChangeCartridgeModeStateStreamResponse.props,
            DetectingCartridgeStateStreamResponse.props,
            FillTubingStateStreamResponse.props,
            FillCannulaStateStreamResponse.props,
            ExitFillTubingModeStateStreamResponse.props
        ]
        for p in props {
            #expect(p.signed == true)
            #expect(p.stream == true)
        }
    }
}
