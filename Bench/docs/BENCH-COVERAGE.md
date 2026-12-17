# Bench command coverage

The coverage matrix in [`../bench-coverage/`](../bench-coverage/) records, for every request type TandemKit
has, whether a bench session has exercised it on a real pump, in each hardware config. It complements the
oracle's byte-parity tests, which prove the bytes TandemKit composes match pumpX2's: coverage is about what a
real pump accepts and does. For running the bench today see [`../README.md`](../README.md).

> SAFETY: bench pumps only, never connected to a person. A cartridge on the bench is saline, attested by
> the person at the bench, and every write the harness sends checks the pump's serial first.

## What the matrix holds

It is keyed by five axes:

| axis | values |
|---|---|
| pump model | `tslim`, `mobi` |
| firmware | e.g. `API 2.5` (old t:slim X2), `API 3.4` (new t:slim X2), `API 3.8` (Mobi; the link refuses a Mobi outside 3.8 up to below 4.0) |
| cartridge | present (saline) / absent |
| CGM | present / absent |
| command | every request type under `Sources/TandemMessages/Requests` |

Each cell is in one state:

| state | meaning |
|---|---|
| `pass` | exercised on a bench and confirmed (a typed reply parsed; a delivery read back from the pump's history) |
| `fail` | exercised on a bench and the check failed |
| `gap` | no safe self-reversing way to exercise it (a destructive command, or one whose driver was never built) |
| `notApplicable` | never sent in this session: another model's command, a signed write outside the model's table, a command the link refuses for the model, or a session outside the model's API window |
| `deferred` | not coverable in this config, coverable in another (needs a cartridge, a CGM, newer firmware) |
| `untested` | coverable in this config, not run yet |

`pass` and `fail` are bench evidence. Every other state is the planner's output (`BenchCoverage.plan`), a
pure function of the command's `MessageProps`, the model's signed-write table
(`SupportMatrix.allowedSignedWrites`), the link's per-model policy (`LinkConfiguration().policy(for:)`), the
support matrix's class evidence, and the affordance catalog. When matrices merge, a real result always wins
over a placeholder (`BenchCoverageMatrix.shouldReplace`).

### Per-command metadata

`BenchCommandCatalog` derives every fact from the command's `MessageProps`, so it can't drift as messages are
added:

+ `modifiesDelivery` ← `props.modifiesInsulinDelivery`
+ `requiresCartridge` ← `modifiesDelivery`
+ `applicablePumpModels` ← `props.supportedDevices ?? [all]`
+ `minApi` ← `props.minApi`
+ `requiresCGM` ← a name-token predicate (`cgm`/`egv`/`dexcom`/`sensor`/`transmitter`/`g6`/`g7`)
+ `lane` ← AUTHORIZATION → `pairing`; `modifiesInsulinDelivery` → `delivery`; signed or CONTROL →
  `signedWrite`; else `read`

A signed write outside the session model's table is `notApplicable` ("never sent"): the link refuses it
before a byte is built. On a Mobi that table has the eight writes it shares with the t:slim, its thirteen
management writes and Find My Pump; the other delivery commands pumpX2 tags as Mobi-only (SetModes,
SetTempRate, the IDP edits, AdditionalBolus) are on no table and are never sent.

`BenchAffordanceCatalog` says how each state-changing command could be exercised and restored (deliver and
read back, a reversible pair, capture and re-apply, a benign probe), or why it can't be (`manualOnly`:
destructive or session-disrupting; `bespokePending`: no driver built). The planner reads it to tell an
exercisable signed write from a `gap`; nothing drives it automatically any more.

