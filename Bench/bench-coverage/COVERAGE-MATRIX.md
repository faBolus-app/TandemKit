# TandemKit bench command-coverage matrix

_Generated 2026-12-17T00:00:00Z · schema v1 · 654 recorded cells across 3 session config(s)._

This matrix accumulates ACROSS bench sessions. Each session fills only the cells its hardware config (pump model × firmware × cartridge × CGM) allows; the rest stay `deferred` (coverable later) or `n/a` (another model's matrix). A delivery cell PASSES only when the pump's OWN history-log read-back equals the requested units.

## Summary (rolled up per model × firmware × command)

| state | count |
|---|---|
| `pass` | 47 |
| `gap` | 43 |
| `notApplicable` | 73 |
| `deferred` | 73 |
| `untested` | 158 |

## Coverage by session config

| model | firmware | command | lane | best | detail |
|---|---|---|---|---|---|
| mobi | API 3.8 | `ActivateShelfModeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| mobi | API 3.8 | `ActiveAamBitsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `AdditionalBolusRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| mobi | API 3.8 | `AlarmStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `AlertStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `ApiVersionRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BasalIQAlertInfoRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BasalIQSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BasalIQStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BasalLimitSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BleSoftwareInfoRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BolusCalcDataSnapshotRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `BolusPermissionChangeReasonRequest` | read | ⏳ `deferred` | needs mobi firmware on API ≥ 99.99 |
| mobi | API 3.8 | `BolusPermissionReleaseRequest` | signedWrite | 🚫 `gap` | restore-half of the BolusPermissionRequest reversible pair — recorded when that pair runs behind the saline gate |
| mobi | API 3.8 | `BolusPermissionRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `CGMAlertStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CGMGlucoseAlertSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CGMHardwareInfoRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CGMOORAlertSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CGMRateAlertSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CGMStatusCRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CGMStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CancelBolusRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `CentralChallengeRequest` | pairing | ⏳ `deferred` | needs a legacyV1-pairing session |
| mobi | API 3.8 | `CgmHighLowAlertRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke CGM-alert read↔write mapping (CGM session) |
| mobi | API 3.8 | `CgmOutOfRangeAlertRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke CGM-alert read↔write mapping (CGM session) |
| mobi | API 3.8 | `CgmRiseFallAlertRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke CGM-alert read↔write mapping (CGM session) |
| mobi | API 3.8 | `CgmStatusV2Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CgmSupportPackageStatusRequest` | read | ⏳ `deferred` | needs mobi firmware on API ≥ 99.99 |
| mobi | API 3.8 | `ChangeControlIQSettingsRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `ChangeTimeDateRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `CommonSoftwareInfoRequest` | read | ⏳ `deferred` | needs mobi firmware on API ≥ 99.99 |
| mobi | API 3.8 | `ControlIQIOBRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `ControlIQInfoV1Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `ControlIQInfoV2Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `ControlIQSleepScheduleRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CreateHistoryLogRequest` | read | ➖ `notApplicable` | never sent — one of Tandem's developer-menu writes, which the bench doesn't turn on |
| mobi | API 3.8 | `CreateIDPRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `CurrentActiveIdpValuesRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CurrentBasalStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CurrentBatteryV1Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CurrentBatteryV2Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CurrentBolusStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CurrentEGVGuiDataRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `CurrentEgvGuiDataV2Request` | read | ⏳ `deferred` | needs mobi firmware on API ≥ 99.99 |
| mobi | API 3.8 | `DeleteIDPRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `DisconnectPumpRequest` | signedWrite | 🚫 `gap` | MANUAL — force-disconnects the BLE session — drops the link the sweep needs; owner decides at the bench, never auto-fired |
| mobi | API 3.8 | `DismissNotificationRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a live notificationId/kind captured from an active alert/CGM-alert/reminder status read first — no safe way to synthesize one without an existing notification |
| mobi | API 3.8 | `EnterChangeCartridgeModeRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `EnterFillTubingModeRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `ExitChangeCartridgeModeRequest` | signedWrite | 🚫 `gap` | restore-half of the EnterChangeCartridgeModeRequest reversible pair — recorded when that pair runs behind the saline gate |
| mobi | API 3.8 | `ExitFillTubingModeRequest` | signedWrite | 🚫 `gap` | restore-half of the EnterFillTubingModeRequest reversible pair — recorded when that pair runs behind the saline gate |
| mobi | API 3.8 | `ExtendedBolusStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `ExtendedBolusStatusV2Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `FactoryResetBRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| mobi | API 3.8 | `FactoryResetRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| mobi | API 3.8 | `FillCannulaRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `GetG6TransmitterHardwareInfoRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `GetSavedG7PairingCodeRequest` | read | ➖ `notApplicable` | never sent to a mobi — the link refuses it (the opcode means something else there) |
| mobi | API 3.8 | `GlobalMaxBolusSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `HighestAamRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `HistoryLogRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `HistoryLogStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `HomeScreenMirrorRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `IDPSegmentRequest` | read | ⏳ `deferred` | needs a profile ID from a ProfileStatus reply — the generic sweep can't build it |
| mobi | API 3.8 | `IDPSettingsRequest` | read | ⏳ `deferred` | needs a profile ID from a ProfileStatus reply — the generic sweep can't build it |
| mobi | API 3.8 | `InitiateBolusRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `InsulinStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `Jpake1aRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| mobi | API 3.8 | `Jpake1bRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| mobi | API 3.8 | `Jpake2Request` | pairing | • `untested` | exercisable (lane: pairing) |
| mobi | API 3.8 | `Jpake3SessionKeyRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| mobi | API 3.8 | `Jpake4KeyConfirmationRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| mobi | API 3.8 | `LastBGRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `LastBolusStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `LastBolusStatusV2Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `LastBolusStatusV3Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `LoadStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `LocalizationRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `MalfunctionStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `NonControlIQIOBRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PlaySoundRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `PrimeTubingSuspendRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — only meaningful during an active tubing prime; drive within the fill-tubing workflow |
| mobi | API 3.8 | `ProfileStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PumpChallengeRequest` | pairing | ⏳ `deferred` | needs a legacyV1-pairing session |
| mobi | API 3.8 | `PumpFeaturesV1Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PumpFeaturesV2Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PumpGlobalsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PumpSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PumpVersionBRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `PumpVersionRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `ReminderStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `RemindersRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `RemoteBgEntryRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `RemoteCarbEntryRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `RenameIDPRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `ResumePumpingRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `SecretMenuRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `SendTipsControlGenericTestRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| mobi | API 3.8 | `SetActiveIDPRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `SetAutoOffAlertRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — PumpSettings exposes enabled+duration but not the write's bitmask byte — no clean no-op re-apply |
| mobi | API 3.8 | `SetBgReminderRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke Reminders read↔write mapping |
| mobi | API 3.8 | `SetDexcomG7PairingCodeRequest` | signedWrite | 🚫 `gap` | MANUAL — changes the G7 pairing code — disrupts the sensor pairing; owner decides at the bench, never auto-fired |
| mobi | API 3.8 | `SetG6TransmitterIdRequest` | signedWrite | 🚫 `gap` | MANUAL — changes the paired CGM transmitter id — disrupts the sensor pairing; owner decides at the bench, never auto-fired |
| mobi | API 3.8 | `SetIDPSegmentRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — edits a live profile segment; capture/restore via IDPSegment is bespoke + profile-mutating |
| mobi | API 3.8 | `SetIDPSettingsRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — edits live profile settings; capture/restore via IDPSettings is bespoke + profile-mutating |
| mobi | API 3.8 | `SetLowInsulinAlertRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `SetMaxBasalLimitRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `SetMaxBolusLimitRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| mobi | API 3.8 | `SetMissedMealBolusReminderRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke Reminders read↔write mapping |
| mobi | API 3.8 | `SetModesRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `SetPumpAlertSnoozeRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — no read-back for the snooze setting to capture/restore |
| mobi | API 3.8 | `SetPumpSoundsRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke PumpGlobals annunciation read↔write mapping |
| mobi | API 3.8 | `SetQuickBolusSettingsRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs the opaque 5-byte magic echoed from a prior read; bespoke mapping |
| mobi | API 3.8 | `SetSensorTypeRequest` | signedWrite | 🚫 `gap` | MANUAL — switches the CGM sensor type — disrupts the active sensor; owner decides at the bench, never auto-fired |
| mobi | API 3.8 | `SetSiteChangeReminderRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke Reminders read↔write mapping |
| mobi | API 3.8 | `SetSleepScheduleRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a bespoke ControlIQSleepSchedule read↔write mapping |
| mobi | API 3.8 | `SetTempRateRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `SnoozeSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `StartDexcomG6SensorSessionRequest` | signedWrite | 🚫 `gap` | MANUAL — starts a CGM sensor session — disrupts an in-progress sensor; owner decides at the bench, never auto-fired |
| mobi | API 3.8 | `StopDexcomCGMSensorSessionRequest` | signedWrite | 🚫 `gap` | MANUAL — stops the CGM sensor session — disrupts an in-progress sensor; owner decides at the bench, never auto-fired |
| mobi | API 3.8 | `StopTempRateRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `StreamDataPreflightRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| mobi | API 3.8 | `StreamDataReadinessRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `SuspendPumpingRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| mobi | API 3.8 | `TempRateRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `TempRateStatusRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `TimeSinceResetRequest` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `UnknownMobiOpcode110Request` | read | • `untested` | exercisable (lane: read) |
| mobi | API 3.8 | `UserInteractionRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| tslim | API 2.5 | `ActivateShelfModeRequest` | signedWrite | 🚫 `gap` | MANUAL — activates shelf/storage mode — takes the pump offline; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `ActiveAamBitsRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 3.5 |
| tslim | API 2.5 | `AdditionalBolusRequest` | delivery | ⏳ `deferred` | needs a cartridge (saline) session on tslim |
| tslim | API 2.5 | `AlarmStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `AlertStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `ApiVersionRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `BasalIQAlertInfoRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `BasalIQSettingsRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `BasalIQStatusRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `BasalLimitSettingsRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `BleSoftwareInfoRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `BolusCalcDataSnapshotRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `BolusPermissionChangeReasonRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 2.5 | `BolusPermissionReleaseRequest` | signedWrite | 🚫 `gap` | restore-half of the BolusPermissionRequest reversible pair — recorded when that pair runs behind the saline gate |
| tslim | API 2.5 | `BolusPermissionRequest` | signedWrite | ⏳ `deferred` | signed permission ACCEPTED but not granted this session (likely needs a cartridge) — deferred, retest T-2 |
| tslim | API 2.5 | `CGMGlucoseAlertSettingsRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CGMGlucoseAlertSettingsRequest·no-cgm-probe` | read | ✅ `pass` | no-CGM probe: pump ANSWERED (typed response parsed) — command works without a sensor (returns a no-sensor state) |
| tslim | API 2.5 | `CGMHardwareInfoRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CGMHardwareInfoRequest·no-cgm-probe` | read | ✅ `pass` | no-CGM probe: pump ANSWERED (typed response parsed) — command works without a sensor (returns a no-sensor state) |
| tslim | API 2.5 | `CGMOORAlertSettingsRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CGMOORAlertSettingsRequest·no-cgm-probe` | read | ✅ `pass` | no-CGM probe: pump ANSWERED (typed response parsed) — command works without a sensor (returns a no-sensor state) |
| tslim | API 2.5 | `CGMRateAlertSettingsRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CGMRateAlertSettingsRequest·no-cgm-probe` | read | ✅ `pass` | no-CGM probe: pump ANSWERED (typed response parsed) — command works without a sensor (returns a no-sensor state) |
| tslim | API 2.5 | `CGMStatusRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CGMStatusRequest·no-cgm-probe` | read | ✅ `pass` | no-CGM probe: pump ANSWERED (typed response parsed) — command works without a sensor (returns a no-sensor state) |
| tslim | API 2.5 | `CancelBolusRequest` | signedWrite | ✅ `pass` | signed cancel NACKed as expected (no active bolus) |
| tslim | API 2.5 | `CentralChallengeRequest` | pairing | ✅ `pass` | paired via legacyV1 this session |
| tslim | API 2.5 | `CgmHighLowAlertRequest` | signedWrite | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CgmOutOfRangeAlertRequest` | signedWrite | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CgmRiseFallAlertRequest` | signedWrite | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CgmStatusV2Request` | read | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `CgmSupportPackageStatusRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 2.5 | `ChangeControlIQSettingsRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `ChangeTimeDateRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `CommonSoftwareInfoRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 2.5 | `ControlIQIOBRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `ControlIQInfoV1Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `ControlIQInfoV2Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `ControlIQSleepScheduleRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `CreateHistoryLogRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `CreateIDPRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `CurrentActiveIdpValuesRequest` | read | ✅ `pass` | read + raw targetBg cargo logged |
| tslim | API 2.5 | `CurrentBasalStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `CurrentBatteryV1Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `CurrentBatteryV2Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `CurrentBolusStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `CurrentEGVGuiDataRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `CurrentEGVGuiDataRequest·no-cgm-probe` | read | ✅ `pass` | no-CGM probe: pump ANSWERED (typed response parsed) — command works without a sensor (returns a no-sensor state) |
| tslim | API 2.5 | `CurrentEgvGuiDataV2Request` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 2.5 | `DeleteIDPRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `DisconnectPumpRequest` | signedWrite | ⏳ `deferred` | needs tslim firmware on API ≥ 3.5 |
| tslim | API 2.5 | `EnterChangeCartridgeModeRequest` | delivery | ⏳ `deferred` | needs a cartridge (saline) session on tslim |
| tslim | API 2.5 | `EnterFillTubingModeRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `ExitChangeCartridgeModeRequest` | signedWrite | 🚫 `gap` | restore-half of the EnterChangeCartridgeModeRequest reversible pair — recorded when that pair runs behind the saline gate |
| tslim | API 2.5 | `ExitFillTubingModeRequest` | signedWrite | 🚫 `gap` | restore-half of the EnterFillTubingModeRequest reversible pair — recorded when that pair runs behind the saline gate |
| tslim | API 2.5 | `ExtendedBolusStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `ExtendedBolusStatusV2Request` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `FactoryResetBRequest` | signedWrite | 🚫 `gap` | MANUAL — ERASES the pump to factory state (B variant) — irreversible; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `FactoryResetRequest` | signedWrite | 🚫 `gap` | MANUAL — ERASES the pump to factory state — irreversible; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `FillCannulaRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `GetG6TransmitterHardwareInfoRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `GetG6TransmitterHardwareInfoRequest·no-cgm-probe` | read | ⏳ `deferred` | no-CGM probe: send rejected/dropped this session (op-77 or link drop) — deferred, not a hard fail |
| tslim | API 2.5 | `GetSavedG7PairingCodeRequest` | read | ⏳ `deferred` | needs a CGM-present session (PUMP_CGM_PRESENT=1) |
| tslim | API 2.5 | `GetSavedG7PairingCodeRequest·no-cgm-probe` | read | ⏳ `deferred` | no-CGM probe: send rejected/dropped this session (op-77 or link drop) — deferred, not a hard fail |
| tslim | API 2.5 | `GlobalMaxBolusSettingsRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `HighestAamRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `HistoryLogRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `HistoryLogStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `HomeScreenMirrorRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `IDPSegmentRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `IDPSettingsRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `InitiateBolusRequest` | delivery | ⏳ `deferred` | needs a cartridge (saline) session on tslim |
| tslim | API 2.5 | `InitiateBolusRequest·no-cartridge-reject` | delivery | ⏳ `deferred` | permission exchange produced no clean response this session (link churn) — deferred, retry |
| tslim | API 2.5 | `InsulinStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `Jpake1aRequest` | pairing | ⏳ `deferred` | needs a session on API ≥ 3.2 (JPAKE firmware) |
| tslim | API 2.5 | `Jpake1bRequest` | pairing | ⏳ `deferred` | needs a session on API ≥ 3.2 (JPAKE firmware) |
| tslim | API 2.5 | `Jpake2Request` | pairing | ⏳ `deferred` | needs a session on API ≥ 3.2 (JPAKE firmware) |
| tslim | API 2.5 | `Jpake3SessionKeyRequest` | pairing | ⏳ `deferred` | needs a session on API ≥ 3.2 (JPAKE firmware) |
| tslim | API 2.5 | `Jpake4KeyConfirmationRequest` | pairing | ⏳ `deferred` | needs a session on API ≥ 3.2 (JPAKE firmware) |
| tslim | API 2.5 | `LastBGRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `LastBolusStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `LastBolusStatusV2Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `LastBolusStatusV3Request` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 3.5 |
| tslim | API 2.5 | `LoadStatusRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `LocalizationRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `MalfunctionStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `NonControlIQIOBRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PlaySoundRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `PrimeTubingSuspendRequest` | signedWrite | 🚫 `gap` | context step inside the EnterFillTubingModeRequest workflow — recorded when that (saline-gated) workflow runs |
| tslim | API 2.5 | `ProfileStatusRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PumpChallengeRequest` | pairing | ✅ `pass` | paired via legacyV1 this session |
| tslim | API 2.5 | `PumpFeaturesV1Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PumpFeaturesV2Request` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PumpGlobalsRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PumpSettingsRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PumpVersionBRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `PumpVersionRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `RemindersRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `RemoteBgEntryRequest` | signedWrite | ✅ `pass` | benign BG entry accepted (no recalibration; appends a non-therapy entry) |
| tslim | API 2.5 | `RemoteCarbEntryRequest` | signedWrite | ✅ `pass` | benign 0 g carb entry accepted (appends a non-therapy history entry) |
| tslim | API 2.5 | `RenameIDPRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `ResumePumpingRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `SecretMenuRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SendTipsControlGenericTestRequest` | signedWrite | 🚫 `gap` | MANUAL — undocumented internal test op — effect unknown; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `SetActiveIDPRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `SetAutoOffAlertRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SetBgReminderRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — Reminders exposes only the high/low BG thresholds, NOT the per-reminder enabled/minutes/type the write sets, so a no-op cannot be verified for the functional fields |
| tslim | API 2.5 | `SetDexcomG7PairingCodeRequest` | signedWrite | 🚫 `gap` | MANUAL — changes the G7 pairing code — disrupts the sensor pairing; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `SetG6TransmitterIdRequest` | signedWrite | ⏳ `deferred` | needs tslim firmware on API ≥ 3.5 |
| tslim | API 2.5 | `SetIDPSegmentRequest` | signedWrite | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `SetIDPSettingsRequest` | signedWrite | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `SetLowInsulinAlertRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SetMaxBasalLimitRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SetMaxBolusLimitRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SetMissedMealBolusReminderRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — Reminders exposes none of this write's fields (index/enabled/window/days), so a no-op cannot be verified |
| tslim | API 2.5 | `SetModesRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `SetPumpAlertSnoozeRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — no read-back exposes the snooze enabled/duration setting, so it is genuinely unrecoverable — cannot be made a verifiable no-op |
| tslim | API 2.5 | `SetPumpSoundsRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SetQuickBolusSettingsRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — the write's 5-byte increment `magic` must EXACTLY match a known QuickBolusIncrement enum and the modeRaw↔magic mapping is not exposed by PumpGlobals; no change-bitmask to guarantee a no-op — echoing could alter the increment |
| tslim | API 2.5 | `SetSensorTypeRequest` | signedWrite | 🚫 `gap` | MANUAL — switches the CGM sensor type — disrupts the active sensor; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `SetSiteChangeReminderRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — Reminders exposes only siteChangeDays, NOT the write's enable/timeOfDay, so a no-op cannot be verified |
| tslim | API 2.5 | `SetSleepScheduleRequest` | signedWrite | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `SetTempRateRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `StartDexcomG6SensorSessionRequest` | signedWrite | 🚫 `gap` | MANUAL — starts a CGM sensor session — disrupts an in-progress sensor; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `StopDexcomCGMSensorSessionRequest` | signedWrite | 🚫 `gap` | MANUAL — stops the CGM sensor session — disrupts an in-progress sensor; owner decides at the bench, never auto-fired |
| tslim | API 2.5 | `StopTempRateRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `StreamDataPreflightRequest` | signedWrite | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 2.5 | `StreamDataReadinessRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `SuspendPumpingRequest` | delivery | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `TempRateRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `TempRateStatusRequest` | read | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 2.5 | `TimeSinceResetRequest` | read | ✅ `pass` | typed response parsed this session |
| tslim | API 2.5 | `UnknownMobiOpcode110Request` | read | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 2.5 | `UserInteractionRequest` | signedWrite | ⏳ `deferred` | bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4)) |
| tslim | API 3.4 | `ActivateShelfModeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ActiveAamBitsRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 3.5 |
| tslim | API 3.4 | `AdditionalBolusRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `AlarmStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `AlertStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `ApiVersionRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BasalIQAlertInfoRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BasalIQSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BasalIQStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BasalLimitSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BleSoftwareInfoRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BolusCalcDataSnapshotRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `BolusPermissionChangeReasonRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 3.4 | `BolusPermissionReleaseRequest` | signedWrite | 🚫 `gap` | restore-half of the BolusPermissionRequest reversible pair — recorded when that pair runs behind the saline gate |
| tslim | API 3.4 | `BolusPermissionRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| tslim | API 3.4 | `CGMAlertStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CGMGlucoseAlertSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CGMHardwareInfoRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CGMOORAlertSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CGMRateAlertSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CGMStatusCRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 3.8 |
| tslim | API 3.4 | `CGMStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CancelBolusRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| tslim | API 3.4 | `CentralChallengeRequest` | pairing | ⏳ `deferred` | needs a legacyV1-pairing session |
| tslim | API 3.4 | `CgmHighLowAlertRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `CgmOutOfRangeAlertRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `CgmRiseFallAlertRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `CgmStatusV2Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CgmSupportPackageStatusRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 3.4 | `ChangeControlIQSettingsRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ChangeTimeDateRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `CommonSoftwareInfoRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 3.4 | `ControlIQIOBRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `ControlIQInfoV1Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `ControlIQInfoV2Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `ControlIQSleepScheduleRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CreateHistoryLogRequest` | read | ➖ `notApplicable` | never sent — one of Tandem's developer-menu writes, which the bench doesn't turn on |
| tslim | API 3.4 | `CreateIDPRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `CurrentActiveIdpValuesRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CurrentBasalStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CurrentBatteryV1Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CurrentBatteryV2Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CurrentBolusStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CurrentEGVGuiDataRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `CurrentEgvGuiDataV2Request` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 99.99 |
| tslim | API 3.4 | `DeleteIDPRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `DisconnectPumpRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `DismissNotificationRequest` | signedWrite | 🚫 `gap` | reversible affordance pending — needs a live notificationId/kind captured from an active alert/CGM-alert/reminder status read first — no safe way to synthesize one without an existing notification |
| tslim | API 3.4 | `EnterChangeCartridgeModeRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `EnterFillTubingModeRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ExitChangeCartridgeModeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ExitFillTubingModeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ExtendedBolusStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `ExtendedBolusStatusV2Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `FactoryResetBRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `FactoryResetRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `FillCannulaRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `GetG6TransmitterHardwareInfoRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `GetSavedG7PairingCodeRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `GlobalMaxBolusSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `HighestAamRequest` | read | ⏳ `deferred` | needs tslim firmware on API ≥ 3.5 |
| tslim | API 3.4 | `HistoryLogRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `HistoryLogStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `HomeScreenMirrorRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `IDPSegmentRequest` | read | ⏳ `deferred` | needs a profile ID from a ProfileStatus reply — the generic sweep can't build it |
| tslim | API 3.4 | `IDPSettingsRequest` | read | ⏳ `deferred` | needs a profile ID from a ProfileStatus reply — the generic sweep can't build it |
| tslim | API 3.4 | `InitiateBolusRequest` | delivery | • `untested` | exercisable (lane: delivery) |
| tslim | API 3.4 | `InsulinStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `Jpake1aRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| tslim | API 3.4 | `Jpake1bRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| tslim | API 3.4 | `Jpake2Request` | pairing | • `untested` | exercisable (lane: pairing) |
| tslim | API 3.4 | `Jpake3SessionKeyRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| tslim | API 3.4 | `Jpake4KeyConfirmationRequest` | pairing | • `untested` | exercisable (lane: pairing) |
| tslim | API 3.4 | `LastBGRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `LastBolusStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `LastBolusStatusV2Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `LastBolusStatusV3Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `LoadStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `LocalizationRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `MalfunctionStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `NonControlIQIOBRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PlaySoundRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `PrimeTubingSuspendRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ProfileStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PumpChallengeRequest` | pairing | ⏳ `deferred` | needs a legacyV1-pairing session |
| tslim | API 3.4 | `PumpFeaturesV1Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PumpFeaturesV2Request` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PumpGlobalsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PumpSettingsRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PumpVersionBRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `PumpVersionRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `ReminderStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `RemindersRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `RemoteBgEntryRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| tslim | API 3.4 | `RemoteCarbEntryRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |
| tslim | API 3.4 | `RenameIDPRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `ResumePumpingRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SecretMenuRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `SendTipsControlGenericTestRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetActiveIDPRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetAutoOffAlertRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetBgReminderRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetDexcomG7PairingCodeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetG6TransmitterIdRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetIDPSegmentRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetIDPSettingsRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetLowInsulinAlertRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetMaxBasalLimitRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetMaxBolusLimitRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetMissedMealBolusReminderRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetModesRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetPumpAlertSnoozeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetPumpSoundsRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetQuickBolusSettingsRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetSensorTypeRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetSiteChangeReminderRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetSleepScheduleRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SetTempRateRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `SnoozeSettingsRequest` | read | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 3.4 | `StartDexcomG6SensorSessionRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `StopDexcomCGMSensorSessionRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `StopTempRateRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `StreamDataPreflightRequest` | signedWrite | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `StreamDataReadinessRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `SuspendPumpingRequest` | delivery | ➖ `notApplicable` | never sent — not one of TandemKit's allowed signed writes for this model |
| tslim | API 3.4 | `TempRateRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `TempRateStatusRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `TimeSinceResetRequest` | read | • `untested` | exercisable (lane: read) |
| tslim | API 3.4 | `UnknownMobiOpcode110Request` | read | ➖ `notApplicable` | model-restricted to mobi — covered in a mobi session |
| tslim | API 3.4 | `UserInteractionRequest` | signedWrite | • `untested` | exercisable (lane: signedWrite) |

