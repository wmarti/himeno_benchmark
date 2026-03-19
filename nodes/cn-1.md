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
- Focus: Flat-index and restrict-based hot-loop cleanup for Apple Silicon clang
- Hypothesis: First CPU-side SIMD and loop-structure improvement pass while preserving the baseline interface

## Goal

Reduce address-arithmetic overhead in the Jacobi kernel while preserving the benchmark interface and output.

## Benchmark Plan

- Compare against parent node first.
- Use the benchmark profiles defined in [benchmark_spec.md](../benchmark_spec.md).
- Record accepted runs in `results/history.tsv`.

## Constraints

- Keep this node scoped to one hypothesis.
- Preserve correctness before claiming speedups.
- Update shared coordinator files only from the main control-plane workflow.

## Notes

- First pass rewrote the hot Jacobi loop to use contiguous flat offsets plus `restrict`-qualified pointers.
- On the `XS` smoke benchmark, the measured throughput increased from about `8382.95` MFLOPS on the clean baseline to `9427.37` MFLOPS on this worktree.
- Observation 2:

## Next Step

- Next action: try a second pass only if a specific compiler or loop-shape improvement looks likely to beat this result.
