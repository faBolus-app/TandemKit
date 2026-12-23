# TandemKit bench tooling

> [!CAUTION]
> Bench pumps only, never connected to a person. A bolus or a resume is sent only once the person at the
> bench attests that the cartridge holds saline, or, for a bolus, that the pump has no cartridge.

A separate SwiftPM package so none of this can be linked into an app. It depends on the parent
package's library products and adds:

| Target | What it is |
| --- | --- |
| `TandemBench` | Bench session planning, the command-coverage matrix, the bench-bolus planner and the decoders the harness prints with. |
| `TandemBenchHarness` | The bench CLI against a real t:slim X2 or Mobi, on the app's `PumpConnection`: the read-only diagnostics, `monitor`, `dismiss`, and the bench writes. |
| `TandemBenchTests` | Unit tests for the planner, the matrix and the harness's decoders (no hardware). |

## Running it

From the repository root:

```bash
swift build --package-path Bench
```

```bash
swift test --package-path Bench
```

Hardware runs go through the executable, not `swift test`: macOS aborts a process that touches
CoreBluetooth without a Bluetooth usage string, and only the executable embeds one (see
`Package.swift`). Run it from a terminal that has Bluetooth permission, with the pump's pairing code in
`PUMP_PAIRING_CODE`:

```bash
PUMP_PAIRING_CODE=<code> swift run --package-path Bench TandemBenchHarness monitor
```

`swift run --package-path Bench TandemBenchHarness help` lists every command. Each one prints the
raw reply bytes with a decoded line and ends with `RESULT` lines, and each run writes a transcript to
`~/.tandemkit-bench/transcripts/` (or `PUMP_TRANSCRIPT_DIR`): every printed line plus every packet in
both directions, with the pairing exchange redacted. `PUMP_RECORD_PAIRING=1` keeps the pairing
exchange, for a pairing test built from a real one; a transcript made with it stays private, because
it can help someone work out the pairing code. A line typed during a run is stamped into it as a
`NOTE`, to mark what was done at the pump.

A 6-digit (JPAKE) pairing is saved, with its code, in `~/.tandemkit-bench/pairing-<peripheral id>.json`
(readable by you only), and a later run with the same `PUMP_PERIPHERAL_ID` and code resumes from it, so
the pump needn't be in pairing mode again. Delete the file to pair afresh.

