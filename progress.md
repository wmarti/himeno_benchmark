# Progress Dashboard

_Generated at 2026-03-19T08:14:37.207746+00:00 by `python3 tools/himeno_lab.py refresh-progress`._

## Objective

Port and optimize the Himeno benchmark on Apple Silicon while preserving a reproducible experiment tree and benchmark ledger.

## Core References

- `program.md`
- `benchmark_spec.md`
- `results/history.tsv`
- `results/champions.md`

## Family Status

- `cn` / `cpu-neon`: `active`. best accepted `cn-1-2-4` at `10516.887479` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`). Focus: SIMD-oriented CPU experiments for comparison against Metal
- `ml` / `metal-layout`: `active`. best accepted `ml-1-1-2-1-4` at `14190.979492` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`). Focus: Data-layout experiments for the Metal implementation
- `mp` / `metal-port`: `active`. best accepted `mp-1-1-1-2-2-1` at `71168.054688` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`). Focus: Correctness-first Apple GPU port of the Jacobi kernel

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
- `cn-1-2-4-5`: `active`. Parent `cn-1-2-4`. Hypothesis: Retry the alignment idea without rebasing matrix pointers: allocate all matrices on wide boundaries, keep original indexing intact, and only add safe alignment assumptions on the carry-forward row bases.. No accepted results yet.
- `cn-1-2-4-6`: `active`. Parent `cn-1-2-4`. Hypothesis: Keep the accepted scalar data flow from cn-1-2-4 but add explicit Clang vectorize and interleave hints plus safe alignment promises so the compiler can extract SIMD without changing loop semantics.. No accepted results yet.
- `ml-1-1-2-1`: `candidate`. Parent `ml-1-1-2`. Hypothesis: Keep the packed coefficient view from ml-1-1-2 but place it in a dedicated immutable storage region so the Metal path updates only mutable state buffers.. Latest accepted: `13336.255859` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1-2`: `candidate`. Parent `mp-1-1-1`. Hypothesis: Now that mp-1-1-1 no longer needs CPU boundary sync, encode multiple ping-pong iterations per command buffer to reduce driver and submission overhead.. Latest accepted: `17059.886719` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `ml-1-1-2-1-3`: `candidate`. Parent `ml-1-1-2-1`. Hypothesis: Copy the packed coefficient region into a private Metal buffer once per run so the GPU reads coefficients from a GPU-optimized storage mode instead of CPU-visible shared memory.. Latest accepted: `13737.089844` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1-2-1`: `candidate`. Parent `mp-1-1-1-2`. Hypothesis: Test larger or adaptive iterations-per-command-buffer on top of mp-1-1-1-2 to see whether Apple GPU submission overhead still dominates beyond the current batch size of eight.. Latest accepted: `30252.912109` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1-2-2`: `candidate`. Parent `mp-1-1-1-2`. Hypothesis: Combine the batched-dispatch win with a threadgroup-memory tiled kernel so the command-buffer savings and on-chip reuse can compound instead of fighting one another.. Latest accepted: `32827.566406` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `ml-1-1-2-1-4-1`: `active`. Parent `ml-1-1-2-1-4`. Hypothesis: Upload the initial p field once, keep p and wrk2 in private GPU buffers during the timed loop, and read back only the final state so the packed-layout path stops timing shared-memory state traffic.. No accepted results yet.
- `mp-1-1-1-2-2-2`: `candidate`. Parent `mp-1-1-1-2-2`. Hypothesis: Replace the symmetric 4x4x4 tile with an asymmetric shape that gives more lanes to the contiguous k axis, improving threadgroup reuse and global load coalescing on Apple GPUs.. Latest accepted: `54367.625` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1-2-2-3`: `candidate`. Parent `mp-1-1-1-2-2`. Hypothesis: Have each thread update two interior k positions from the same loaded neighborhood so the tiled kernel amortizes threadgroup loads over more stencil work.. Latest accepted: `49249.714844` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `mp-1-1-1-2-2-1-1`: `active`. Parent `mp-1-1-1-2-2-1`. Hypothesis: Port the asymmetric tile-shape win from mp-1-1-1-2-2-2 onto the deeper-batch champion to see whether the two improvements compound.. No accepted results yet.
- `mp-1-1-1-2-2-1-2`: `active`. Parent `mp-1-1-1-2-2-1`. Hypothesis: Retry the two-k-per-thread kernel from mp-1-1-1-2-2-3 on top of the deeper-batch champion to see whether the heavier kernel pays off once submission overhead is reduced.. No accepted results yet.
- `mp-1-1-1-2-2-1-3`: `active`. Parent `mp-1-1-1-2-2-1`. Hypothesis: Measure a small set of tiled batch depths during rehearsal and choose the best depth per run instead of baking in 128, so the champion path can adapt to size and future kernel changes.. No accepted results yet.

## Recent Accepted Results

- `2026-03-19T08:11:24.239550+00:00` `mp-1-1-1-2-2-3` `49249.714844` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T08:11:21.330231+00:00` `mp-1-1-1-2-2-2` `54367.625` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T08:11:18.539590+00:00` `mp-1-1-1-2-2-1` `71168.054688` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T08:11:15.403930+00:00` `ml-1-1-2-1-4` `14190.979492` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T08:11:08.421209+00:00` `ml-1-1-2-1-3` `13737.089844` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:55:11.353683+00:00` `mp-1-1-1-2-2` `32827.566406` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:53:27.233207+00:00` `mp-1-1-1-2-1` `30252.912109` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:28.593058+00:00` `cn-1-2-3` `10397.534096` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:28.014148+00:00` `cn-1-2-4` `10516.887479` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`, `dirty=False`)
- `2026-03-19T07:48:27.261161+00:00` `ml-1-1-2-1` `13336.255859` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`, `dirty=False`)

## Next Recommended Actions

- Keep `main` as the control-plane worktree and keep it clean.
- Create or refine one concrete hypothesis per node.
- Record only accepted runs in `results/history.tsv` and refresh this dashboard afterward.
