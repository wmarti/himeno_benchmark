# Node: Metal Port 1

- Node id: `mp-1`
- Kind: `experiment`
- Parent: `mp`
- Family slug: `metal-port`
- Family code: `mp`
- Path: `1`
- Branch: `opt/metal-port/1`
- Worktree: `../himeno_benchmark-worktrees/mp-1`
- Status: `active`
- Focus: Correctness-first Apple GPU port of the Jacobi kernel
- Hypothesis: First correctness-first Metal implementation of the Himeno kernel

## Goal

Ship the first working Metal-backed Himeno path, then use the CPU reference to validate the GPU result on small sizes before any optimization work.

## Benchmark Plan

- Compare against parent node first.
- Use the benchmark profiles defined in [benchmark_spec.md](../benchmark_spec.md).
- Record accepted runs in `results/history.tsv`.

## Constraints

- Keep this node scoped to one hypothesis.
- Preserve correctness before claiming speedups.
- Update shared coordinator files only from the main control-plane workflow.

## Notes

- Observation 1: `make smoke-metal SIZE=XS HIMENO_TARGET_SECONDS=1` now passes with exact parity on `XS`.
- Observation 2: The current GPU path preserves correctness by seeding the output buffer from the input state on each iteration.

## Next Step

- Next action: split the Metal path into follow-on nodes for layout and tiling once the baseline GPU port is stable.
