> [!CAUTION]
> TandemKit is experimental, in-development software. It is not a medical device and not FDA-cleared. It is
> for experimental and demonstration use and is not medical advice. If you build or use it, you assume all
> responsibility.

# TandemKit

A Swift implementation of the Bluetooth protocol of Tandem's insulin pumps, the t:slim X2 and the Tandem
Mobi: message framing, pairing, per-command signing and the connection itself. It is a port of
[`jwoglom/pumpx2`](https://github.com/jwoglom/pumpx2), the reverse-engineered protocol library, and the
tests check every message it builds byte for byte against pumpx2's own encoder.

TandemKit is the pump library under the [faBolus](https://github.com/faBolus-app/faBolus) app. It has no
dependency on faBolus, and any app can use it.

> [!NOTE]
> TandemKit is an independent, open-source project. It is not affiliated with Tandem Diabetes Care or
> Dexcom.

## Products

| Product | What it is |
| --- | --- |
| `TandemMessages` | Message framing, opcodes, the request and response types (status reads, the history log, bolus, settings and management writes), packetization, and `SupportMatrix`: which commands a pump answers, and which signed writes each pump model may be sent. No platform dependencies. |
| `TandemAuth` | Pairing (the legacy challenge with a 16-character code, and EC-JPAKE with a 6-digit code through vendored Mbed TLS) and per-command HMAC signing. |
| `TandemLink` | The connection as a state machine: `LinkReducer.reduce(state, input)` returns the new state and the effects to perform. It has no CoreBluetooth import, so every transition is tested on any platform. |
| `TandemBLE` | `PumpConnection`, which runs the reducer over CoreBluetooth: scan, connect, bond, discover, notify, and one request in flight at a time. |

Bench tooling is a separate package, [`Bench/`](Bench/README.md): a command-line harness for a real pump on
a bench, its session planner and a command-coverage matrix. The library never links it.

## Pump support

- **t:slim X2.** Both pairing schemes (a 16-character code on older firmware, a 6-digit EC-JPAKE code on
  newer), status and history reads, and the remote bolus writes: bolus permission and its release,
  InitiateBolus, CancelBolus, remote carb and BG entries, dismissing a notification, and UserInteraction.
- **Tandem Mobi.** EC-JPAKE pairing, the same reads and bolus writes, and the writes a Mobi needs because
  it has no screen of its own: the pump clock, the Dexcom G6 and G7 session, suspend and resume, the
  cartridge change and fills, and unpairing. It also has the writes Tandem's Mobi app sends from its
  settings screens: temp rates, Control-IQ modes and settings, sleep schedules, profiles and their
  segments, the bolus and basal limits, quick bolus, alert snooze, sounds, reminders, the low-insulin,
  Auto-Off and CGM alerts, and Find My Pump.

The link connects to a t:slim X2 only, unless the caller adds the Mobi to
`LinkConfiguration.supportedModels`. It decides the model once per connection, from the advertised name, a
stored pairing and the model number in PumpVersion, and refuses the connection if they disagree. A Mobi
outside API 3.8 up to (not including) 4.0 is refused.

Some writes on the Mobi's table have no record of a real Mobi accepting them. The doc comment on each part
of `SupportMatrix.allowedSignedWrites` says what evidence it rests on.

## Safety model

A wrong byte can misdose insulin, so the library refuses rather than guesses.

- **Byte parity.** Every outgoing message must match pumpx2's `cliparser` output byte for byte. A message
  pumpx2 can't build has a direct byte test from a capture instead.
- **A grant per call.** `PumpConnection.send(_:allowing:)` takes the highest `OperationRisk` that one call
  may carry (`.read`, `.benign`, `.settings`, `.destructive` or `.delivery`; the default is `.read`). A
  message above it is refused before a byte is built, and no grant carries over to the next call.
- **A table of signed writes per model.** A signed write outside `SupportMatrix.allowedSignedWrites` for
  the connected pump's model is refused. No other signed write is sent or probed.
- **At most once.** A signed write is sent once. If the link can't tell how it ended, the result is
  `.unknown`, and it is not retried.
- **Learning per pump.** On some firmware an unsupported command makes the pump drop the link. The link
  records what each pump answered and refused, sends a command the pump hasn't answered before only once
  the link has held, and stops sending what the pump refuses.

## Use it

TandemKit is a SwiftPM package (swift-tools-version 6.1, Swift 6 language mode) for iOS 16+, watchOS 9+
and macOS 13+. CI builds it with Xcode 26.6 and 27.2. Pin a release tag:

```swift
// Package.swift
.package(url: "https://github.com/faBolus-app/TandemKit.git", exact: "0.23.0"),
// then, per target:
.product(name: "TandemMessages", package: "TandemKit"),
.product(name: "TandemAuth", package: "TandemKit"),
.product(name: "TandemLink", package: "TandemKit"),
.product(name: "TandemBLE", package: "TandemKit"),
```

SwiftPM fetches the submodules with it. The library compiles the EC-JPAKE sources of Mbed TLS; the pumpx2
oracle is used only by the tests.

The entry point is `PumpConnection`: scan for a pump to pair with (`scanForPairing()`), keep the link up
(`connect(to:support:)`), and send requests to get typed results (`send(_:allowing:)`). For a worked
example see `Bench/Sources/TandemBenchHarness`; for a full app, faBolus's `Packages/PumpSession`. Releases
and their changes are in [CHANGELOG.md](CHANGELOG.md).

## The cliparser oracle

pumpx2 is pinned as a submodule at `vendor/pumpx2-oracle` (the commit is in [`docs/PINNED.md`](docs/PINNED.md)), and
its `cliparser` JAR is the oracle the parity tests compare against.

Build it with JDK 21, which the parity tests need too:

```sh
git submodule update --init
cd vendor/pumpx2-oracle
JAVA_HOME=$(/usr/libexec/java_home -v 21) ./gradlew :cliparser:shadowJar
# → cliparser/build/libs/cliparser.jar
```

Reference bytes for a message:

```sh
java -jar cliparser.jar encode <txId> <MessageName> '<jsonParams>'
# prints JSON with a "packets" array of hex: the bytes the Swift output is compared against
# e.g. encode 0 ApiVersionRequest '{}' → packets ["00002000005a4a"]
```

## Build and test

```sh
./scripts/check.sh      # every gate, as CI runs it
swift test              # the library's tests alone
```

The tests need the oracle JAR (above) and JDK 21; without them the oracle gate fails rather than skip
parity. `PUMPX2_ALLOW_ORACLE_SKIP=1` skips it for local Swift-only work, never in CI.
`./scripts/test.sh` runs the tests on a Mac with only the Command Line Tools.
[CONTRIBUTING.md](CONTRIBUTING.md) lists the gates.

## Repository layout

| Path | Contents |
| --- | --- |
| `Sources/` | The four library targets, and `CMbedTLSJPAKE` (the Mbed TLS EC-JPAKE sources and a small C shim). |
| `Tests/` | Oracle parity, byte tests from captures, the link's transitions and replays of real reconnect logs, and `PumpConnection` over a scripted CoreBluetooth stand-in. |
| `Bench/` | The bench package: harness, planner and coverage matrix. |
| `vendor/` | Submodules: pumpx2 (the oracle) and Mbed TLS. |
| `scripts/` | The gates (`check.sh`), formatting, the SBOM check, and helpers for porting a pumpx2 message. |
| `docs/` | The pinned upstream and hardware log (`PINNED.md`), the third-party index, the SBOM, and the runbook for adopting upstream pumpx2 changes. |

## The app built on this

[faBolus](https://github.com/faBolus-app/faBolus) is the iPhone app that uses TandemKit; its watch app is
[faBolusGarmin](https://github.com/faBolus-app/faBolusGarmin). The documentation, with a build guide that
needs no programming, is at <https://fabolus.org/>.

## Acknowledgments

TandemKit is a port of James Woglom's ([@jwoglom](https://github.com/jwoglom)) pumpx2. His
reverse-engineering is the foundation of this library. See [NOTICE.md](NOTICE.md) and
[docs/THIRD_PARTY.md](docs/THIRD_PARTY.md).

## License and trademark

MIT (see [LICENSE](LICENSE)). faBolus™ is a trademark of Zev Granowitz; see [NOTICE.md](NOTICE.md).
