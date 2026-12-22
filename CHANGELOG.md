# Changelog

Notable changes to TandemKit. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and the project follows [Semantic Versioning](https://semver.org/spec/v2.0.0.html). Releases are annotated
git tags (`vX.Y.Z`).

## [Unreleased]

## [0.23.0] — 2026-12-22

A cancel or suspend is always sent, and the older writes refuse a value that doesn't fit. Source-breaking: see Changed.

### Fixed

- A request that stops insulin is always sent: `CancelBolusRequest`, and on a Mobi `SuspendPumpingRequest`. Two op-77s
  with the undefined code, or one BAD_OPCODE, benched them like any other command, so later ones ended `notSent`
  without reaching the pump: for the connection, or, after BAD_OPCODE, until a retest. An op-77 now answers that
  request only, and a mark an earlier version recorded is ignored. One untried on the pump also no longer waits for
  the link to hold, except behind an InitiateBolus that waits itself. A drop after such a refusal is still the pump's
  answer, so it doesn't lengthen the wait to reconnect.
- The bench tool refuses a bolus when its log can't be read, which it took for an empty one.

### Changed

- **Source-breaking:** the writes on the signed-write tables before 0.22.0 refuse a value past their fields'
  widths, a negative one included, where they wrapped: `StartDexcomG6SensorSessionRequest(sensorCode:)`,
  `SetDexcomG7PairingCodeRequest(pairingCode:)`, `RemoteCarbEntryRequest`, both `RemoteBgEntryRequest` inits,
  `CancelBolusRequest(bolusId:)`, `BolusPermissionReleaseRequest(bolusID:reserve:)` and
  `DismissNotificationRequest(kind:notificationId:executeExtraAction:)` are failable (`init?`). A G7 code or a carb
  entry of 70000 went as 4464, and a bolus id past 16 bits named another bolus. Bytes are unchanged for every
  value they take. A pump's bolus ids are 16-bit, so an id read from the pump always builds.
- Parsing a short CancelBolus, BolusPermissionRelease, InitiateBolus or DismissNotification request keeps its bytes and reads no field,
  where a `precondition` stopped the process.
- `CancelBolusRequest.buildCargo` and `BolusPermissionReleaseRequest.buildCargo` are internal (no callers).

## [0.22.0] — 2026-12-19

Parity with Tandem's Mobi app's settings screens: every write it sends from a screen, for the Mobi, and the
reads those screens use. Its developer-menu writes, for a Mobi, in DEBUG builds only and off by default.

### Added

- The Mobi's settings writes, on its signed-write table, each as Tandem's Mobi app builds it from a screen.
  - **Recorded** (pumpX2's captures of the app sending each, with a status-0 reply; our bytes match each
    captured request): SetTempRate, StopTempRate, SetModes, SetSleepSchedule, ChangeControlIQSettings,
    CreateIDP, DeleteIDP, SetActiveIDP, RenameIDP, SetIDPSegment, SetMaxBolusLimit, SetMaxBasalLimit,
    SetQuickBolusSettings, SetPumpAlertSnooze, SetPumpSounds.
  - **Untested** (no real-Mobi record; the layout of the app's readable cargo class, which matches pumpX2's
    bytes): SetIDPSettings (pumpX2 has captures of the request and two status-0 replies in its tests, but nothing
    ties them to a Mobi), SetLowInsulinAlert,
    SetAutoOffAlert, SetSiteChangeReminder, SetBgReminder, SetMissedMealBolusReminder, CgmHighLowAlert,
    CgmRiseFallAlert, CgmOutOfRangeAlert, SetSensorType.
  - Every one is Mobi-only and goes through its per-call grant: `.delivery` for temp rate, the Control-IQ
    modes, sleep schedule and settings, the profiles, the limits, quick bolus (it turns on the pump's
    quick-bolus button and sets each such bolus's size) and Auto-Off (the pump stops delivery when it fires);
    `.settings` for snooze, sounds, the low-insulin alert, the reminders, the CGM alerts and the sensor type. The oracle decodes each one's
    signed bytes (CRC and HMAC checked) as itself, with our cargo.
  - Left out, as Tandem's app reaches them only from its developer menu or not at all: ActivateShelfMode,
    CreateHistoryLog, FactoryResetB and SendTipsControlGenericTest (developer menu; see the next item),
    AdditionalBolus, EraseHistoryLog, FactoryReset, StreamDataPreflight and Unregister.
- Tandem's Mobi app's developer-menu writes, for a Mobi, in DEBUG builds only, behind
  `LinkConfiguration.allowsDeveloperWrites` (off by default): FactoryResetB, ActivateShelfMode and
  SendTipsControlGenericTest (`SupportMatrix.developerWrites`).
  - A release build has no such setting, and refuses all three on every pump.
  - Each needs a grant of exactly `.destructive` (the `.delivery` grant a bolus carries, though it ranks higher,
    sends none) and always waits for the link to hold, whatever the app has recorded about it.
  - The link keeps the app's checks: FactoryResetB only with Tandem's key, the connected pump's serial and
    shelf mode off, at API 3.3 or later; ActivateShelfMode at API 3.0 or later; the test command for Tandem's
    test types 1 to 4 only, and the IBC override (1) for a charge of 0 to 101 percent. Each write must be of its
    own type, not merely its key. Whether insulin delivery is stopped, which the app also checks before
    FactoryResetB, is the caller's check.
  - `FactoryResetBRequest(serialNumber:)` and `.tandemKey` build it as the app does. The oracle builds the same
    packets for all three in that form.
  - CreateHistoryLog, the menu's fourth write, is never sent (`SupportMatrix.unframedWrites`): Tandem's class
    sets its characteristic, signing and opcode in native code, so its framing on a Mobi is on no record.
- Typed forms where Tandem's code names what pumpX2 leaves raw (each failable, nil for a value it would
  otherwise wrap):
  - `SetQuickBolusSettingsRequest(enabled:increment:unitsIncrementMilliunits:carbsIncrementMilligrams:changeBitmask:)`:
    each step must be one Tandem's app offers (0.5, 1, 2 or 5 U; 2, 5, 10 or 15 g).
  - `SetSleepScheduleRequest(slot:enabled:activeDays:startMinutes:endMinutes:changes:)` with `ChangeMask`
    (pumpX2's bits; the app's own builder is native).
  - `ChangeControlIQSettingsRequest(enabled:weight:weightUnit:totalDailyInsulinUnits:changeMask:)` and
    `.weightUnitRaw`: byte 3 is the ordinal of Tandem's `WeightUnit` (1 pounds, 2 kilograms), which pumpX2 sets
    to 1 always; `.weight` is the weight in that unit (`weightLbs` keeps its name for callers). Tandem's app
    sends pounds only, so kilograms are untested on a pump. A field the change mask names must be in the range
    Tandem's Control-IQ screen enters (its input validators: weight 20 to 440 lb, total daily insulin 5 to 200
    units; 10 to 199 kg is a bound converted here); a field it doesn't name may also be 0 (not set), but
    nothing else outside that range.
  - `SetAutoOffAlertRequest(enabled:hours:)`: 5 to 24 hours, bitmask 0x03, as the app sends it.