## Still uncovered — and the session config that would cover it

- **bench-observed op-77 reject on tslim API ≤ 2.5 — deferred pending a firmware that accepts it (op-77 rejects observed on the tslim API 2.5 saline bench, 2026-08-23 (T-1 runs 1–4))**
  - `BasalIQAlertInfoRequest` (tslim/API 2.5, deferred)
  - `BasalIQSettingsRequest` (tslim/API 2.5, deferred)
  - `BasalIQStatusRequest` (tslim/API 2.5, deferred)
  - `BleSoftwareInfoRequest` (tslim/API 2.5, deferred)
  - `ChangeControlIQSettingsRequest` (tslim/API 2.5, deferred)
  - `ChangeTimeDateRequest` (tslim/API 2.5, deferred)
  - `CreateHistoryLogRequest` (tslim/API 2.5, deferred)
  - `ExtendedBolusStatusV2Request` (tslim/API 2.5, deferred)
  - `HistoryLogRequest` (tslim/API 2.5, deferred)
  - `IDPSegmentRequest` (tslim/API 2.5, deferred)
  - `IDPSettingsRequest` (tslim/API 2.5, deferred)
  - `LoadStatusRequest` (tslim/API 2.5, deferred)
  - `PlaySoundRequest` (tslim/API 2.5, deferred)
  - `SecretMenuRequest` (tslim/API 2.5, deferred)
  - `SetAutoOffAlertRequest` (tslim/API 2.5, deferred)
  - `SetLowInsulinAlertRequest` (tslim/API 2.5, deferred)
  - `SetMaxBasalLimitRequest` (tslim/API 2.5, deferred)
  - `SetMaxBolusLimitRequest` (tslim/API 2.5, deferred)
  - `SetPumpSoundsRequest` (tslim/API 2.5, deferred)
  - `StreamDataReadinessRequest` (tslim/API 2.5, deferred)
  - `TempRateStatusRequest` (tslim/API 2.5, deferred)
  - `UserInteractionRequest` (tslim/API 2.5, deferred)