| Command | What it reads or does |
| --- | --- |
| `scan` | Lists pumps in pairing range, each with Tandem's manufacturer data byte by byte: the authentication byte, the pump-type nibble, the state nibble and, on a Mobi, the pairing step (0x11 on the charging pad, 0x12 after the double-press). |
| `api` | The API version and the pump's software versions. |
| `features [all\|legacy\|N..]` | The PumpFeaturesV2 sets by index (main, control and Dexcom by default; `all` adds the rest), every set bit by its pumpX2 name, and main-set bits 28 (`BLE_PUMP_CONTROL_SUPPORTED`) and 10 (`CONTROL_IQ_SUPPORTED`) called out. Below API 2.5, the legacy PumpFeaturesV1. |
| `history [status\|anchor\|oldest\|cap..]` | The log's oldest and newest sequence numbers, which end of a page `startLog` names, and whether a page of 251-255 records is cut at 250. |
| `snapshot [samples] [seconds]` | The bolus-calculator snapshot byte by byte, and where the CGM reading and its timestamp sit in the bytes pumpX2 doesn't decode; then ControlIQIOB, to compare with the snapshot's IOB. |
| `cgm [minutes]` | The home-screen icons byte by byte (CGM alert, basal, bolus, Control-IQ state), the EGV status, the CGM session, and CGM status B (the session's time left and the grace flag). |
| `therapy [minutes]` | CurrentBasalStatus (byte 8 bit by bit), the temp rate, ControlIQIOB and NonControlIQIOB (with the time left), and the active profile's values (the target BG at byte 4), once a minute. On a Mobi the basal and TempRateStatus (percent and time) come first, the read Tandem's Mobi app makes for a temp rate; on a t:slim, TempRate. |
| `statusreads` | InsulinStatus (byte 2, the fill status, by the names Tandem's Mobi app gives it), HomeScreenMirror, CurrentActiveIdpValues and CurrentBatteryV2 (bytes 0 to 2), once each, then the reminders, alerts, alarms and CGM alerts showing, by id (the id `dismiss` and `clearcheck` take). On a Mobi these are Tandem's InsulinGauge and CurrentBatteryB, on the same opcodes. |
| `lastbolus` | LastBolusStatus forms C (0xBA), B and A. A Mobi is on record answering C; whether a t:slim does is what the read shows. |
| `monitor [--poll S\|off] [--battery S] [--minutes M]` | Holds the link and reads status every S seconds, or with `off` only the battery. Logs every drop, every reconnect's timing, every pump notice (and the pump clock after a time-change notice), the battery trend and the request rate. The 24-hour hold check, the range edge and the battery cost of a held link. |
| `notices [minutes]` | `monitor --poll off`: the pump's notices with nothing else on the link, for notice bit 19. |
| `dismiss [--chunk 18] <kind> <id>` | Dismisses one pump notification once the link has held. `--chunk` re-cuts the control write's packets at that size in the bench transport, for the chunk-size check. |

The bench writes and the bench bolus check the pump's serial number before anything goes out: typed at a prompt, or taken from `PUMP_BENCH_SERIAL` when that is set. Either way a different pump refuses it:

| Command | What it sends |
| --- | --- |
| `userinteraction` | One UserInteractionRequest (API 3.0 and up), then 60 s of notices. Needs `PUMP_BENCH_WRITES=1`. |
| `permission [seconds]` | One BolusPermission, held that long (default 120 s) and released, with no carb or BG entry and no InitiateBolus: whether the pump revokes it (notice bit 31) when it lapses or when its own bolus screen opens, and on bit 31 why (BolusPermissionChangeReason, op 168/169, a careful probe on a pump that hasn't answered it). Needs `PUMP_BENCH_WRITES=1`. |
| `suspend` | A Mobi only: one SuspendPumping, with CurrentBasalStatus before and 5 s after. Refused while a bolus is active. Needs `PUMP_BENCH_WRITES=1`. |
| `resume` | A Mobi only: one ResumePumping, the same. The basal starts again, so it also needs `PUMP_SALINE_ATTESTED=1`. |
| `settime [--plus5]` | ChangeTimeDate with the pump's own time (a no-op), then with `--plus5` five minutes on and back; reads the clock back and the history. Needs `PUMP_BENCH_WRITES=1`. |
| `clearcheck <kind> <id>` | One DismissNotification, then the notification's bit at 2, 30 and 120 s, and the history records since. |
| `bolus <units\|carb\|correction\|cancel>` | One bolus, 0.05 U; `--units` (0.05 to 1 U, in 0.05 U steps) only for one stopped as it starts, `cancel`, `--drop accepted` or `--drop before-reply`, with `--bg` 20 to 600, through BolusPermission, the carb or BG entry, InitiateBolus (60 s deadline) and, for `cancel`, CancelBolus; then follows it and reads LastBolusStatus and the history. Saline only (`PUMP_SALINE_ATTESTED=1`: a saline cartridge, tubing into a container, on no one), or `--no-cartridge` for the pump's refusal (`PUMP_NO_CARTRIDGE_ATTESTED=1`, and the pump has to report an empty reservoir). At most 12 an hour; a bolus whose outcome isn't settled blocks the next until `bolus settle`. The log is `~/.tandemkit-bench/bench-boluses.json`. |
| `bolus <kind> --drop sent\|accepted\|before-reply` | The link-drop bolus: the bench ends the connection once the InitiateBolus write is out (`sent`, 250 ms later, before any reply on a slow pump), once the pump accepts it (`accepted`), or on the first packet of its reply (`before-reply`): that packet proves the pump has the request, and the bench withholds it and the rest of the reply from the link, so the link never sees the answer (the transcript still has the packets). It then reconnects and follows the bolus; a bolus above 0.05 U still pending or running is cancelled as soon as the link is back, since a Mobi has no screen to stop it on. After `sent` or `before-reply` the outcome is unknown and stays unsettled until `bolus settle`, from the pump's history. Saline only. |
| `bolus <carb\|correction\|extended> --entries after` | The BG and carb entries once InitiateBolus is answered, accepted or refused, as Tandem's Mobi app sends them (BG first, then carbs), instead of before it (the t:slim order, the default). Not after an unknown outcome: the app also sends them after a timeout, but here they would go out on a later connection. An entry refused after the bolus is reported only. |
| `bolus units --released-id` | BolusPermission, then its release, then InitiateBolus with the released id (0.05 U, in case the pump takes it). InitiateBolus goes only if the release came back as a verified status 0; otherwise the permission may still be held and nothing more is sent. |
| `bolus cancel --before-reply` | CancelBolus written the moment InitiateBolus's write is out, while InitiateBolus still waits for its reply, as Tandem's Mobi app writes its cancel at the head of its queue. A Mobi only: its link writes a cancel past a waiting request; a t:slim's doesn't, so the harness refuses. Prints when each reply came, the cancel's status, and whether the link held 3 s on, then cancels again at once if the bolus is still pending or running. |
| `bolus extended [--minutes M] [--bg MGDL] [--cancel-after S]` | A finished bolus above 0.05 U, in the form of Tandem's Mobi app's captured extended InitiateBolus (mask 12, the now part as the total, the later part as extended volume, the duration in seconds). By default 0.05 U now and 0.05 U later, 0.10 U in all, over M = 15 to 30 minutes (default 15): the durations Tandem's Mobi app offers for 0.05 U later, at least 0.1 U/h and at most 15 U/h. Every duration also stays within 2 hours, the app's limit under Control-IQ 1.0, so it is one the app offers whatever Control-IQ is set to. `--cancel-after` sends one CancelBolus S seconds after the pump accepts it. Follows CurrentBolusStatus and ExtendedBolusStatus to the end; never settled automatically (`bolus settle` once the history shows both parts ended). |
| `bolus extended --two-hours [--bg MGDL] [--cancel-after S]` | The two-hour step only: 0.05 U now and 0.2 U later over exactly 120 minutes, 0.25 U in all. 0.2 U is the smallest later part Tandem's Mobi app offers for 2 hours (a later rate of at least 0.1 U/h). `--minutes` doesn't apply; `--cancel-after` goes up to 7200 s. Otherwise as above. |
| `bolus cancel --overlap` | The same cancel, written while a CurrentBolusStatus read still waits for its reply, as Mobi writes a cancel: the bench transport holds the read's write back, the link gives up on it after 2 s, and the held write goes out just before the cancel's. `OVERLAP PASSED` when the pump answers both and the link holds. The cancel goes 2 s later than plain `bolus cancel`. |
| `bolus cancel --once-delivering` | The cancel waits until the pump reports the bolus delivering (status 1). A plain cancel lands in the ~15 s of status 2, before anything moves; this one stops a bolus part way. Up to 40 s, then it cancels anyway. |

`bolus settle [note]` marks the last unsettled bench bolus settled, after you have checked the pump.

ChangeTimeDate is outside the t:slim's allowed signed writes (a Mobi's own table has it). The bench
builds TandemKit with the `BenchWrites` trait, which adds exactly that one, and never a write that changes
delivery; an app's dependency names no trait, so its build has it only for a Mobi. The bolus masks come from
`InitiateBolusRequest.typeBitmask`, the same rule the app uses, and the units-only and carb cargoes have the
layout of pumpX2's t:slim captures.

## Running against a Mobi

The library connects to a t:slim X2 only unless its caller adds the Mobi
(`LinkConfiguration.supportedModels`); the harness adds it for itself, so the app's default is unchanged.
The model of each connection is the link's to decide, never the harness's: the advertised name (or the
model saved with the pairing file), checked against PumpVersion's model number, and a disagreement refuses
the connection. The pairing file keeps the model the link identified, so a later run checks the pump
against it. With a Mobi identified, the Mobi's link policy applies: J-PAKE pairing only (a 6-digit code),
the API window 3.8 up to below 4.0 (a Mobi outside it is refused before the link is ready), and the Mobi's
signed-write table: the eight it shares with the t:slim, its thirteen management writes (the clock, the
Dexcom G6 and G7 session, suspend and resume, the cartridge change and fills, unpairing), the settings
writes a real Mobi is on record accepting (temp rate, Control-IQ, sleep schedule, profiles, limits, quick
bolus, snooze, sounds), and the writes Tandem's Mobi app sends that no Mobi record shows (Find My Pump,
the reminders and alerts among them). Of these the harness sends only the writes behind `dismiss`,
`clearcheck`, `userinteraction`, `settime`, `permission`, `bolus`, `suspend` and `resume`.

A Mobi's link takes a signed reply whose HMAC doesn't verify, marked unverified, because nobody has
verified a Mobi's yet. The harness prints each signed reply's result beside it (`HMAC verified, stamped
pump time N` or `HMAC NOT verified`) and carries on, so a run shows which a Mobi sends. A reply that didn't
verify is never taken as the pump's word: a bench bolus refused by one isn't settled as refused, its
permission isn't released, and it stays open until the pump's status or history settles it (or
`bolus settle`). `settime` takes the clock as moved on an unverified reply only when the clock read back
says so.

The bench bolus sends its BG and carb entries before InitiateBolus, the t:slim order, unless
`--entries after` asks for Tandem's Mobi app's order, and says which on a Mobi.

`--retest` on any command forgets this pump's recorded result for each command before sending it, so
the link probes it again.

Every request goes through the link's own gates: the support matrix (kept between runs in
`~/.tandemkit-bench/support-matrix.json`, or `PUMP_SUPPORT_MATRIX`), careful probing, and the identified
model's signed-write table (plus the trait's one on a t:slim). The read commands send no signed write.

The committed `bench-coverage/` matrix holds the T-1 run on the old t:slim X2 (API 2.5, legacy pairing,
no cartridge, no CGM), which `SupportMatrix` cites as evidence, and the planner's view of the t:slim and
Mobi saline sessions still to run. The sweep runner that produced T-1 was removed with the old client;
`docs/BENCH-COVERAGE.md` records how, and how the matrix is regenerated now:

```bash
UPDATE_COVERAGE_MATRIX=1 swift test --package-path Bench --filter BenchCoverageArtifactTests
```