- Reads the settings screens use that TandemKit decoded only in part:
  - `ControlIQInfoV2Response.weight`, `.weightUnitRaw`, `.totalDailyInsulinUnits`, `.previousUserModeType`,
    `.lastUserModeRequest`, `.suggestedDeliveryStatus` and `.exerciseDurationSeconds`.
  - `RemindersResponse.reminders`, the nine 11-byte reminder records (low and high BG, site change, four
    missed-meal, after-bolus, additional-bolus), each with frequency, start, end, days, enabled and validity.
  - `CGMHardwareInfoResponse.cgmAnnunciationProfile` (byte 16; nil for a reply too short to hold it).
  - The rest of the reads those screens use already decode every field the app reads, at the same offsets.

- Write replies as Tandem's Mobi app reads them:
  - The IDP replies (CreateIDP, DeleteIDP, RenameIDP, SetIDPSegment, SetIDPSettings): byte 1 is a status type
    (0 invalid operation, 1 data not in range, 2 success, `IDPStatusType`), and `accepted` is ACK with type 2,
    as the app counts success. pumpX2 named byte 1 an id or a count (`newIdpId`, `deletedIdpId`,
    `numberOfProfiles`, `unknown`); those names are kept, read the same byte and are deprecated. pumpX2's captured
    replies all read `00 02`.
  - `SetTempRateResponse.temporaryBasalType` (byte 3: 0 set, 1 bad parameter, 2 invalid pump state, 3 already
    active).
  - `ChangeControlIQSettingsResponse.refusal`, the u16 mask of why Control-IQ can't be enabled, and `.accepted`
    (status 0 with no refusal bit).
  - `SetPumpSoundsRequest(button:quickBolus:bolus:reminder:alert:alarm:fillTubing:cgmProfile:changes:)` with
    Tandem's byte names and `ChangeMask`. The CGM bit is 0x80, as pumpX2's captures of the app show (pumpX2's
    enum says 64, which is fill tubing). The button and fill-tubing sounds default to 0, as in those captures
    (one has a status-0 reply); this app version sends 4 there (`unchangedOption`), which no record shows a
    Mobi taking.

### Changed

- Fail closed: an empty or short reply to SetIDPSegment, SetIDPSettings, SetSleepSchedule, ChangeControlIQSettings,
  SetQuickBolusSettings, SetPumpAlertSnooze, SetSiteChangeReminder, SetBgReminder, SetMissedMealBolusReminder,
  CgmHighLowAlert, CgmOutOfRangeAlert or CgmRiseFallAlert no longer reads as accepted (status defaulted to 0
  before). Nor does any of those, the six delivery replies (SetTempRate, StopTempRate, SetMaxBolusLimit,
  SetMaxBasalLimit, SetModes, SetActiveIDP) or SetSensorType, SetLowInsulinAlert, SetAutoOffAlert and SetPumpSounds
  built empty (`init()`).
- `SetSensorTypeResponse.accepted` needs byte 1 to be 0 as well: Tandem's Mobi app reads it as a status
  acknowledgement (0 success, 1 session active, 2 invalid type, 3 malfunction, 4 missing support package,
  5 invalid screen state), so `00 02` no longer reads as accepted.
- The pumpX2-form inits of SetLowInsulinAlert, SetAutoOffAlert, the three CGM alerts, the three reminders,
  SetPumpAlertSnooze, SetPumpSounds and ChangeControlIQSettings are failable: nil for a value past its field's
  width or an enum past Tandem's values, where they wrapped before. SetAutoOffAlert takes 5 to 24 hours only, so
  pumpX2's 720 "minutes" for 12 h (about 30 days) is refused. So are the inits of CreateIDP, DeleteIDP, RenameIDP,
  SetIDPSegment, SetIDPSettings, SetActiveIDP and SetSensorType, SetModes' bitmap init (one of its seven
  commands only), and the raw quick-bolus and sleep-schedule inits (which also take nil for a wrong-length
  array, where they stopped the process). A segment basal of 66000 mU/hr went as 464, and SetModes(bitmap: 256)
  and SetSensorType(256) as 0. CreateIDP's and SetIDPSegment's basal may be at most 15 U/hr, SetMaxBasalLimit's
  highest limit. Bytes are unchanged for every value they take.
- SetMaxBasalLimit's floor is 0.2 U/hr, the one Tandem's Mobi app's delivery-limits screen enters (its input
  validator, 0.2 to 15 U/hr); it was pumpX2's 1.0. It only goes to a Mobi. A caller that relied on the throw for
  0.2 to 0.99 U/hr now has the write built and sent.
- SetAutoOffAlert's duration is hours on a Mobi, as Tandem's Mobi app writes and reads it (pumpX2 says minutes).
- SetMaxBolusLimit, SetMaxBasalLimit, ChangeControlIQSettings, SetIDPSegment, SetIDPSettings, SetSleepSchedule,
  SetQuickBolusSettings and SetAutoOffAlert need a `.delivery` grant (they were `.settings` by default). None of them reaches a t:slim,
  and their bytes are unchanged.
- CreateHistoryLog is refused on every pump (above). It was unsigned and on no table, so it went to any pump as
  a read, and a read's op-77 could send it again; on Tandem's test firmware each one fills the history log. It
  and SendTipsControlGenericTest now need a `.destructive` grant. Bytes unchanged.
- The authenticator's path writes only an unsigned request on the authorization characteristic; anything else
  ends the authentication, where it was written unchecked.
- `scripts/check.sh` has a `release` gate, also a CI step: the library builds in the release configuration and
  the tests outside `#if DEBUG` pass there.

## [0.21.0] — 2026-12-17

The writes Tandem's Mobi app sends in its cartridge and tubing-fill flow beyond the management writes.

### Added

- PrimeTubingSuspend (op 238) on the Mobi's signed-write table, as an untested write. Tandem's Mobi app sends
  it before ChangeCartridge when its LoadStatus read shows a tubing fill under way and not suspended (its load
  sequence, readable Java; empty cargo, the bytes pumpX2 builds, oracle-checked). No real Mobi is on record
  taking it, so it waits for the link to hold. A t:slim never gets it. `LoadStatusResponse.needsPrimeTubingSuspend`
  is the app's rule for when: byte 1 PRIME_TUBING (2) and byte 2 not SUSPENDED (4).
- The tubing fill's alert acknowledgements, as Tandem's Mobi app sends them from its Fill Tubing screen:
  `DismissNotificationRequest.acknowledgingPrimeLimit()` (the "Release the Pump Button" pause; AAMType ALERT,
  id 49, cargo `31 00 00 00 01 00`) and `.acknowledgingIncompleteTubing()` (id 14). Both are alert-kind
  dismissals with no extra action. Tandem's app maps the alert to its bit (`AlertStatusType.aamID`, a 64-bit
  shift in its smali), so these aren't new kinds. `AlertStatusResponse.primeLimitBit` /
  `.incompleteTubingBit` and `isPrimeLimit` / `isIncompleteTubing` say which to acknowledge, and bit 49 now
  has a name in the alert list, for both models (the same firmware alert, `aaAlert_PRIME_LIMIT`). These are
  ordinary alert dismissals, which both models' tables already allow, so they aren't limited to the Mobi.
  The oracle builds the same signed packets from the raw cargo.