- **exercisable (lane: delivery)**
  - `CreateIDPRequest` (mobi/API 3.8, untested)
  - `DeleteIDPRequest` (mobi/API 3.8, untested)
  - `EnterChangeCartridgeModeRequest` (mobi/API 3.8, untested)
  - `EnterFillTubingModeRequest` (mobi/API 3.8, untested)
  - `FillCannulaRequest` (mobi/API 3.8, untested)
  - `InitiateBolusRequest` (mobi/API 3.8, untested)
  - `InitiateBolusRequest` (tslim/API 3.4, untested)
  - `RenameIDPRequest` (mobi/API 3.8, untested)
  - `ResumePumpingRequest` (mobi/API 3.8, untested)
  - `SetActiveIDPRequest` (mobi/API 3.8, untested)
  - `SetModesRequest` (mobi/API 3.8, untested)
  - `SetTempRateRequest` (mobi/API 3.8, untested)
  - `StopTempRateRequest` (mobi/API 3.8, untested)
  - `SuspendPumpingRequest` (mobi/API 3.8, untested)
- **exercisable (lane: pairing)**
  - `Jpake1aRequest` (mobi/API 3.8, untested)
  - `Jpake1aRequest` (tslim/API 3.4, untested)
  - `Jpake1bRequest` (mobi/API 3.8, untested)
  - `Jpake1bRequest` (tslim/API 3.4, untested)
  - `Jpake2Request` (mobi/API 3.8, untested)
  - `Jpake2Request` (tslim/API 3.4, untested)
  - `Jpake3SessionKeyRequest` (mobi/API 3.8, untested)
  - `Jpake3SessionKeyRequest` (tslim/API 3.4, untested)
  - `Jpake4KeyConfirmationRequest` (mobi/API 3.8, untested)
  - `Jpake4KeyConfirmationRequest` (tslim/API 3.4, untested)