> ### ⚠️ BENCH-CONFIRM (dose path): InitiateBolus (opcode-158) bolus-type bitmask
>
> **CONFIRM-only — do NOT change any code now.** `InitiateBolusRequest.swift` labels the opcode-158
> request's bolus-type bits `FOOD1(1) / CORRECTION(2) / EXTENDED(4) / FOOD2(8)` (pre-#120 names). Upstream
> pumpX2 PR #120 (`c07687db`) re-labeled the bits from a 48k-record capture to
> `NOW(1) / LATER(2) / OVERRIDE(4) / CORRECTION(8) / CARB(16) / EATING_SOON(32)` — **but that came from
> opcode-280 HISTORY records, which may not share the opcode-158 REQUEST's bitmask meaning.**
>
> There is **NO demonstrated regression**: the wire bytes TandemKit emits are byte-verified against
> upstream's two real InitiateBolus captures (carb bolus → mask `1`; no-carb correction → mask `8`), and the
> byte-parity oracle is green. This is a confirmation gap, not a code gap — porting #120's labels blindly
> onto the request would be an unverified guess.
>
> **At the bench, for each dose type — {units-only, carb, correction, extended} — capture BOTH:**
>
> 1. what TandemKit SENDS (the emitted `bolusTypeBitmask`; the harness logs it in the InitiateBolus oracle), and
> 2. what the pump RECORDS in its history log (`BolusDeliveryHistoryLog` bolus-type),
>
> then confirm the emitted mask is what the pump expects for that dose type. Only after this confirmation on
> real hardware should any re-labeling of the opcode-158 bits be considered. Until then the current
> byte-locked masks stand (they match every captured vector). Tracked as faBolus `docs/UNVERIFIED-GUESSES.md` #4; it
> does not block the reversible-affordance coverage above.

## How the committed matrix is kept

The committed `COVERAGE-MATRIX.json` (the accumulator) and `COVERAGE-MATRIX.md` (its rendering) are generated;
don't edit them by hand. They hold five session configs (`BenchCoverageArtifact.sessions`): the T-1 run on P1,
and the planned saline sessions on a t:slim at API 3.4 and a Mobi at API 3.8, each with and without a CGM.
Regenerate them after anything the planner reads changes:

```bash
UPDATE_COVERAGE_MATRIX=1 swift test --package-path Bench --filter BenchCoverageArtifactTests
```

The regeneration keeps every `pass` and `fail` cell as recorded, replans every placeholder, keeps a
placeholder's date when nothing in it changed, and dates the Markdown by its newest cell. Without the
variable the same test fails while the committed files differ from what the planner says now, so the
matrix can't go stale unnoticed again.

No harness command writes coverage cells today. A run's per-command answers land in the harness's support
matrix (`~/.tandemkit-bench/support-matrix*.json`), and what a run settles goes into `SupportMatrix`'s class
evidence by a reviewed change, which the next regeneration then reflects.

## What each config's session runs

The harness's commands (see the README) cover the reads and the writes a pump's table allows. A session
covers what its config allows:

| # | config | what to run |
|---|---|---|
| T-1 | old t:slim X2 · no cartridge · no CGM | done: the 2026-08-23/24 sweep (below) |
| T-2, T-3 | old t:slim X2 · saline cartridge · with or without a CGM | `api`, `features all`, `statusreads`, `therapy`, `lastbolus`, `history`, `snapshot`, `cgm`, then the bench writes and `bolus` behind their holds |
| N-1 to N-3 | new t:slim X2 (JPAKE) · the same three | the same on API 3.4 or 4.0 firmware, with a 6-digit pairing |
| M-1 | Mobi · no cartridge · no CGM | `scan` (on the pad, then after a double-press), `api`, `features all`, `statusreads`, `therapy`, `lastbolus`, `history` |
| M-2, M-3 | Mobi · saline cartridge · with or without a CGM | M-1's reads, then `permission`, `suspend` and `resume`, `userinteraction`, `clearcheck`, `settime`, and `bolus` behind its caps; with a CGM, `snapshot` and `cgm` |

On a Mobi every read without a real Mobi's answer on record is a careful probe, and the first op-77 ends
probing for the connection: run a command again on a new connection for the reads after it. The Mobi
sessions follow the Mobi bench plan, which orders them and holds what they still can't do.

## History: how T-1 was gathered

The T-1 cells (`pass` for 47 commands) came from a `coverage` subcommand of the old harness, run on P1 on
2026-08-23/24: it paired, read the API version, planned every command for the config, sent each exercisable
one and recorded the result. That runner, with its `coverage-selftest`, `probe` and delivery modes and
their `PUMPX2_*` flags, was removed on 2026-10-31 with the old `PumpBLEClient`, when the link became a state
machine that learns what each pump supports by careful probing and refuses what a pump has rejected. The
`bolus` command in today's harness is a different, later one.

**Correction (2026-12-10):** the T-1 rows for `IDPSettingsRequest` and `IDPSegmentRequest` (op-77 and a
dropped link) are no evidence. The sweep built every read with `init()`, which gives these two no cargo,
while they take a profile ID (and a segment index) from a ProfileStatus reply. `SupportMatrix` no longer
counts them, and the catalog no longer builds them without an ID. A retest builds them from a ProfileStatus
reply in a step of its own.