### Changed

- PrimeTubingSuspend's risk is `.delivery` (it was `.settings` by default): it stops insulin moving through the
  tubing. pumpX2 doesn't mark it `modifiesInsulinDelivery`, and its bytes are unchanged.

## [0.20.0] — 2026-12-16

A Mobi's malfunction acknowledgement, and bench tooling for a Mobi (`Bench/`, never linked into an app).

### Added

- A Mobi's malfunction acknowledgement: `NotificationKind.malfunction` (4) and
  `DismissNotificationRequest(acknowledging: HighestAamResponse)` / `DismissNotificationRequest(malfunctionId:)`,
  which build Tandem's Mobi app's cargo `[id u32 LE][4][0]` (`AcknowledgeAAMRequestCargo`, readable Java;
  MALFUNCTION is AAMType ordinal 4, as pumpX2's ActiveAamBitsResponse numbers it). The id is the malfunction's
  bit, 0 to 25 (`DismissNotificationRequest.malfunctionIds`); Tandem's app sends nothing for 26 or more. The
  oracle builds the same signed packets from the raw cargo (pumpX2 names kinds 0 to 3 only). No real Mobi is
  on record accepting it. It is benign and goes through the same per-call grant; the link refuses kind 4 to a
  t:slim and to a pump whose model isn't known, while kinds 0 to 3 go to both as before. The kind is checked in
  the bytes that go out (`SupportMatrix.isMalfunctionAcknowledgement`): kind 4 only with an id of 0 to 25 and
  no extra action, and no kind above 4 to any pump. A refusal of a malfunction acknowledgement (any op-77) is
  that request's answer only: it never marks DismissNotification unsupported or makes it sit out, so the kinds
  a Mobi is on record taking keep going out. The link's record is per opcode, so the acknowledgement goes out
  as DismissNotification does on a Mobi, at once, not held for the link as an untested write is.
- `HighestAamResponse.aamTypeRaw` (byte 8), `priority` (9), `ranking` (10) and `malfunctionToAcknowledge`: the
  aamId when byte 8 is 4 (malfunction) and the id is 0 to 25, else nil. Tandem's Mobi app doesn't check byte
  8; checking it is a deliberate fail-closed choice, so an alarm's id is never sent as a malfunction's.

- The bench harness runs against a Mobi. It turns the Mobi on in its own `LinkConfiguration`
  (`BenchLinkSetup`), and the model of each connection comes from the link's identification, no longer a
  hard-coded t:slim; the pairing file keeps the identified model for the next run's check. `scan` prints
  Tandem's manufacturer data (the pump-type nibble and a Mobi's pairing step); `statusreads` adds
  CurrentActiveIdpValues and the fill-status byte; `therapy` prints CurrentBasalStatus byte 8 bit by bit and,
  on a Mobi, reads TempRateStatus; `monitor` reads a Mobi's battery from CurrentBatteryV2; `permission` reads
  BolusPermissionChangeReason on bit 31; new `suspend` and `resume` for a Mobi, behind `PUMP_BENCH_WRITES=1`,
  the serial check, and for `resume` `PUMP_SALINE_ATTESTED=1`.
- Every signed reply's HMAC result is printed. A reply that didn't verify is never taken as the pump's word: a
  bench bolus refused by one stays unsettled, and `settime` and the overlap check don't count it.
- The committed coverage matrix is regenerated by a test (`BenchCoverageArtifactTests`, with
  `UPDATE_COVERAGE_MATRIX=1`), which fails while the files are stale. The T-1 run is kept as recorded; the
  planned sessions are replanned, so the Mobi's cells follow its signed-write table (13 management writes and
  Find My Pump) instead of the old "eight allowed signed writes".
- The bench bolus's options for a Mobi's dose-path checks, each built from existing messages:
  `--entries after` (the BG and carb entries once InitiateBolus is answered, Tandem's Mobi app's order);
  `--released-id` (InitiateBolus with a permission the pump released); `bolus cancel --before-reply`
  (CancelBolus written while InitiateBolus waits, on a link whose policy writes a cancel past a waiting
  request, with a plain cancel after it if the bolus still runs); `--drop before-reply` (the reply withheld
  from the link and the connection dropped on its first packet); and `bolus extended`, 0.05 U now and 0.05 U
  later in the form of Tandem's captured extended InitiateBolus, over the 15 to 30 minutes Tandem's Mobi app
  offers for that later part, never settled automatically. `bolus extended --two-hours` is the two-hour step's
  form: 0.05 U now and 0.2 U later over exactly 120 minutes (0.25 U in all), the smallest later part Tandem's
  Mobi app offers for 2 hours; every extended duration stays within the app's Control-IQ 1.0 limit of 2 hours. After a drop, a bolus above 0.05 U that still runs
  is cancelled as soon as the link is back. The 0.05 U cap, 12 an hour, saline attestation, the serial check
  and the unsettled-bolus block are unchanged; 0.10 U in all (0.25 U with `--two-hours`) is the extended
  bolus's only.

### Changed

- `HighestAamResponse` decodes a 10-byte reply, as pumpX2 does (it needed 11 before and left `aamId` 0); a
  shorter reply decodes nothing. `DismissNotificationRequest.parse` reads kind 4 as `.malfunction` (it read
  `.alert` before). Adding a case to the public `NotificationKind` breaks an exhaustive `switch` over it in a
  consumer; faBolus maps kinds by raw value and has none.
- `Bench/docs/BENCH-COVERAGE.md` describes the matrix and its regeneration as they are now; the removed
  `coverage` sweep is history.

## [0.19.0] — 2026-12-16

The Mobi's management writes and read surface. Its signed-write table gains the clock, the Dexcom G6 and G7
session, suspend and resume, the cartridge change and fills, and unpairing, each one a write a real Mobi is
on record accepting, plus Find My Pump as an untested write. The extended bolus is proved against Tandem's
captures, and the link follows the pump's clock after a clock change. On the read side: the pairing step a
Mobi advertises, PumpStatus, the temp-rate percent and the Mobi's snooze settings. The t:slim's table and
behaviour are unchanged. Not breaking for consumers.

### Added