- **exercisable (lane: read)**
  - `ActiveAamBitsRequest` (mobi/API 3.8, untested)
  - `AlarmStatusRequest` (mobi/API 3.8, untested)
  - `AlarmStatusRequest` (tslim/API 3.4, untested)
  - `AlertStatusRequest` (mobi/API 3.8, untested)
  - `AlertStatusRequest` (tslim/API 3.4, untested)
  - `ApiVersionRequest` (mobi/API 3.8, untested)
  - `ApiVersionRequest` (tslim/API 3.4, untested)
  - `BasalIQAlertInfoRequest` (mobi/API 3.8, untested)
  - `BasalIQAlertInfoRequest` (tslim/API 3.4, untested)
  - `BasalIQSettingsRequest` (mobi/API 3.8, untested)
  - `BasalIQSettingsRequest` (tslim/API 3.4, untested)
  - `BasalIQStatusRequest` (mobi/API 3.8, untested)
  - `BasalIQStatusRequest` (tslim/API 3.4, untested)
  - `BasalLimitSettingsRequest` (mobi/API 3.8, untested)
  - `BasalLimitSettingsRequest` (tslim/API 3.4, untested)
  - `BleSoftwareInfoRequest` (mobi/API 3.8, untested)
  - `BleSoftwareInfoRequest` (tslim/API 3.4, untested)
  - `BolusCalcDataSnapshotRequest` (mobi/API 3.8, untested)
  - `BolusCalcDataSnapshotRequest` (tslim/API 3.4, untested)
  - `CGMAlertStatusRequest` (mobi/API 3.8, untested)
  - `CGMAlertStatusRequest` (tslim/API 3.4, untested)
  - `CGMGlucoseAlertSettingsRequest` (mobi/API 3.8, untested)
  - `CGMGlucoseAlertSettingsRequest` (tslim/API 3.4, untested)
  - `CGMHardwareInfoRequest` (mobi/API 3.8, untested)
  - `CGMHardwareInfoRequest` (tslim/API 3.4, untested)
  - `CGMOORAlertSettingsRequest` (mobi/API 3.8, untested)
  - `CGMOORAlertSettingsRequest` (tslim/API 3.4, untested)
  - `CGMRateAlertSettingsRequest` (mobi/API 3.8, untested)
  - `CGMRateAlertSettingsRequest` (tslim/API 3.4, untested)
  - `CGMStatusCRequest` (mobi/API 3.8, untested)
  - `CGMStatusRequest` (mobi/API 3.8, untested)
  - `CGMStatusRequest` (tslim/API 3.4, untested)
  - `CgmStatusV2Request` (mobi/API 3.8, untested)
  - `CgmStatusV2Request` (tslim/API 3.4, untested)
  - `ControlIQIOBRequest` (mobi/API 3.8, untested)
  - `ControlIQIOBRequest` (tslim/API 3.4, untested)
  - `ControlIQInfoV1Request` (mobi/API 3.8, untested)
  - `ControlIQInfoV1Request` (tslim/API 3.4, untested)
  - `ControlIQInfoV2Request` (mobi/API 3.8, untested)
  - `ControlIQInfoV2Request` (tslim/API 3.4, untested)
  - `ControlIQSleepScheduleRequest` (mobi/API 3.8, untested)
  - `ControlIQSleepScheduleRequest` (tslim/API 3.4, untested)
  - `CurrentActiveIdpValuesRequest` (mobi/API 3.8, untested)
  - `CurrentActiveIdpValuesRequest` (tslim/API 3.4, untested)
  - `CurrentBasalStatusRequest` (mobi/API 3.8, untested)
  - `CurrentBasalStatusRequest` (tslim/API 3.4, untested)
  - `CurrentBatteryV1Request` (mobi/API 3.8, untested)
  - `CurrentBatteryV1Request` (tslim/API 3.4, untested)
  - `CurrentBatteryV2Request` (mobi/API 3.8, untested)
  - `CurrentBatteryV2Request` (tslim/API 3.4, untested)
  - `CurrentBolusStatusRequest` (mobi/API 3.8, untested)
  - `CurrentBolusStatusRequest` (tslim/API 3.4, untested)
  - `CurrentEGVGuiDataRequest` (mobi/API 3.8, untested)
  - `CurrentEGVGuiDataRequest` (tslim/API 3.4, untested)
  - `ExtendedBolusStatusRequest` (mobi/API 3.8, untested)
  - `ExtendedBolusStatusRequest` (tslim/API 3.4, untested)
  - `ExtendedBolusStatusV2Request` (mobi/API 3.8, untested)
  - `ExtendedBolusStatusV2Request` (tslim/API 3.4, untested)
  - `GetG6TransmitterHardwareInfoRequest` (mobi/API 3.8, untested)
  - `GetG6TransmitterHardwareInfoRequest` (tslim/API 3.4, untested)
  - `GetSavedG7PairingCodeRequest` (tslim/API 3.4, untested)
  - `GlobalMaxBolusSettingsRequest` (mobi/API 3.8, untested)
  - `GlobalMaxBolusSettingsRequest` (tslim/API 3.4, untested)
  - `HighestAamRequest` (mobi/API 3.8, untested)
  - `HistoryLogRequest` (mobi/API 3.8, untested)
  - `HistoryLogRequest` (tslim/API 3.4, untested)
  - `HistoryLogStatusRequest` (mobi/API 3.8, untested)
  - `HistoryLogStatusRequest` (tslim/API 3.4, untested)
  - `HomeScreenMirrorRequest` (mobi/API 3.8, untested)
  - `HomeScreenMirrorRequest` (tslim/API 3.4, untested)
  - `InsulinStatusRequest` (mobi/API 3.8, untested)
  - `InsulinStatusRequest` (tslim/API 3.4, untested)
  - `LastBGRequest` (mobi/API 3.8, untested)
  - `LastBGRequest` (tslim/API 3.4, untested)
  - `LastBolusStatusRequest` (mobi/API 3.8, untested)
  - `LastBolusStatusRequest` (tslim/API 3.4, untested)
  - `LastBolusStatusV2Request` (mobi/API 3.8, untested)
  - `LastBolusStatusV2Request` (tslim/API 3.4, untested)
  - `LastBolusStatusV3Request` (mobi/API 3.8, untested)
  - `LastBolusStatusV3Request` (tslim/API 3.4, untested)
  - `LoadStatusRequest` (mobi/API 3.8, untested)
  - `LoadStatusRequest` (tslim/API 3.4, untested)
  - `LocalizationRequest` (mobi/API 3.8, untested)
  - `LocalizationRequest` (tslim/API 3.4, untested)
  - `MalfunctionStatusRequest` (mobi/API 3.8, untested)
  - `MalfunctionStatusRequest` (tslim/API 3.4, untested)
  - `NonControlIQIOBRequest` (mobi/API 3.8, untested)
  - `NonControlIQIOBRequest` (tslim/API 3.4, untested)
  - `ProfileStatusRequest` (mobi/API 3.8, untested)
  - `ProfileStatusRequest` (tslim/API 3.4, untested)
  - `PumpFeaturesV1Request` (mobi/API 3.8, untested)
  - `PumpFeaturesV1Request` (tslim/API 3.4, untested)
  - `PumpFeaturesV2Request` (mobi/API 3.8, untested)
  - `PumpFeaturesV2Request` (tslim/API 3.4, untested)
  - `PumpGlobalsRequest` (mobi/API 3.8, untested)
  - `PumpGlobalsRequest` (tslim/API 3.4, untested)
  - `PumpSettingsRequest` (mobi/API 3.8, untested)
  - `PumpSettingsRequest` (tslim/API 3.4, untested)
  - `PumpVersionBRequest` (mobi/API 3.8, untested)
  - `PumpVersionBRequest` (tslim/API 3.4, untested)
  - `PumpVersionRequest` (mobi/API 3.8, untested)
  - `PumpVersionRequest` (tslim/API 3.4, untested)
  - `ReminderStatusRequest` (mobi/API 3.8, untested)
  - `ReminderStatusRequest` (tslim/API 3.4, untested)
  - `RemindersRequest` (mobi/API 3.8, untested)
  - `RemindersRequest` (tslim/API 3.4, untested)
  - `SecretMenuRequest` (mobi/API 3.8, untested)
  - `SecretMenuRequest` (tslim/API 3.4, untested)
  - `SnoozeSettingsRequest` (mobi/API 3.8, untested)
  - `StreamDataReadinessRequest` (mobi/API 3.8, untested)
  - `StreamDataReadinessRequest` (tslim/API 3.4, untested)
  - `TempRateRequest` (mobi/API 3.8, untested)
  - `TempRateRequest` (tslim/API 3.4, untested)
  - `TempRateStatusRequest` (mobi/API 3.8, untested)
  - `TempRateStatusRequest` (tslim/API 3.4, untested)
  - `TimeSinceResetRequest` (mobi/API 3.8, untested)
  - `TimeSinceResetRequest` (tslim/API 3.4, untested)
  - `UnknownMobiOpcode110Request` (mobi/API 3.8, untested)
