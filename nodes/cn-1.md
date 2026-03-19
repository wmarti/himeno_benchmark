# Node: CPU NEON 1

- Node id: `cn-1`
- Kind: `experiment`
- Parent: `cn`
- Family slug: `cpu-neon`
- Family code: `cn`
- Path: `1`
- Branch: `opt/cpu-neon/1`
- Worktree: `../himeno_benchmark-worktrees/cn-1`
- Status: `active`
- Focus: TBD
- Hypothesis: First CPU-side SIMD and loop-structure improvement pass while preserving the baseline interface

## Goal

State the concrete objective of this node.

## Benchmark Plan

- Compare against parent node first.
- Use the benchmark profiles defined in [benchmark_spec.md](../benchmark_spec.md).
- Record accepted runs in `results/history.tsv`.

## Constraints

- Keep this node scoped to one hypothesis.
- Preserve correctness before claiming speedups.
- Update shared coordinator files only from the main control-plane workflow.

## Notes

- Observation 1:
- Observation 2:

## Next Step

- Next action:
