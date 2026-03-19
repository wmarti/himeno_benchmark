# Benchmark Specification

This file defines the invariant benchmark policy for the Himeno Benchmark Lab. If this contract changes, result comparisons become unreliable.

## Upstream Reference

- Official page: <https://i.riken.jp/en/supercom/documents/himenobmt/>
- Official download page: <https://i.riken.jp/en/supercom/documents/himenobmt/download/win-mac/>
- Imported reference source: `vendor/riken/himenoBMTxpa.c`

## Core Invariants

- Compare like with like: same machine, same profile, same size, same build target.
- Preserve a clear correctness story before claiming performance wins.
- Record accepted results only after checking that they are actually representative.
- Treat the baseline CPU import as the initial reference implementation.

## Profiles

| Profile | Purpose | Size | Target seconds | Interpretation |
| --- | --- | --- | --- | --- |
| `smoke` | fast sanity checks | `XS` | `1` | not for major claims, mainly for correctness and plumbing |
| `iterate` | tight optimization loops | `XS` or `S` | `2` to `3` | direct parent-vs-child comparisons during development |
| `gate` | stronger within-family comparison | `S` | `5` | use before promoting a candidate |
| `champion` | cross-family comparison | `M` | `10` | use when selecting a family winner |

These are policy defaults. If you deviate, state the reason clearly in the accepted result note.

## Acceptance Rules

- Prefer clean worktrees for accepted results.
- Use the same benchmark profile for the parent and child when comparing them.
- Keep the note in `results/history.tsv` short and factual.
- If the run is exploratory or noisy, keep it in `results/runs/` and do not promote it to `results/history.tsv`.
- For non-CPU backends, record the primary backend metrics plus the validation and reference metrics in the same accepted-result row.

## Correctness Expectations

- The benchmark must execute to completion.
- The tooling must parse a `RESULT ...` line.
- `gosa` must be finite and not obviously divergent.
- Before performance claims for GPU work, compare output behavior against the baseline on the same size and profile.

## Reporting

- Raw local runs live in `results/runs/`.
- Accepted runs live in `results/history.tsv`.
- Accepted rows store the primary backend throughput in `mflops` and the primary backend elapsed time in `elapsed_seconds`.
- If a run also reports CPU or GPU-specific reference metrics, they should be preserved in the corresponding `cpu_*` or `gpu_*` columns.
- `results/champions.md` summarizes the best accepted result per family.
- `progress.md` summarizes the active tree and recent accepted work.