- **exercisable (lane: signedWrite)**
  - `BolusPermissionRequest` (mobi/API 3.8, untested)
  - `BolusPermissionRequest` (tslim/API 3.4, untested)
  - `CancelBolusRequest` (mobi/API 3.8, untested)
  - `CancelBolusRequest` (tslim/API 3.4, untested)
  - `ChangeControlIQSettingsRequest` (mobi/API 3.8, untested)
  - `ChangeTimeDateRequest` (mobi/API 3.8, untested)
  - `PlaySoundRequest` (mobi/API 3.8, untested)
  - `RemoteBgEntryRequest` (mobi/API 3.8, untested)
  - `RemoteBgEntryRequest` (tslim/API 3.4, untested)
  - `RemoteCarbEntryRequest` (mobi/API 3.8, untested)
  - `RemoteCarbEntryRequest` (tslim/API 3.4, untested)
  - `SetLowInsulinAlertRequest` (mobi/API 3.8, untested)
  - `SetMaxBasalLimitRequest` (mobi/API 3.8, untested)
  - `SetMaxBolusLimitRequest` (mobi/API 3.8, untested)
  - `UserInteractionRequest` (mobi/API 3.8, untested)
  - `UserInteractionRequest` (tslim/API 3.4, untested)
- **needs a CGM-present session (PUMP_CGM_PRESENT=1)**
  - `CGMGlucoseAlertSettingsRequest` (tslim/API 2.5, deferred)
  - `CGMHardwareInfoRequest` (tslim/API 2.5, deferred)
  - `CGMOORAlertSettingsRequest` (tslim/API 2.5, deferred)
  - `CGMRateAlertSettingsRequest` (tslim/API 2.5, deferred)
  - `CGMStatusRequest` (tslim/API 2.5, deferred)
  - `CgmHighLowAlertRequest` (tslim/API 2.5, deferred)
  - `CgmOutOfRangeAlertRequest` (tslim/API 2.5, deferred)
  - `CgmRiseFallAlertRequest` (tslim/API 2.5, deferred)
  - `CurrentEGVGuiDataRequest` (tslim/API 2.5, deferred)
  - `GetG6TransmitterHardwareInfoRequest` (tslim/API 2.5, deferred)
  - `GetSavedG7PairingCodeRequest` (tslim/API 2.5, deferred)
