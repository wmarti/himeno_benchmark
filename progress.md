# Progress Dashboard

_Generated at 2026-03-19T07:22:47.470805+00:00 by `python3 tools/himeno_lab.py refresh-progress`._

## Objective

Port and optimize the Himeno benchmark on Apple Silicon while preserving a reproducible experiment tree and benchmark ledger.

## Core References

- `program.md`
- `benchmark_spec.md`
- `results/history.tsv`
- `results/champions.md`

## Family Status

- `cn` / `cpu-neon`: `active`. best accepted `cn-1-2` at `9548.697317` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`). Focus: SIMD-oriented CPU experiments for comparison against Metal
- `ml` / `metal-layout`: `active`. best accepted `ml-1-1-2` at `12742.495117` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`). Focus: Data-layout experiments for the Metal implementation
- `mp` / `metal-port`: `active`. best accepted `mp-1-1-1` at `13167.008789` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`). Focus: Correctness-first Apple GPU port of the Jacobi kernel
- `mt` / `metal-tiled`: `planned`. no accepted results yet. Focus: Threadgroup-memory and tiling experiments for the Metal path

## Active Nodes

- `cn`: `active`. Parent `baseline`. Hypothesis: Explore the cpu-neon strategy family.. No accepted results yet.
- `ml`: `active`. Parent `baseline`. Hypothesis: Explore the metal-layout strategy family.. No accepted results yet.
- `mp`: `active`. Parent `baseline`. Hypothesis: Explore the metal-port strategy family.. No accepted results yet.
- `mt`: `planned`. Parent `baseline`. Hypothesis: Explore the metal-tiled strategy family.. No accepted results yet.
- `cn-1`: `candidate`. Parent `cn`. Hypothesis: First CPU-side SIMD and loop-structure improvement pass while preserving the baseline interface. Latest accepted: `9433.973443` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`)
- `ml-1`: `candidate`. Parent `ml`. Hypothesis: Prepare a GPU-friendly data layout and shared problem representation without requiring a full Metal kernel yet. Latest accepted: `9634.25519` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`)
- `mp-1`: `candidate`. Parent `mp`. Hypothesis: First correctness-first Metal implementation of the Himeno kernel. Latest accepted: `11748.138672` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `ml-1-1`: `candidate`. Parent `ml-1`. Hypothesis: Adopt the shared problem layout inside the Metal harness so CPU and Metal consume the same contiguous host-side representation. Latest accepted: `11701.717773` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `ml-1-2`: `candidate`. Parent `ml-1`. Hypothesis: Prototype a more GPU-oriented packing strategy behind the shared layout layer while preserving the external CPU interface. No accepted results yet.
- `mp-1-1`: `candidate`. Parent `mp-1`. Hypothesis: Reuse persistent Metal buffers and reduce host-device setup overhead around the working kernel. Latest accepted: `12143.009766` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)

## Recent Accepted Results

- `2026-03-19T07:20:24.690286+00:00` `mp-1-1-1` `13167.008789` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:20:15.150963+00:00` `ml-1-1-2` `12742.495117` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:48.312978+00:00` `ml-1-1` `11701.717773` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:42.929003+00:00` `mp-1-1` `12143.009766` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:35.223787+00:00` `mp-1` `11748.138672` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:29.047588+00:00` `cn-1-2` `9548.697317` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:21.465340+00:00` `cn-1` `9433.973443` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T06:59:45.173730+00:00` `mp-1` `10882.632812` MFLOPS (`backend=metal`, `profile=smoke`, `size=XS`, `dirty=False`)
- `2026-03-19T06:54:58.475097+00:00` `ml-1` `9634.25519` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`, `dirty=False`)
- `2026-03-19T06:54:52.120828+00:00` `cn-1` `9315.108508` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`, `dirty=False`)

## Next Recommended Actions

- Keep `main` as the control-plane worktree and keep it clean.
- Create or refine one concrete hypothesis per node.
- Record only accepted runs in `results/history.tsv` and refresh this dashboard afterward.
