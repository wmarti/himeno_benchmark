# Node: Baseline CPU Import

- Node id: `baseline`
- Kind: `baseline`
- Parent: `None`
- Family slug: `baseline`
- Family code: `base`
- Path: `root`
- Branch: `main`
- Worktree: `.`
- Status: `reference`
- Focus: Official Himeno C dynamic source with an automation-friendly harness
- Hypothesis: Use this as the reference implementation for correctness and performance comparisons.

## Goal

Maintain a stable CPU reference that all future nodes can compare against.

## Benchmark Plan

- Use `smoke` for sanity checks.
- Promote accepted baseline results to `results/history.tsv`.
- Use the baseline as the parent reference for top-level strategy families.

## Constraints

- Keep the upstream source preserved in `vendor/riken/`.
- Keep the benchmark harness deterministic and machine-parseable.

## Notes

- Initial accepted smoke run should remain available as a reference point.

## Next Step

- Create top-level strategy families and begin the first correctness-first Metal port.