- **needs a cartridge (saline) session on tslim**
  - `AdditionalBolusRequest` (tslim/API 2.5, deferred)
  - `EnterChangeCartridgeModeRequest` (tslim/API 2.5, deferred)
  - `InitiateBolusRequest` (tslim/API 2.5, deferred)
- **needs a legacyV1-pairing session**
  - `CentralChallengeRequest` (mobi/API 3.8, deferred)
  - `CentralChallengeRequest` (tslim/API 3.4, deferred)
  - `PumpChallengeRequest` (mobi/API 3.8, deferred)
  - `PumpChallengeRequest` (tslim/API 3.4, deferred)
- **needs a profile ID from a ProfileStatus reply — the generic sweep can't build it**
  - `IDPSegmentRequest` (mobi/API 3.8, deferred)
  - `IDPSegmentRequest` (tslim/API 3.4, deferred)
  - `IDPSettingsRequest` (mobi/API 3.8, deferred)
  - `IDPSettingsRequest` (tslim/API 3.4, deferred)
- **needs a session on API ≥ 3.2 (JPAKE firmware)**
  - `Jpake1aRequest` (tslim/API 2.5, deferred)
  - `Jpake1bRequest` (tslim/API 2.5, deferred)
  - `Jpake2Request` (tslim/API 2.5, deferred)
  - `Jpake3SessionKeyRequest` (tslim/API 2.5, deferred)
  - `Jpake4KeyConfirmationRequest` (tslim/API 2.5, deferred)
