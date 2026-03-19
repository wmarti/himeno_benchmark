# Progress Dashboard

_Generated at 2026-03-19T07:00:02.851938+00:00 by `python3 tools/himeno_lab.py refresh-progress`._

## Objective

Port and optimize the Himeno benchmark on Apple Silicon while preserving a reproducible experiment tree and benchmark ledger.

## Core References

- `program.md`
- `benchmark_spec.md`
- `results/history.tsv`
- `results/champions.md`

## Family Status

- `cn` / `cpu-neon`: `active`. best accepted `cn-1` at `9315.108508` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`). Focus: SIMD-oriented CPU experiments for comparison against Metal
- `ml` / `metal-layout`: `active`. best accepted `ml-1` at `9634.25519` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`). Focus: Data-layout experiments for the Metal implementation
- `mp` / `metal-port`: `active`. best accepted `mp-1` at `10882.632812` MFLOPS (`backend=metal`, `profile=smoke`, `size=XS`). Focus: Correctness-first Apple GPU port of the Jacobi kernel
- `mt` / `metal-tiled`: `planned`. no accepted results yet. Focus: Threadgroup-memory and tiling experiments for the Metal path

## Active Nodes

- `cn`: `active`. Parent `baseline`. Hypothesis: Explore the cpu-neon strategy family.. No accepted results yet.
- `ml`: `active`. Parent `baseline`. Hypothesis: Explore the metal-layout strategy family.. No accepted results yet.
- `mp`: `active`. Parent `baseline`. Hypothesis: Explore the metal-port strategy family.. No accepted results yet.
- `mt`: `planned`. Parent `baseline`. Hypothesis: Explore the metal-tiled strategy family.. No accepted results yet.
- `cn-1`: `candidate`. Parent `cn`. Hypothesis: First CPU-side SIMD and loop-structure improvement pass while preserving the baseline interface. Latest accepted: `9315.108508` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`)
- `ml-1`: `candidate`. Parent `ml`. Hypothesis: Prepare a GPU-friendly data layout and shared problem representation without requiring a full Metal kernel yet. Latest accepted: `9634.25519` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`)
- `mp-1`: `candidate`. Parent `mp`. Hypothesis: First correctness-first Metal implementation of the Himeno kernel. Latest accepted: `10882.632812` MFLOPS (`backend=metal`, `profile=smoke`, `size=XS`)

## Recent Accepted Results

- `2026-03-19T06:59:45.173730+00:00` `mp-1` `10882.632812` MFLOPS (`backend=metal`, `profile=smoke`, `size=XS`, `dirty=False`)
- `2026-03-19T06:54:58.475097+00:00` `ml-1` `9634.25519` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`, `dirty=False`)
- `2026-03-19T06:54:52.120828+00:00` `cn-1` `9315.108508` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`, `dirty=False`)
- `2026-03-19T06:43:27.564129+00:00` `baseline` `8382.948111` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`, `dirty=False`)

## Next Recommended Actions

- Keep `main` as the control-plane worktree and keep it clean.
- Create or refine one concrete hypothesis per node.
- Record only accepted runs in `results/history.tsv` and refresh this dashboard afterward.
