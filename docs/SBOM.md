# Software Bill of Materials (TandemKit)

Machine-checkable provenance for every third-party / vendored component TandemKit ships or builds
against. [`scripts/check-sbom.sh`](../scripts/check-sbom.sh) fails if a vendored submodule is missing a
row here, if a license string is outside the SPDX allowlist, or if pumpX2 or Mbed TLS isn't listed. It
warns, without failing, when a file in `Sources/` carries a provenance marker ("Ported from", "Adapted
from", and the like) that doesn't name a pumpX2 `.java` origin. CI runs it as a step of the lint job (see
`.github/workflows/ci.yml`).

Format per row: component · version/revision · SPDX license · source · how TandemKit uses it.

## First-party (this repo)

| Component | Version | License (SPDX) | Source | Usage |
|---|---|---|---|---|
| TandemKit (the Swift port) | in-repo | MIT | `Sources/` | Tandem t:slim X2 / Mobi protocol, auth (pairing + HMAC signing), and BLE transport. A hand-written Swift port of jwoglom/pumpx2 (MIT); each ported type's doc-comment cites its Java origin. pumpX2's MIT notice is in `LICENSES/pumpx2.txt`, alongside the root `LICENSE`. Tests adapted from pumpx2's (captured history-log records, the captured Mobi management writes and replies, short-scalar JPAKE) are covered the same way. |

## Test vectors

| Component | Version | License (SPDX) | Source | Usage |
|---|---|---|---|---|
| jwoglom/TandemKit test vectors | jwoglom/TandemKit @ 6046258 (© 2024 James Woglom) | MIT | `Tests/TandemMessagesTests/MobiModelTests.swift`, `Tests/TandemMessagesTests/MobiManagementWriteTests.swift` | **Tests only.** What its tests record as captured from a real Mobi, used as fixed vectors: two replies (LastBolusStatus C, PumpVersionB), an extended bolus request and the reply to its cancel. Its MIT notice is in `LICENSES/jwoglom-tandemkit.txt`. No code is copied. |

## Vendored submodules

| Component | Version | License (SPDX) | Source | Usage |
|---|---|---|---|---|
| pumpx2-oracle | jwoglom/pumpx2 (© 2022 James Woglom) | MIT | `vendor/pumpx2-oracle` | The `cliparser` byte-parity oracle. **Tests only** — built to a JAR and compared against; never linked into a shipped product. |
| Mbed TLS | Mbed-TLS/mbedtls v3.6.7 | Apache-2.0 OR GPL-2.0-or-later | `vendor/mbedtls` | EC-JPAKE (secp256r1 / SHA-256) for the modern pairing handshake. Only the EC-JPAKE C sources are compiled — symlinked into `Sources/CMbedTLSJPAKE/mbedtls_lib/` (see `scripts/link-mbedtls.sh`) under a minimal config. Consumed via `TandemAuth`; the dual license is honored as **Apache-2.0** (see `NOTICE.md`). |

## Notes on provenance

- The entire `Sources/` tree is a hand-port of **jwoglom/pumpx2** (MIT); ported types are marked
  `// … Ported from <Class>.java`. `scripts/check-sbom.sh` scans `Sources/` for such markers and
  requires the pumpX2 upstream to be listed above.
- The test fixtures `Tests/TandemLinkTests/Fixtures/p1-reconnect-loop-*.log` are first-party: scrubbed BLE
  logs of the faBolus app talking to a test pump.

## Trademarks

"faBolus" is a trademark of Zev Granowitz (code is MIT; the name is not licensed). Tandem, t:slim X2, Mobi,
and Dexcom are trademarks of their respective owners; TandemKit is independent and unaffiliated. See
[`../NOTICE.md`](../NOTICE.md) for the full attribution prose.