- **needs mobi firmware on API ≥ 99.99**
  - `BolusPermissionChangeReasonRequest` (mobi/API 3.8, deferred)
  - `CgmSupportPackageStatusRequest` (mobi/API 3.8, deferred)
  - `CommonSoftwareInfoRequest` (mobi/API 3.8, deferred)
  - `CurrentEgvGuiDataV2Request` (mobi/API 3.8, deferred)
- **needs tslim firmware on API ≥ 3.5**
  - `ActiveAamBitsRequest` (tslim/API 2.5, deferred)
  - `ActiveAamBitsRequest` (tslim/API 3.4, deferred)
  - `DisconnectPumpRequest` (tslim/API 2.5, deferred)
  - `HighestAamRequest` (tslim/API 3.4, deferred)
  - `LastBolusStatusV3Request` (tslim/API 2.5, deferred)
  - `SetG6TransmitterIdRequest` (tslim/API 2.5, deferred)
- **needs tslim firmware on API ≥ 3.8**
  - `CGMStatusCRequest` (tslim/API 3.4, deferred)
- **needs tslim firmware on API ≥ 99.99**
  - `BolusPermissionChangeReasonRequest` (tslim/API 2.5, deferred)
  - `BolusPermissionChangeReasonRequest` (tslim/API 3.4, deferred)
  - `CgmSupportPackageStatusRequest` (tslim/API 2.5, deferred)
  - `CgmSupportPackageStatusRequest` (tslim/API 3.4, deferred)
  - `CommonSoftwareInfoRequest` (tslim/API 2.5, deferred)
  - `CommonSoftwareInfoRequest` (tslim/API 3.4, deferred)
  - `CurrentEgvGuiDataV2Request` (tslim/API 2.5, deferred)
  - `CurrentEgvGuiDataV2Request` (tslim/API 3.4, deferred)
  - `StreamDataPreflightRequest` (tslim/API 2.5, deferred)
- **no-CGM probe: send rejected/dropped this session (op-77 or link drop) — deferred, not a hard fail**
  - `GetG6TransmitterHardwareInfoRequest·no-cgm-probe` (tslim/API 2.5, deferred)
  - `GetSavedG7PairingCodeRequest·no-cgm-probe` (tslim/API 2.5, deferred)
- **permission exchange produced no clean response this session (link churn) — deferred, retry**
  - `InitiateBolusRequest·no-cartridge-reject` (tslim/API 2.5, deferred)
- **signed permission ACCEPTED but not granted this session (likely needs a cartridge) — deferred, retest T-2**
  - `BolusPermissionRequest` (tslim/API 2.5, deferred)

## Not auto-fired (manual / owner-judgment at the bench)

- **MANUAL — ERASES the pump to factory state (B variant) — irreversible; owner decides at the bench, never auto-fired**
  - `FactoryResetBRequest` (tslim/API 2.5)