- A Mobi's pairing step on discovery. `LinkState.pairingCandidates` is public: each `PairingCandidate` has
  its name, signal and last `PumpAdvertisement`, which keeps the raw manufacturer data and decodes Tandem's
  type-and-state byte, its `registration`, and `pairingStep` (`MobiPairingStep.onChargingPad` 0x11,
  `.readyForCode` 0x12, as jwoglom's driver reads it on real Mobis). `.discovered` now also comes when a pump's
  advertised step changes, and a packet without manufacturer data keeps the step heard last.
- PumpStatus (op 110/111), decoded as Tandem's Mobi app decodes it: `PumpStatusResponse` (a typealias of
  `UnknownMobiOpcode110Response`, which keeps pumpX2's name) gains `bitmask` and a flag per bit the app
  reads (0 to 10, 13 estimate, 14 cartridge installed, 15 ready for therapy). The app reads the cargo into
  that value in native code; the cargo is read as a little-endian u32, and pumpX2's three captures of a real
  Mobi's reply decode with bits 14 and 15 set. `PumpStatusRequest` typealias.
- `TempRateStatusResponse.percentage` (byte 3, unsigned): pumpX2 reads it there, Tandem's Mobi app's readable
  `TempRateStatusB` decode reads it there, and jwoglom's driver matches a running temp by it on real Mobis.
  No capture of this reply is on record; the oracle decodes the same fields from the same bytes.
- `SnoozeSettingsRequest` / `SnoozeSettingsResponse`: the Mobi's own read on op 116/117 (byte 0 enabled,
  byte 1 minutes), as Tandem's Mobi app's readable code decodes it. No real Mobi is on record answering it,
  so on a Mobi it starts untested and goes as a careful probe. It goes only to a Mobi; the t:slim keeps
  `GetSavedG7PairingCodeRequest` on op 116 and the Mobi still never gets that one. A request on such a shared
  opcode adopts `SharedOpcodeRequest`, and the link turns the parser's reply into the request's own;
  `ModelLinkPolicy.ownMeaning` and `refuses(_:)` let a model's own request through on a key it otherwise
  refuses.
- The Mobi's management writes are on its signed-write table (`SupportMatrix.allowedSignedWrites[.mobi]`):
  ChangeTimeDate, StartDexcomG6SensorSession, StopDexcomCGMSensorSession, SetDexcomG7PairingCode,
  SetG6TransmitterId, SuspendPumping, ResumePumping, Enter/ExitChangeCartridgeMode, Enter/ExitFillTubingMode,
  FillCannula and DisconnectPump. Each is a write a real Mobi is on record accepting: pumpX2's captures of
  Tandem's Mobi app sending it, with the Mobi's status-0 reply. Our bytes match each captured request's
  opcode, length and cargo (`MobiManagementWriteTests`; the stamp is taken from the capture), and the oracle builds the same packets, or, for
  ChangeTimeDate and SetG6TransmitterId, whose constructors its encoder can't choose between, decodes ours
  and checks their CRC and HMAC. Each keeps its risk and needs its own per-call grant: suspend, resume,
  entering cartridge change or tubing fill and the cannula fill `.delivery`, DisconnectPump `.destructive`,
  the rest `.settings`.
- The extended bolus is proved for a Mobi: both of Tandem's app's captured extended InitiateBolus requests
  (0.5 U half over 2 h; 2 U all over 8 h) match our bytes and the oracle's, and the Mobi's reply to the
  cancel of the first (status 0) is a fixed vector. InitiateBolus and CancelBolus were already on both
  models' tables; the table is keyed by message, not by cargo, so offering an extended bolus stays the
  caller's decision.
- Find My Pump on a Mobi, as an untested write: `PlaySoundRequest`, which Tandem's apps name
  `FindMyPumpRequest` (new typealiases `FindMyPumpRequest` / `FindMyPumpResponse`). Signed, empty cargo,
  `.benign`. Tandem's Mobi app sets its opcode and signing in native code, so its bytes rest on pumpX2's
  capture of Tandem's app sending it and a status-0 reply. The capture is from the same day as the Mobi
  DisconnectPump capture, seven minutes apart by their signed stamps, so the pump was very likely a Mobi, but
  that is inferred, not recorded. The feature bit that advertises it isn't named: the review's sources
  disagree (CONTROL bit 22 or 27) and the bitmask is in native code. The t:slim still never gets it (P1
  refused it).
- Captures in jwoglom/TandemKit's tests (MIT) that it records as from a Mobi, the extended bolus and its
  cancel reply, are fixed test vectors, attributed in `NOTICE.md`, `THIRD_PARTY.md` and `docs/SBOM.md`.

### Changed

- Not breaking: `LinkEvent.discovered` keeps its four values. `PairingCandidate` moved from internal to public,
  with `registration` now computed from its advertisement. `discovered` reports the name heard last when the
  packet that changed the step carried none.
- A pairing candidate keeps its last advertisement with manufacturer data when a packet carries none, so the
  pairing scan's timer can stop on a pump whose newest packet had no data (before, that packet cleared its
  registration state).
- The t:slim's table is unchanged (its eight writes). A write only the Mobi allows is refused to a t:slim and
  to a pump whose model isn't known yet. For consumers: such a write submitted before the link is ready now
  reports `.notReady` rather than `.signedWriteNotAllowed`, since some model allows it; once the model is
  known the t:slim still gets `.signedWriteNotAllowed`. No public API changed.
- A reply to one of these writes from a Mobi may come back `unverifiedSignature`, as any Mobi reply may; a
  caller treats an unverified reply to any of them as an unknown outcome, as it does for a bolus.
- After an accepted ChangeTimeDate the link follows the pump's new clock: the pump answers from the clock it
  set, and later signed replies are stamped from it, so without this the reply and every signed reply after
  it read as stale (`.unknown(.staleSignedReply)`) until TimeSinceReset was read again. A verified reply's
  own time becomes the clock; an unverified one's can't be trusted, so the clock follows the time asked for.
- The link doesn't act on DisconnectPump's outcome: what a Mobi does after it is on no record, and a drop after
  it starts the reconnect ladder as any drop does. A caller that sends it stops the link and forgets the
  pairing.

### Fixed

- A link drop after two overlapping op-77s is the answer to each. When a Mobi cancel was out beside another
  request and both drew an op-77 inside one settle window, the earlier one was classified as if the link had
  stayed up, and a drop inside the window was tied only to the later one, so a read that makes the pump drop
  the link could cost another connection before it was held back. Each op-77 now waits for its own settle
  window: a drop inside it records `.unsupported` or `.droppedAfterError` for it, or counts toward it
  sitting out, as a single op-77 does, and an op-77 whose window passed before the drop is classified as
  the link staying up. The span names an unsupported command if one was answered, else the latest op-77.
  A single op-77 is handled as before.
- The bench planner reads the link's per-model policy (`LinkConfiguration().policy(for:)`), not only the
  message tags: a command the policy refuses (op 116, `GetSavedG7PairingCodeRequest`, on a Mobi) and every
  command of a session outside the model's API window (a Mobi below 3.8 or at 4.0 and up) are `notApplicable`.
  The bench coverage matrix's Mobi cells are replanned at API 3.8.

## [0.18.0] — 2026-12-16

The Mobi is a model the link can identify and gate: identification once per connection, a link policy per
model, model-scoped evidence and a signed-write table per model. The link still connects to the t:slim X2
only by default (`LinkConfiguration.supportedModels == [.tslim]`); faBolus turns the Mobi on later. The
t:slim's behaviour is unchanged: its policy is what the link did before.

### Breaking for consumers

