# Third-party components

TandemKit is MIT-licensed first-party software (see [`LICENSE`](../LICENSE)). This file indexes, by name,
the third-party and vendored components it builds on. The canonical sources are:

- [`LICENSE`](../LICENSE): the project's own MIT license.
- [`NOTICE.md`](../NOTICE.md): the attribution text (pumpX2, jwoglom/TandemKit, Mbed TLS, trademarks).
- [`SBOM.md`](SBOM.md): the Software Bill of Materials, checked in CI by
  [`scripts/check-sbom.sh`](../scripts/check-sbom.sh).
- [`LICENSES/`](../LICENSES/): the upstream copyright and license notices that go with the port and the test
  vectors.

## Component summary

| Component | Upstream | License (SPDX) | Vendored at | Usage |
|---|---|---|---|---|
| pumpX2 protocol port | jwoglom/pumpx2 (© 2022 James Woglom) | MIT | hand-ported into `Sources/` | The Tandem message framing, opcodes, pairing (JPAKE + legacy V1), and HMAC signing are a Swift port of pumpX2. pumpX2's MIT notice is in `LICENSES/pumpx2.txt`; each ported type cites its Java origin. The connection lifecycle in `TandemLink` (service setup that skips characteristics a pump lacks, then only ApiVersion, PumpVersion and TimeSinceReset after authenticating) follows pumpx2's `TandemBluetoothHandler` and `TandemPump`. Some tests adapt pumpx2's own: the captured history-log records (`HistoryLogCapturedRecordTests`), the captured Mobi management writes and their replies (`MobiManagementWriteTests`), and the seeded short-scalar JPAKE tests (`JpakeShortScalarTests`, after `JpakeShortScalarTest`). |
| jwoglom/TandemKit test vectors | jwoglom/TandemKit (© 2024 James Woglom) | MIT | copied into `Tests/` | Tests only. What its tests record as captured from a real Mobi is used as fixed vectors: two replies (LastBolusStatus C, PumpVersionB) in `MobiModelTests`, and an extended bolus and the reply to its cancel in `MobiManagementWriteTests`. Its MIT notice is in `LICENSES/jwoglom-tandemkit.txt`. No code is copied from it. |
| pumpx2-oracle | jwoglom/pumpx2 (© 2022 James Woglom) | MIT | `vendor/pumpx2-oracle` (submodule) | The `cliparser` byte-parity oracle. Tests only, never shipped. |
| Mbed TLS | Mbed-TLS/mbedtls (v3.6.7) | Apache-2.0 OR GPL-2.0-or-later | `vendor/mbedtls` (submodule) | EC-JPAKE (secp256r1 / SHA-256) for the modern pairing handshake, compiled into `CMbedTLSJPAKE`. Used as Apache-2.0 (see `NOTICE.md`). |

See [`SBOM.md`](SBOM.md) for the authoritative table and [`NOTICE.md`](../NOTICE.md) for the
full prose.

## Trademarks

Not affiliated with, endorsed by, or a product of **Tandem Diabetes Care** or **Dexcom**. Tandem,
t:slim X2, Mobi, and Dexcom are trademarks of their respective owners. See [`NOTICE.md`](../NOTICE.md).