- **MANUAL — ERASES the pump to factory state — irreversible; owner decides at the bench, never auto-fired**
  - `FactoryResetRequest` (tslim/API 2.5)
- **MANUAL — activates shelf/storage mode — takes the pump offline; owner decides at the bench, never auto-fired**
  - `ActivateShelfModeRequest` (tslim/API 2.5)
- **MANUAL — changes the G7 pairing code — disrupts the sensor pairing; owner decides at the bench, never auto-fired**
  - `SetDexcomG7PairingCodeRequest` (mobi/API 3.8)
  - `SetDexcomG7PairingCodeRequest` (tslim/API 2.5)
- **MANUAL — changes the paired CGM transmitter id — disrupts the sensor pairing; owner decides at the bench, never auto-fired**
  - `SetG6TransmitterIdRequest` (mobi/API 3.8)
- **MANUAL — force-disconnects the BLE session — drops the link the sweep needs; owner decides at the bench, never auto-fired**
  - `DisconnectPumpRequest` (mobi/API 3.8)
- **MANUAL — starts a CGM sensor session — disrupts an in-progress sensor; owner decides at the bench, never auto-fired**
  - `StartDexcomG6SensorSessionRequest` (mobi/API 3.8)
  - `StartDexcomG6SensorSessionRequest` (tslim/API 2.5)
- **MANUAL — stops the CGM sensor session — disrupts an in-progress sensor; owner decides at the bench, never auto-fired**
  - `StopDexcomCGMSensorSessionRequest` (mobi/API 3.8)
  - `StopDexcomCGMSensorSessionRequest` (tslim/API 2.5)
- **MANUAL — switches the CGM sensor type — disrupts the active sensor; owner decides at the bench, never auto-fired**
  - `SetSensorTypeRequest` (mobi/API 3.8)
  - `SetSensorTypeRequest` (tslim/API 2.5)
- **MANUAL — undocumented internal test op — effect unknown; owner decides at the bench, never auto-fired**
  - `SendTipsControlGenericTestRequest` (tslim/API 2.5)
- **context step inside the EnterFillTubingModeRequest workflow — recorded when that (saline-gated) workflow runs**
  - `PrimeTubingSuspendRequest` (tslim/API 2.5)
- **restore-half of the BolusPermissionRequest reversible pair — recorded when that pair runs behind the saline gate**
  - `BolusPermissionReleaseRequest` (mobi/API 3.8)
  - `BolusPermissionReleaseRequest` (tslim/API 2.5)
  - `BolusPermissionReleaseRequest` (tslim/API 3.4)
- **restore-half of the EnterChangeCartridgeModeRequest reversible pair — recorded when that pair runs behind the saline gate**
  - `ExitChangeCartridgeModeRequest` (mobi/API 3.8)
  - `ExitChangeCartridgeModeRequest` (tslim/API 2.5)
- **restore-half of the EnterFillTubingModeRequest reversible pair — recorded when that pair runs behind the saline gate**
  - `ExitFillTubingModeRequest` (mobi/API 3.8)
  - `ExitFillTubingModeRequest` (tslim/API 2.5)
- **reversible affordance pending — PumpSettings exposes enabled+duration but not the write's bitmask byte — no clean no-op re-apply**
  - `SetAutoOffAlertRequest` (mobi/API 3.8)
- **reversible affordance pending — Reminders exposes none of this write's fields (index/enabled/window/days), so a no-op cannot be verified**
  - `SetMissedMealBolusReminderRequest` (tslim/API 2.5)
- **reversible affordance pending — Reminders exposes only siteChangeDays, NOT the write's enable/timeOfDay, so a no-op cannot be verified**
  - `SetSiteChangeReminderRequest` (tslim/API 2.5)
- **reversible affordance pending — Reminders exposes only the high/low BG thresholds, NOT the per-reminder enabled/minutes/type the write sets, so a no-op cannot be verified for the functional fields**
  - `SetBgReminderRequest` (tslim/API 2.5)
- **reversible affordance pending — edits a live profile segment; capture/restore via IDPSegment is bespoke + profile-mutating**
  - `SetIDPSegmentRequest` (mobi/API 3.8)
- **reversible affordance pending — edits live profile settings; capture/restore via IDPSettings is bespoke + profile-mutating**
  - `SetIDPSettingsRequest` (mobi/API 3.8)
- **reversible affordance pending — needs a bespoke CGM-alert read↔write mapping (CGM session)**
  - `CgmHighLowAlertRequest` (mobi/API 3.8)
  - `CgmOutOfRangeAlertRequest` (mobi/API 3.8)
  - `CgmRiseFallAlertRequest` (mobi/API 3.8)
- **reversible affordance pending — needs a bespoke ControlIQSleepSchedule read↔write mapping**
  - `SetSleepScheduleRequest` (mobi/API 3.8)
- **reversible affordance pending — needs a bespoke PumpGlobals annunciation read↔write mapping**
  - `SetPumpSoundsRequest` (mobi/API 3.8)
- **reversible affordance pending — needs a bespoke Reminders read↔write mapping**
  - `SetBgReminderRequest` (mobi/API 3.8)
  - `SetMissedMealBolusReminderRequest` (mobi/API 3.8)
  - `SetSiteChangeReminderRequest` (mobi/API 3.8)
- **reversible affordance pending — needs a live notificationId/kind captured from an active alert/CGM-alert/reminder status read first — no safe way to synthesize one without an existing notification**
  - `DismissNotificationRequest` (mobi/API 3.8)
  - `DismissNotificationRequest` (tslim/API 3.4)
- **reversible affordance pending — needs the opaque 5-byte magic echoed from a prior read; bespoke mapping**
  - `SetQuickBolusSettingsRequest` (mobi/API 3.8)
- **reversible affordance pending — no read-back exposes the snooze enabled/duration setting, so it is genuinely unrecoverable — cannot be made a verifiable no-op**
  - `SetPumpAlertSnoozeRequest` (tslim/API 2.5)
- **reversible affordance pending — no read-back for the snooze setting to capture/restore**
  - `SetPumpAlertSnoozeRequest` (mobi/API 3.8)
- **reversible affordance pending — only meaningful during an active tubing prime; drive within the fill-tubing workflow**
  - `PrimeTubingSuspendRequest` (mobi/API 3.8)
- **reversible affordance pending — the write's 5-byte increment `magic` must EXACTLY match a known QuickBolusIncrement enum and the modeRaw↔magic mapping is not exposed by PumpGlobals; no change-bitmask to guarantee a no-op — echoing could alter the increment**
  - `SetQuickBolusSettingsRequest` (tslim/API 2.5)