- `LinkFailure` has three new cases, `modelNumberMismatch(model:reported:)`, `unsupportedAPI(model:_:)` and
  `pairingSchemeNotAllowed(_:)`: an exhaustive `switch` over it (faBolus's `PumpSession.failure(_:)`) must
  map them. Each stops the link until the caller connects again.
- The hold window is per model. `LinkConfiguration.holdWindow` still compiles but is the t:slim's; read
  `LinkState.holdWindow` for the pump at hand once the link is ready.
- `SupportMatrix.isAllowedSignedWrite(_:)` is now `isAllowedSignedWrite(_:on:)` (or `(_:onAnyOf:)`), and
  `allowedSignedWrites` is keyed by model.
- `CreateIDPRequest` and `RenameIDPRequest` initializers are failable; `ApiVersionResponse.family` and
  `isMobi` are gone; `SetModesRequest.ModeCommand` cases 0, 5 and 6 are renamed and renumbered.
- A request held by the Mobi's bit-19 pause waits with no limit, and its deadline starts only when it is
  written: a caller that can't wait forever bounds it itself and cancels it.

### Added

- `identify(_:stored:config:)`, the one identification step, run when the handshake has read the API
  version and PumpVersion. The model comes from the advertised name prefix, else the stored pairing, and is
  checked against PumpVersion's model number (byte 44; t:slim X2 1000354, Mobi 1004000, from pumpX2's
  captures of both, which PumpVersionB carries too) and against `supportedModels`. Any disagreement refuses
  the connection (`.failed`, the span closing `identityRejected`); it never makes the pump another model.
  New failures: `modelNumberMismatch(model:reported:)`, `unsupportedAPI(model:_:)`,
  `pairingSchemeNotAllowed(_:)`. `PumpIdentity.reportedModelNumber`, `PumpModel.modelNumber` and
  `PumpModel(modelNumber:)`. A t:slim reporting a number not on record still connects, as before; only
  another model's number refuses it. A Mobi must report its own. A pump with no name and no stored model
  takes the model its number names.
- `ModelLinkPolicy` (`LinkConfiguration.policies`, `policy(for:)`), what differs by model. A pump whose
  model isn't known gets the t:slim's. The Mobi's:
  - pairing: J-PAKE only; a 16-character code for a Mobi is refused before a byte is sent;
  - API window: 3.8 up to below 4.0, as Tandem's Mobi app (owner, for connecting and delivering); a Mobi
    outside it is refused;
  - reconnect: the first drop of a ready link since it last held reconnects at once, as jwoglom's driver
    does (owner); a second drop before it holds, a failed connect and an empty rescan still climb the
    ladder;
  - bit 19 (`pumpCommunicationsSuspended`): pauses every request not yet written, a cancel included, with
    no time limit, until the next notice without the bit; a disconnect or authenticating ends it; requests
    already written run on, exactly as Tandem's Mobi app (owner). `Connection.requestsPaused`;
  - cancel: a `CancelBolusRequest` goes to the head of the queue and is written while another request
    still waits for its reply, in its own slot, as Tandem's Mobi app (owner). Each reply answers its own
    request by txId; a drop, a write failure with no txId, or a deadline leaves each unknown;
  - reply matching: an op-77 answers the request on the wire only if its first byte names that request's
    opcode, since other apps' replies reach every subscribed app on iOS;
  - signed replies: a reply whose HMAC doesn't verify is taken, marked `LinkReply.unverifiedSignature`
    (`ResponseParser.parse(…, requireSignature: false)`); one with no trailer, or on a link with no key,
    still isn't, and an op-77 that doesn't verify is still never a refusal. One that verifies is checked for
    freshness as before. A caller must treat an unverified reply to a dose request as an unknown outcome,
    never as success or a refusal;
  - op 116 (`GetSavedG7PairingCodeRequest`) is refused (`ModelLinkPolicy.refused`): Tandem's Mobi app has it
    as its snooze-settings read, and pumpX2's one vector reads either way. Other pumps get it as before.
