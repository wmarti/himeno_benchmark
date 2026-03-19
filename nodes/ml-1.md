# Node: Metal Layout 1

- Node id: `ml-1`
- Kind: `experiment`
- Parent: `ml`
- Family slug: `metal-layout`
- Family code: `ml`
- Path: `1`
- Branch: `opt/metal-layout/1`
- Worktree: `../himeno_benchmark-worktrees/ml-1`
- Status: `active`
- Focus: TBD
- Hypothesis: Prepare a GPU-friendly data layout and shared problem representation without requiring a full Metal kernel yet

## Goal

Establish a GPU-friendly problem representation that both the current CPU path and the future Metal path can share.

## Benchmark Plan

- Compare against parent node first.
- Use the benchmark profiles defined in [benchmark_spec.md](../benchmark_spec.md).
- Record accepted runs in `results/history.tsv`.

## Constraints

- Keep this node scoped to one hypothesis.
- Preserve correctness before claiming speedups.
- Update shared coordinator files only from the main control-plane workflow.

## Notes

- The CPU baseline now uses a single aligned storage block with explicit offsets for `p`, `bnd`, `wrk1`, `wrk2`, `a`, `b`, and `c`.
- The shared helper validates offsets, alias-free spans, and storage alignment before any benchmark run starts.

## Next Step

- Add a Metal-facing consumer of the shared layout metadata, then wire a minimal compute skeleton to it.
