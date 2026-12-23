# Contributing to TandemKit

TandemKit is a reusable Swift library for the Bluetooth protocol of the Tandem t:slim X2 and Tandem Mobi;
faBolus is one user of it. Contributions are welcome by pull request into `main`.

## Branches and releases

`main` is the only long-lived branch. Work happens on a short-lived branch with a pull request into
`main`. Releases are `vX.Y.Z` tags, each with an entry in [CHANGELOG.md](CHANGELOG.md). Two other kinds of
tag are history: `v1-final` marks the library as the earlier faBolus app used it, and `archive/<branch>`
tags keep deleted side branches. faBolus's
[`BRANCHES.md`](https://github.com/faBolus-app/faBolus/blob/main/BRANCHES.md) describes how the three
faBolus repositories move together.

## The rule: byte-exact against the oracle

Every outgoing message and every parsed response must byte-match pumpx2's `cliparser` oracle. When you add
or change a message:

1. Build the oracle once with JDK 21 (README, "The cliparser oracle").
2. Add an oracle-parity test (`Tests/TandemMessagesTests/OracleParityTests.swift`), or a direct byte test
   (`ResponseDirectTests.swift`) for a message the oracle can't construct.
3. Run the gates.

## Adding a message

- Requests live in `Sources/TandemMessages/Requests/`, responses in `Sources/TandemMessages/Responses/`.
  `scripts/port_message.py` scaffolds a Swift type from a pumpx2 Java class for you to review, and
  `scripts/coverage_report.py --missing` lists the pumpx2 messages that have no Swift type yet.
- Give it correct `MessageProps`: opcode, size, characteristic, `signed`, `responseOpCode`, and
  `modifiesInsulinDelivery` for an insulin-affecting message. A signed response needs `signed: true` too.
  The risk a call must grant (`OperationRisk`) follows from these: `.delivery` for an insulin-affecting
  message, `.settings` for any other signed or control message unless it declares `risk:`, and `.read`
  for the rest.
- Register a new response in `ResponseParser`, which dispatches on characteristic and opcode (opcodes
  aren't unique across characteristics).
- A new signed write is refused by the link until it's added to `SupportMatrix.allowedSignedWrites` for a
  model, with a doc comment that says what evidence it rests on.
- Keep `TandemMessages` free of platform imports.
- If a field isn't confirmed on a pump, say so in its doc comment, and record it in faBolus's
  `docs/UNVERIFIED-GUESSES.md` if the app reads it.

## The gates

`./scripts/check.sh` runs every gate, and CI runs the same script, one gate per step, on Xcode 27.2 and
26.6:

| Gate | What fails it |
| --- | --- |
| `build` | A compiler warning (warnings are errors). |
| `test` | A failing test, oracle parity among them. CI builds the oracle JAR first; locally, the parity tests need it built (`PUMPX2_JAVA` or `JAVA_HOME` names the Java to run it). |
| `bench` | The `Bench/` package failing to build or test. |
| `release` | The release configuration (DEBUG off) failing to build, or a test outside `#if DEBUG` failing there. |
| `format` | `xcrun swift-format lint --strict`. `./scripts/format.sh` fixes it. |
| `swiftlint`, `shell`, `actions`, `markdown` | SwiftLint, ShellCheck, actionlint, markdownlint. |

CI also fails if LoopKit enters the root dependency graph, and on `scripts/check-sbom.sh`: a vendored
component without a row in [`docs/SBOM.md`](docs/SBOM.md), or a license outside its allowlist.

Tools: `brew install swiftlint shellcheck actionlint openjdk@21` and
`npm install --global markdownlint-cli2@0.24.0`.

## Public API

`TandemMessages`, `TandemAuth`, `TandemLink` and `TandemBLE` are an API other apps depend on. Prefer
additive changes; a breaking change gets a version bump and a note in the pull request. faBolus pins a
release with `exact:` in its `Packages/PumpSession` and `Packages/PhoneApp` manifests.

The library's own targets must not use `.unsafeFlags`: SwiftPM refuses them in a dependency pinned by
version. The `Bench/` package is separate and may.

## Before you open a pull request

- `./scripts/check.sh` passes.
- The products still build for iOS and watchOS, which `check.sh` doesn't cover:
  `xcodebuild -scheme TandemAuth -destination 'generic/platform=watchOS' CODE_SIGNING_ALLOWED=NO build`,
  and likewise for `TandemBLE`, `TandemLink` and `TandemMessages`, and for `generic/platform=iOS`.
- Say what was tested on a pump and what only in tests. Hardware runs go through the bench harness
  ([`Bench/README.md`](Bench/README.md)), never `swift test`.
