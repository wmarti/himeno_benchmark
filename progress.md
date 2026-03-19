# Progress Dashboard

_Generated at 2026-03-19T08:04:25.649411+00:00 by `python3 tools/himeno_lab.py refresh-progress`._

## Objective

Port and optimize the Himeno benchmark on Apple Silicon while preserving a reproducible experiment tree and benchmark ledger.

## Core References

- `program.md`
- `benchmark_spec.md`
- `results/history.tsv`
- `results/champions.md`

## Family Status

- `cn` / `cpu-neon`: `active`. best accepted `cn-1-2-4` at `10516.887479` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`). Focus: SIMD-oriented CPU experiments for comparison against Metal
- `ml` / `metal-layout`: `active`. best accepted `ml-1-1-2-1` at `13336.255859` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`). Focus: Data-layout experiments for the Metal implementation
- `mp` / `metal-port`: `active`. best accepted `mp-1-1-1-2-2` at `32827.566406` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`). Focus: Correctness-first Apple GPU port of the Jacobi kernel

## Active Nodes

- `cn`: `active`. Parent `baseline`. Hypothesis: Explore the cpu-neon strategy family.. No accepted results yet.
- `ml`: `active`. Parent `baseline`. Hypothesis: Explore the metal-layout strategy family.. No accepted results yet.
- `mp`: `active`. Parent `baseline`. Hypothesis: Explore the metal-port strategy family.. No accepted results yet.
- `cn-1`: `candidate`. Parent `cn`. Hypothesis: First CPU-side SIMD and loop-structure improvement pass while preserving the baseline interface. Latest accepted: `9433.973443` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`)
- `ml-1`: `candidate`. Parent `ml`. Hypothesis: Prepare a GPU-friendly data layout and shared problem representation without requiring a full Metal kernel yet. Latest accepted: `9634.25519` MFLOPS (`backend=cpu`, `profile=smoke`, `size=XS`)
- `mp-1`: `candidate`. Parent `mp`. Hypothesis: First correctness-first Metal implementation of the Himeno kernel. Latest accepted: `11748.138672` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `cn-1-2`: `candidate`. Parent `cn-1`. Hypothesis: Separate stencil update and copy-back structure to test cache behavior and compiler scheduling on Apple Silicon. Latest accepted: `9548.697317` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`)
- `ml-1-1`: `candidate`. Parent `ml-1`. Hypothesis: Adopt the shared problem layout inside the Metal harness so CPU and Metal consume the same contiguous host-side representation. Latest accepted: `11701.717773` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `ml-1-2`: `candidate`. Parent `ml-1`. Hypothesis: Prototype a more GPU-oriented packing strategy behind the shared layout layer while preserving the external CPU interface. No accepted results yet.
- `mp-1-1`: `candidate`. Parent `mp-1`. Hypothesis: Reuse persistent Metal buffers and reduce host-device setup overhead around the working kernel. Latest accepted: `12143.009766` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `cn-1-2-3`: `candidate`. Parent `cn-1-2`. Hypothesis: Replace compiler-guided loop reshaping with an explicit NEON implementation of the hot k-loop so the CPU path has a real SIMD trial rather than scalar scheduling tweaks.. Latest accepted: `10397.534096` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`)
- `ml-1-1-2`: `candidate`. Parent `ml-1-1`. Hypothesis: Pack the a/b/c coefficient planes into a GPU-oriented per-cell view and teach the working Metal path to consume it directly, reducing plane-stride address arithmetic in the kernel.. Latest accepted: `12742.495117` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1`: `candidate`. Parent `mp-1-1`. Hypothesis: Seed both ping-pong buffers with valid boundary cells once, keep the kernel interior-only, and eliminate the CPU-side boundary copy that mp-1-1 still performs after every dispatch.. Latest accepted: `13167.008789` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `cn-1-2-4-3`: `active`. Parent `cn-1-2-4`. Hypothesis: Allocate matrices with explicit cache-line alignment and use alignment assumptions in the carry-forward stencil path so Clang can schedule or vectorize the inner loop with fewer misaligned loads on Apple Silicon.. No accepted results yet.
- `cn-1-2-4-4`: `active`. Parent `cn-1-2-4`. Hypothesis: Process the interior in short j-strips so adjacent row windows stay hotter in L1 and L2 cache while keeping the proven carry-forward k-loop intact.. No accepted results yet.
- `mp-1-1-1-2`: `candidate`. Parent `mp-1-1-1`. Hypothesis: Now that mp-1-1-1 no longer needs CPU boundary sync, encode multiple ping-pong iterations per command buffer to reduce driver and submission overhead.. Latest accepted: `17059.886719` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `ml-1-1-2-1-3`: `active`. Parent `ml-1-1-2-1`. Hypothesis: Copy the packed coefficient region into a private Metal buffer once per run so the GPU reads coefficients from a GPU-optimized storage mode instead of CPU-visible shared memory.. No accepted results yet.
- `ml-1-1-2-1-4`: `active`. Parent `ml-1-1-2-1`. Hypothesis: Upload coeff_pack, bnd, and wrk1 into dedicated read-only private buffers so the timed loop touches only the ping-pong state buffers and avoids CPU-visible input traffic.. No accepted results yet.
- `mp-1-1-1-2-1`: `candidate`. Parent `mp-1-1-1-2`. Hypothesis: Test larger or adaptive iterations-per-command-buffer on top of mp-1-1-1-2 to see whether Apple GPU submission overhead still dominates beyond the current batch size of eight.. Latest accepted: `30252.912109` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1-2-2-1`: `active`. Parent `mp-1-1-1-2-2`. Hypothesis: Retune iterations per command buffer for the tiled kernel, because the optimal batch depth likely changed after the large kernel-level speedup.. No accepted results yet.
- `mp-1-1-1-2-2-2`: `active`. Parent `mp-1-1-1-2-2`. Hypothesis: Replace the symmetric 4x4x4 tile with an asymmetric shape that gives more lanes to the contiguous k axis, improving threadgroup reuse and global load coalescing on Apple GPUs.. No accepted results yet.
- `mp-1-1-1-2-2-3`: `active`. Parent `mp-1-1-1-2-2`. Hypothesis: Have each thread update two interior k positions from the same loaded neighborhood so the tiled kernel amortizes threadgroup loads over more stencil work.. No accepted results yet.

## Recent Accepted Results

- `2026-03-19T07:55:11.353683+00:00` `mp-1-1-1-2-2` `32827.566406` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:53:27.233207+00:00` `mp-1-1-1-2-1` `30252.912109` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:28.593058+00:00` `cn-1-2-3` `10397.534096` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:28.014148+00:00` `cn-1-2-4` `10516.887479` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:27.261161+00:00` `ml-1-1-2-1` `13336.255859` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:26.715062+00:00` `mp-1-1-1-2` `17059.886719` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:20:24.690286+00:00` `mp-1-1-1` `13167.008789` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:20:15.150963+00:00` `ml-1-1-2` `12742.495117` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:48.312978+00:00` `ml-1-1` `11701.717773` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:09:42.929003+00:00` `mp-1-1` `12143.009766` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)

## Next Recommended Actions

- Keep `main` as the control-plane worktree and keep it clean.
- Create or refine one concrete hypothesis per node.
- Record only accepted runs in `results/history.tsv` and refresh this dashboard afterward.