- `ApiVersion.mobi_v3_11` (pumpX2's `MOBI_API_V3_11`, Mobi 7.9.2.0) and `ApiVersion.v4`.
- `SupportEvidence.Scope.modelAPI(_:_:)` and `.model(_:)`, and `SupportEvidence.Source.record`. Mobi class
  evidence, only from records of real Mobis answering (pumpX2's captures and history logs, a third-party iOS
  app's field use, jwoglom's captures): the handshake reads, PumpVersionB, software info, LastBolusStatus C,
  op 110, CurrentBolusStatus, BolusPermission, InitiateBolus, CancelBolus, DismissNotification,
  RemoteBgEntry, and the settings and management writes captured with status 0. Nothing a Mobi isn't on
  record answering; no Mobi op-77 is on record, so nothing is suspected.
- `PumpSoftwareInfoResponse` (a Mobi's 51-byte reply to op 143) and `SoftwareInfoReply`, which decodes an
  op-143 reply by model.
- `ActiveAamBitsRequest(aamType:)`: the request carries the one byte naming the alert kind, as Tandem's Mobi
  app sends it (its enum order, inferred from its code).
- `SetDexcomG7PairingCodeResponse.pairingStatus`, byte 1 as Tandem's Mobi app reads it (0 success, 3
  invalid pairing code).
- `ChangeControlIQSettingsRequest.ChangeMask` and `changeMask:` (default `.enabled`, pumpX2's default and
  today's bytes).
- `mobiCGMStatusRequest(secondaryFeatures:)`: status C when the secondary features report dynamic warm-up,
  else B, never A, as Tandem's Mobi app.
- `isValidIDPName(_:)`.
- Two replies captured from a real Mobi, from jwoglom/TandemKit's tests (MIT, `LICENSES/jwoglom-tandemkit.txt`),
  as fixed test vectors: LastBolusStatus C and PumpVersionB; and pumpX2's PumpVersion captures from both
  models.

### Changed

- `SupportMatrix.allowedSignedWrites` is one table keyed by model. The Mobi's is the t:slim's eight, so
  turning a Mobi on sends no message bytes the t:slim doesn't. `isAllowedSignedWrite(_:on:)` and
  `isAllowedSignedWrite(_:onAnyOf:)` replace `isAllowedSignedWrite(_:)`; a pump whose model isn't known gets
  only the writes every model allows.
- Class evidence applies to any known model, matched by its scope (it applied only to a t:slim).
- The hold window is per model (`ModelLinkPolicy.holdWindow`; t:slim 10 s, as before). `LinkState.holdWindow`
  gives the one for the pump at hand; `LinkConfiguration.holdWindow` is now read-only, the t:slim's.
- A jumped cancel and the request it overtook are the only two ever out at once: nothing else is written
  while the cancel waits.
- `SetModesRequest.ModeCommand` follows Tandem's Mobi app: `stopAll` 0, `eatingSoonOn` 5, `eatingSoonOff` 6
  (pumpX2 has stop-all at 5 and eating soon at 6 and 7, all marked unsupported by firmware). 1 to 4 are
  unchanged.
- `CreateIDPRequest` and `RenameIDPRequest` return nil for a name over 16 UTF-8 bytes or with a zero byte,
  instead of trapping, so a name always ends with a zero on the pump and is never cut.
- An op-77 that lands while another waits out its settle window (possible with a jumped cancel) no longer
  costs the earlier one its verdict: the earlier is classified first (BAD_OPCODE recorded, a read's retry
  kept).
- `LinkFailure` conforms to `Error`.

### Fixed

- `CommonSoftwareInfoResponse` needed 60 bytes to decode, one more than t:connect reads and pumpX2 builds
  (59); a 59-byte reply decoded to nothing.
- `SetDexcomG7PairingCodeResponse.accepted` read only byte 0, so a reply naming an invalid pairing code read
  as accepted.

### Removed

- `ApiVersionResponse.family` and `isMobi`, an unused table that read the model from the API version.

### Guesses (recorded in code, unverified on a Mobi)

- The Mobi's hold window, 20 s: past the ~15 s at which pumpX2 records a Mobi renegotiating its link on
  Android. Tune after an iOS soak.
- Bounding the at-once reconnect to the first drop in a row, so a pump that drops every link can't loop.
- What sets bit 19 on a Mobi, and for how long; and what a Mobi does with two control requests outstanding.
- An op-77 naming its request in byte 0 (as jwoglom's driver matches it; no Mobi op-77 is recorded).
- A Mobi running without the signed-reply check, until a bench shows its replies verify.
- The meanings Tandem's Mobi app gives to SetModes 0, 5 and 6, ActiveAAM's type byte, the G7 pairing
  status byte and op 116; the pumps' answers to them are unrecorded.
- Whether a pump honours a Control-IQ change mask other than "enabled" alone.
- RemoteCarbEntry, BolusPermissionRelease and UserInteraction on a Mobi: in its table, untested writes.

## [0.17.0] — 2026-12-14

The unstable-connection report no longer fires for a pump that is only out of reach. faBolus pins this
release.

### Changed

- `connectionUnstable` counts only drops of a link that was ready (authenticated, handshake done), in a row
  with no hold between: `connectionUnstable(drops:)` and `LinkConfiguration.unstableAfterDrops` replace
  `connectionUnstable(flaps:)` and `unstableAfterFlaps`. A connect that fails or a rescan that finds nothing
  is a pump out of reach, not a link that can't hold, and no longer counts; it was raising the report about a
  minute and a half after the phone and pump were apart. The reconnect ladder and its cooldowns are unchanged.

## [0.16.1] — 2026-12-10

The profile reads are no longer held back on API 2.5 pumps. faBolus pins this release.

### Fixed

- `IDPSettingsRequest` and `IDPSegmentRequest` were suspected on every API 2.5 t:slim, from a bench sweep on
  P1 that sent them with no cargo (they take a profile ID, and a segment index, from a ProfileStatus reply).
  They now go out as ordinary untested reads, as t:connect sends them to every t:slim after each
  ProfileStatus reply. A unit that rejects one answers op-77 and, on API 2.5, drops the link. After one such
  drop the read is suspected and probed again on a later connection; after two, or one op-77 naming
  BAD_OPCODE, it is recorded unsupported for that unit and held back. The bench no longer builds them without
  a profile ID.

## [0.16.0] — 2026-12-10

CGM status C: the sensor's time left and warm-up on pumps where t:connect reads it in place of status B, and
the CGM's type, Libre 3 among them.

### Added

- CGM status C: `CGMStatusCRequest` (op 204) and `CGMStatusCResponse` (op 205, 24 bytes), status B's fields
  with the sensor's warm-up and the warm-up left. t:connect reads it in place of B on a pump with dynamic CGM
  warm-up. `PumpFeaturesV2Response.dynamicCGMWarmupSupported` reads t:connect's bit of that name from the
  secondary feature set (index 6, bit 0x200); that this bit sets the flag t:connect checks is matched by name.
  The request is gated at Mobi API 3.8, as pumpX2 gates it.
- `CGMSensorType` (`notApplicable`, `dexcomG6`, `libre2`, `dexcomG7`, `libre3`, `unknown(Int)`) and
  `sensorType` on `CgmStatusV2Response` and `CGMStatusCResponse`, in t:connect's `CGMType` numbering.

## [0.15.0] — 2026-12-10

The CGM session state: `sessionActive` now means SESSION_ACTIVE, and `sessionState` names every state.

### Added

- `CGMSessionState` (`stopped`, `startPending`, `active`, `stopPending`, `unknown(Int)`), and
  `sessionState` on `CGMStatusResponse` and `CgmStatusV2Response`: byte 0 in pumpX2's
  `CGMStatusResponse.SessionState` numbering, which t:connect's `SessionStateEnum` matches.

### Fixed

- `sessionActive` on `CGMStatusResponse` and `CgmStatusV2Response` was true for state 1, which pumpX2 and
  t:connect call START_PENDING, and false for 2, SESSION_ACTIVE. It is now true only for 2 (a behavior
  change for anyone reading it). t:connect's Control-IQ display counts start pending as a session too, so
  an app that needs both reads `sessionState`.

## [0.14.0] — 2026-11-15

The link review: a reconnect cooldown that holds in the background, an unanswered subscription that can no
longer hold up requests, and catch-up after suspension in the right order. faBolus pins this release.

### Added

- `TransportCommand.delayedConnect(_:startDelay:)` and `TransportCommand.cancelPendingConnect(_:)`
  (breaking for exhaustive switches: a `LinkTransport` must perform both). `CoreBluetoothTransport` passes
  the delay as `CBConnectPeripheralOptionStartDelayKey`.

### Changed

- In the background, when background time ends or none is given during a reconnect cooldown, the pending
  connect now goes out with the rest of the cooldown as its start delay (whole seconds, at least 1),
  instead of at once. This changes what 0.8.0 recorded: at once, a pump that drops every link looped
  connect, authenticate, drop while the app was suspended. The foreground timer is unchanged. Coming to
  the foreground during the delay cancels it and runs the timer for what is left; after the delay, the
  pending connect is reissued as before. A system that rejects
  the option (`CBError.invalidParameters`) gets a plain connect, with no flap, and no delay is tried again.
  That bluetoothd holds the delay while the app is suspended is unverified on a phone (`WIP-REGISTER.md`).
- The link's drop record (a read that drops the link sits out) is kept per pump, for the last four, so
  `stop`, a pairing scan, or trying another pump no longer forgets the paired pump's.

### Fixed

- A request on an optional characteristic whose first subscription iOS never answered (or answered not
  notifying) was taken and never sent, and held up every request behind it, a cancel included. Such a
  characteristic is now unavailable once the link is ready, and requests on it end
  `notSent(.characteristicUnavailable)`. The subscription is asked for once more, and a confirmation
  makes it available again.
- A hold or settle window that ended while the app was suspended no longer sends a queued request before
  the input that woke the link is applied. A disconnect, `stop` or cancel then tore down a request it had
  just written, reported unknown.
- A connect failure that answers the link's own cancel of a pending connect (within 5 s) isn't counted
  as a failure.
- Doc comments: `holdWindow` (a later drop waits the base cooldown, not reconnects at once),
  `pairingScanTimeout` (the scan stops at the timer, pumps listed or not, unless the strongest pump
  accepts connections first; 0.8.0's entry says it runs until a pump is picked), and `connect` (for the
  pump already being kept, the ladder stays).
- Bench: `bolus cancel --overlap` clears the held status write when the cancel isn't written.

## [0.13.0] — 2026-11-15

What a saline bench on a t:slim at API 4.0 showed: the carb entry's default, and notes on the snapshot,
LastBolusStatus C, BolusCompleted and a signed refusal. faBolus pins this release.

### Added

- Bench: a therapy read, CGM status B, ControlIQIOB beside the snapshot, the notifications showing by id,
  a bolus permission held with no bolus, boluses up to 0.5 U with a BG of 20 to 600 and with the link
  dropped on purpose, `bolus cancel --once-delivering`, 12 bench boluses an hour, a saved JPAKE pairing
  that later runs resume, and `PUMP_BENCH_SERIAL`. The BG entry goes before the carb entry, as the app
  sends them, and a bolus never seen active is settled from history's completed record.

### Changed

- `RemoteCarbEntryRequest`'s `unknown` defaults to 1, as in every pumpX2 capture: a t:slim at API 4.0
  refuses the entry with 0. A caller that relied on the default now sends 1 there.
- Doc comments: the calculator snapshot's bytes 20-23 (bolus insulin in the last 60 minutes),
  `mudaliarTotalIOB`, LastBolusStatus C after a cancel before delivery starts (it keeps naming the bolus
  before), BolusCompleted's status 0 for a cancel, and why a signed refusal off the pump's clock reads as
  `staleSignedReply`.

## [0.12.0] — 2026-11-13

CGM status B and UserInteraction for a t:slim, the grace-period alert names, and a first pairing the pump
drops. faBolus pins this release.

### Added

- `LinkFailure.pairingDropped` (breaking for exhaustive switches): a first JPAKE pairing whose link drops
  during authentication twice in a row ends there instead of climbing the reconnect ladder, as Mobi takes
  a drop there for a wrong code. `LinkConfig.pairingDropsToFail` (2) and `ReconnectLadder.pairingDrops`.
- CGM alert names 28 (check sensor), 29 (ESA), 31 (grace period started) and 32 (grace period ending).

### Changed

- `CgmStatusV2Request` (CGM status B) is no longer Mobi-only, as t:connect asks a t:slim for it.
- `UserInteractionRequest` is on the signed-write allowlist (now eight), as t:connect sends it at API 3.0
  or later; it leaves the bench-only list.

### Removed

- CGM alert 39's name, which t:connect doesn't give it.

## [0.11.0] — 2026-11-13

Names and decodes for faBolus's cartridge marks and stopped-bolus names, and for its calculator taking the
snapshot's own reading; LastBolusStatus C can now go to a t:slim. faBolus pins this release.

### Added

- `InsulinStatusResponse.fillStatus` (byte 2: normal, plus, low, empty).
- `LastBolusStatusV2Response.endReason` (byte 13) and the shared `BolusEndReason`;
  `LastBolusStatusV3Response.standardBolusStatus` (no record, stopping, finished) and
  `standardBolusEndReason`.
- `BolusCompletedHistoryLog.completionStatus`, named.
- `BolusCalcDataSnapshotResponse.readingTimestamp`, `readingSecondsSincePumpReset` and `readingStatusId`
  (bytes 26, 30 and 34): when its reading was taken and the reading's status. Unverified on a t:slim;
  pumpX2's two recorded snapshots move both clocks by exactly the 1200 s between them.
- `PumpFeaturesV2Response.blePumpControlSupported`, read from the main feature set only.
- `ApiVersion.v3_1`.

### Changed

- `InsulinStatusResponse.isEstimate` is now `fillStatusId` (breaking).
- `LastBolusStatusV3Request` is no longer Mobi-only: it is floored at API 3.1, as t:connect asks a t:slim
  for it. The bench's untagged copy of it is removed.

## [0.10.0] — 2026-11-13

The home screen mirror's status and bolus icons are decoded, so faBolus can show a bolus or an automatic
bolus running, the transmitter out of range and a calibration due. faBolus pins this release.

### Added

- `HomeScreenMirrorResponse.statusIcon0Id` and `statusIcon1Id` (bytes 2 and 3), and `statusIcon0`,
  `statusIcon1` and `bolusStatusIcon` naming them and byte 4 with pumpX2's ids (the transmitter or the
  transmitter out of range; a calibration's blood drop; a bolus, an automatic bolus, two locks), or `nil`
  for an id outside each set. The offsets are pumpX2's, and which icon a t:slim shows when is unverified.

## [0.9.0] — 2026-11-13

The home screen mirror's basal icon is named, so faBolus can show a suspended pump and a pump-set temp
rate. faBolus pins this release.

### Added

- `HomeScreenMirrorResponse.basalStatusIcon`: byte 5 named with pumpX2's `BasalStatusIcon` ids (basal,
  zero basal, temp rate, zero temp rate, suspend, Basal-IQ suspend, increase, attenuated, hide), or `nil`
  for an id outside that set. Which icon a t:slim shows in which delivery state is unverified.
- Bench: `bolus cancel --overlap` writes the cancel while a CurrentBolusStatus read still waits for its
  reply, as Mobi writes a cancel, to check whether a t:slim takes two requests outstanding. The bench
  transport holds the read's write back until just before the cancel's; the link is unchanged.

### Fixed

- `HistoryLogRequest`'s doc: `startLog` is the newest entry wanted, and the pump streams down from it,
  newest first, as t:connect and Mobi send it. It said the entries start there.

## [0.8.0] — 2026-11-12

Reconnecting never gives up and waits t:connect's cooldown, and the pairing scan follows Mobi's rules.
faBolus pins this release.

### Changed

- Reconnecting never stops. After every drop or failed connect the link waits a cooldown, as t:connect does
  after a connection error, a drop after the link held included: 1 s, 3 s after a supervision timeout and
  10 s after a failed connect, doubled for each failure in a row since the link last held, up to 30 s.
  The wait is the same in the background. The fixed 5-10-20-30 s foreground ladder, its jitter, the
  8-flap stop and `LinkPhase.exhausted` are gone (`LinkConfiguration.backoff`, `backoffJitter`, `maxFlaps`).
- `PumpConnection` takes a `LinkBackgroundTime`, which keeps a cooldown timed in the background; when it
  ends first, or without one, the pending connect goes out at once.
- The pairing scan lists only pumps stronger than -75 dBm and reports repeated advertisements, so a pump
  brought closer appears. It fails as `pumpNotFound` after 120 s from its start, not 30 s, unless the
  strongest pump found advertises that it is accepting connections first, as Mobi does; the scan itself
  runs until a pump is picked. `TransportCommand.scan` says whether to report repeats; a listed pump is
  reported again only when its signal moves by 5 dB.
- A drop after the link held now counts toward the cooldown's doubling, and so toward
  `connectionUnstable`: a held drop and two quick ones after it report the link unstable.

### Added

- `PumpRegistrationState`, read from Tandem's manufacturer data, and `manufacturerData` on
  `LinkInput.discovered`.
- `LinkInput.backgroundTimeEnding`.

## [0.7.0] — 2026-11-12

The link clears the pump's qualifying events when it becomes ready, and after a signed write that held a
clear back. faBolus pins this release.

### Fixed

- The qualifying-events characteristic is cleared once when the link becomes ready, as t:connect does
  after authenticating, so notices from the handshake or an earlier connection are not left set.
- A notice that arrives while a signed write is on the wire is still cleared, as soon as the write's
  reply, failure or deadline frees the wire. Before, its clear was skipped and never sent.

## [0.6.0] — 2026-11-11

The CGM state, Check BG and EGV status, the calculator snapshot's ACK, glucose and auto-fill bytes, and
P2's support entries without the rejections an old app recorded. faBolus pins this release.

### Added

- `HomeScreenMirrorResponse.cgmAlertIcon` (`CGMAlertIcon`, with `isStartup`) and `isCheckBG` for trend
  icons 8-13; `EGVStatus` and `egvStatus` on the EGV replies.
- `BolusCalcDataSnapshotResponse.isAck` (byte 0), `glucoseReading` (bytes 1-2) and `isAutopopAllowed`
  (byte 37); `LastBolusStatusV2Response.isValid` (byte 0).

### Changed

- `BolusCalcDataSnapshotResponse.correctionFactor` is now unavailable (breaking): use `glucoseReading`.
  Bytes 1-2 hold a glucose reading in recorded snapshots, and the correction factor is `isf`, so code
  that read it as a correction factor now fails to compile instead of sizing doses from a glucose.
- `maxBolusHourlyTotal` is documented as the insulin bolused in the last hour, not a configured ceiling.
- `SupportMatrix`: P2 no longer lists InsulinStatus, HomeScreenMirror and CurrentBatteryV2 as rejected.
  Those entries came from an app that counted any error reply as a rejection; only LoadStatus stays.

## [0.5.0] — 2026-11-11

The bench tools for the t:slim bench runs, and a fix to the 6-digit pairing. faBolus pins this release.

### Added

- The `BenchWrites` package trait, off by default (tools version 6.1). With it, `SupportMatrix` allows two
  more signed writes, UserInteraction and ChangeTimeDate, for bench runs. Only the bench package enables
  it, so an app's build has neither.
- Bench: read-only diagnostics in `TandemBenchHarness` (`features`, `history`, `snapshot`, `cgm`,
  `lastbolus`, `statusreads`, `api`, `notices`, and `monitor`'s reconnect, notice and battery logs),
  transcripts of every run, the bench writes (`userinteraction`, `settime`, `clearcheck`) and the
  saline-only `bolus` command.

### Fixed

- `PairingCoordinator`: a J-PAKE key confirmation that doesn't verify is reported as
  `PairingError.keyConfirmationFailed`, which the link counts as the pump rejecting the code. Before, a
  wrong 6-digit code (or a stored secret the pump no longer has) was taken as a lost frame, and the link
  retried the same code.

## [0.4.0] — 2026-11-01

The library as the rebuilt faBolus app uses it. faBolus 0.4.0 pins this release. The last `main` before
it is tagged `v1-final`.

### Added

- `TandemLink`: the connection as a pure state machine. `LinkReducer.reduce(state, input)` returns the new
  state and the effects, and owns the phases, the reconnect ladder, the one-in-flight request queue with
  txId matching, op-77 classification and probing. `PumpConnection` (TandemBLE) runs it over
  CoreBluetooth and replaces `PumpBLEClient`.
- `SupportMatrix`: which commands a pump answers, with evidence per unit and firmware, replacing the
  static minimum-API floor. `allowedSignedWrites` lists the signed writes ever sent; the link refuses any
  other before a byte is built.
- `PumpConnection.send(_:allowing:)` grants write risk for one call, so no elevation can stick.
- Every history-log type pumpx2 decodes, field for field, and upstream's alert identifiers and firmware
  names.
- `BolusPermissionRelease` among the allowed signed writes.

### Changed

- The pumpx2 oracle is re-pinned to `456018a5`, and the parity tests run it as one long-lived JVM.
- The bench tooling moved into its own package, `Bench/`, which the library never links.
- The quality gates run on Xcode 27.2 through `scripts/check.sh`.

### Fixed

- EC-JPAKE sends full-length proof scalars and accepts short incoming rounds, as pumpx2 does. Before,
  a scalar written a byte short corrupted round 1, and roughly 1 pairing in 100 failed.
- The HMAC on an op-77 error reply on the CONTROL characteristic is verified, like every signed reply.
- `Packetize` rejects input it can't frame.

## [v1-final] — 2026-10-31

The last `main` before the rebuild. Since 0.2.0 it added legacy (16-character) pairing for older
firmware (`PairingAuth.createV1`, `LegacyPairingCoordinator`, chosen automatically from the code) and the
26-byte CONTROL form of the op-77 error reply, both checked on an API 2.5 t:slim X2.

## [0.2.0] — 2026-07-20

### Changed

- The top-level `build/` directory is git-ignored.

## [0.1.0] — 2026-07-18

### Added

- The protocol stack: `TandemMessages` (framing, opcodes, request and response models, packetization),
  `TandemAuth` (6-digit EC-JPAKE pairing and per-command HMAC signing, through vendored Mbed TLS) and
  `TandemBLE` (the CoreBluetooth central), with every outgoing message byte-exact against pumpx2's
  `cliparser` oracle. A signed 0.10 U saline bolus was delivered on a pump.

[Unreleased]: https://github.com/faBolus-app/TandemKit/compare/v0.23.0...HEAD
[0.23.0]: https://github.com/faBolus-app/TandemKit/compare/v0.22.0...v0.23.0
[0.22.0]: https://github.com/faBolus-app/TandemKit/compare/v0.21.0...v0.22.0
[0.21.0]: https://github.com/faBolus-app/TandemKit/compare/v0.20.0...v0.21.0
[0.20.0]: https://github.com/faBolus-app/TandemKit/compare/v0.19.0...v0.20.0
[0.19.0]: https://github.com/faBolus-app/TandemKit/compare/v0.18.0...v0.19.0
[0.18.0]: https://github.com/faBolus-app/TandemKit/compare/v0.17.0...v0.18.0
[0.17.0]: https://github.com/faBolus-app/TandemKit/compare/v0.16.1...v0.17.0
[0.16.1]: https://github.com/faBolus-app/TandemKit/compare/v0.16.0...v0.16.1
[0.16.0]: https://github.com/faBolus-app/TandemKit/compare/v0.15.0...v0.16.0
[0.15.0]: https://github.com/faBolus-app/TandemKit/compare/v0.14.0...v0.15.0
[0.14.0]: https://github.com/faBolus-app/TandemKit/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/faBolus-app/TandemKit/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/faBolus-app/TandemKit/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/faBolus-app/TandemKit/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/faBolus-app/TandemKit/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/faBolus-app/TandemKit/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/faBolus-app/TandemKit/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/faBolus-app/TandemKit/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/faBolus-app/TandemKit/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/faBolus-app/TandemKit/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/faBolus-app/TandemKit/compare/v1-final...v0.4.0
[v1-final]: https://github.com/faBolus-app/TandemKit/compare/v0.2.0...v1-final
[0.2.0]: https://github.com/faBolus-app/TandemKit/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/faBolus-app/TandemKit/releases/tag/v0.1.0
