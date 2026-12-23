# Upstream sync runbook

What to do when `.github/workflows/upstream-drift.yml` opens an issue titled "Upstream pumpx2/controlx2
drift detected". The workflow runs daily (and on `workflow_dispatch`). It compares the pinned pumpx2
submodule and the controlX2 commits recorded in [`PINNED.md`](../PINNED.md) with upstream `main` and `dev`,
and lists the open pull requests on both repositories. It only opens issues: it never opens, approves or
merges a pull request.

## Upstream `dev` is a candidate, not ground truth

`dev` is upstream's integration branch. It is an early look at what is coming, not something to adopt as
it stands. What this port trusts, in order:

1. Captures from real hardware (the bench pumps, and `PINNED.md`'s validation log).
2. The `cliparser` oracle (`vendor/pumpx2-oracle`). Byte parity is the rule every change follows.
3. Upstream `main` and the commit pinned here.

A change seen only on `dev` is raised with the maintainer before anything is adopted. A change already on
upstream `main` is more likely to be right, but it goes through the same steps below.

## Triage steps

**(a) List the gap.** `python3 scripts/coverage_report.py --missing` lists the upstream message classes
that have no Swift type yet. Compare it with the issue's list of changed files (main) and the `dev` list.

**(b) Put it in order.** Adopt in this order, and record lower-priority changes without forcing them in:

1. New or changed opcodes, and response fields.
2. Firmware compatibility checks.
3. Connection, pairing and reconnect fixes.
4. Anything on a bolus or status-read path.

Cosmetic renames, controlX2 changes that touch only its app or UI, and documentation are recorded, not
adopted.

**(c) Add or extend a test before the port merges.** An oracle-parity test
(`Tests/TandemMessagesTests/OracleParityTests.swift`) for anything the oracle can build, or a history-log
record test for a record type it can't. Message bytes never change without a matching byte-exact test,
whether the change came from upstream `main` or `dev`.

**(d) Review dose-path changes in full.** An adopted change lands on `main` by pull request, with its test
and a code review. A change that sets `modifiesInsulinDelivery: true`, or touches a bolus or status-read
path, gets a second, adversarial review. Pump behavior the change relies on that no hardware has confirmed
goes in faBolus's `docs/UNVERIFIED-GUESSES.md`.

**(e) Move the baselines only after the pull request merges.** Bump the pumpx2 submodule
(`vendor/pumpx2-oracle`) and its row in `PINNED.md`, and the controlX2 commits under "Upstream controlX2
watch", when the adoption merges and not before. The workflow measures the next run against these
baselines, so moving them early would hide anything that landed upstream in between.

## Where adoptions land

TandemKit has one branch, `main`. Every adopted change goes there by pull request after the steps above.
Urgency can move a change up the queue, never past step (d).

## Reminders

- The workflow's only write is creating an issue. A change that gives it any other write access is a
  regression.
- A pull request is merged by hand once CI is green. No automatic merge is configured, and none should be
  assumed.
- The open pull requests listed in the issue are a preview. A pull request can be abandoned, rebased or
  split before it lands, so they don't replace watching `dev`.
