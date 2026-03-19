# Final Report

Date: 2026-03-19

## Project Objective

Port the Himeno benchmark to Apple Silicon, build a reproducible optimization tree, and use parallel worker branches to explore multiple optimization directions while preserving a clean benchmark ledger.

## Recommendation

This is a reasonable stopping point for the exploratory phase.

The project already achieved its core goals:

- a working Apple GPU port
- a reproducible experiment tree and benchmark history
- parallel branch-based optimization workflow
- a large measured improvement on the Metal path

If work continues, it should be for one of these narrower goals:

- run stronger `gate` and `champion` profile measurements on the final champions
- validate the top Metal results on larger sizes such as `S` and `M`
- clean up and simplify the winning Metal code for maintainability
- productize the tooling or publish the results

For pure optimization exploration, the project has already delivered the important result.

## Success Metrics

The benchmark policy came from [benchmark_spec.md](./benchmark_spec.md).

Global success criteria:

- compare parent and child on the same machine, profile, size, and build target
- preserve correctness before claiming speedups
- only promote accepted runs into `results/history.tsv`
- keep the baseline CPU import as the reference

Profile meanings:

| Profile | Purpose | Default size | Default target seconds |
| --- | --- | --- | --- |
| `smoke` | correctness and plumbing checks | `XS` | `1` |
| `iterate` | tight optimization loops and parent-vs-child comparisons | `XS` or `S` | `2` to `3` |
| `gate` | stronger within-family comparison | `S` | `5` |
| `champion` | cross-family comparison | `M` | `10` |

Correctness expectations:

- benchmark completes successfully
- tooling parses a `RESULT ...` line
- `gosa` is finite and not obviously divergent
- GPU work validates against the reference behavior on the same size and profile

Practical branch success metric by family:

- `cpu-neon`: improve accepted CPU `iterate` MFLOPS over the parent while preserving the expected convergence signal
- `metal-layout`: improve accepted Metal `iterate` MFLOPS over the parent while keeping `Validation : PASS` and `max_abs_diff = 0`
- `metal-port`: improve accepted Metal `iterate` MFLOPS over the parent while keeping `Validation : PASS` and `max_abs_diff = 0`

## Final Accepted Champions

Accepted champions are summarized in [results/champions.md](./results/champions.md).

`main` is the control-plane branch for this repository. The working implementation snapshots for the champion nodes live on their experiment branches:

- `opt/cpu-neon/node/1-2-4-6`
- `opt/metal-layout/node/1-1-2-1-4-1`
- `opt/metal-port/node/1-1-1-2-2-1-1`

| Family | Champion node | MFLOPS | Backend | Profile |
| --- | --- | ---: | --- | --- |
| `cpu-neon` | `cn-1-2-4-6` | `10700.079598` | `cpu` | `iterate` |
| `metal-layout` | `ml-1-1-2-1-4-1` | `14440.841797` | `metal` | `iterate` |
| `metal-port` | `mp-1-1-1-2-2-1-1` | `100774.390625` | `metal` | `iterate` |

Reference baseline:

| Node | MFLOPS | Backend | Profile |
| --- | ---: | --- | --- |
| `baseline` | `8382.948111` | `cpu` | `smoke` |

## Improvement Summary

The benchmark policy in [benchmark_spec.md](./benchmark_spec.md) treats same-profile parent-vs-child comparisons as the authoritative performance claims.

The summary tables in this section are narrative views, not policy-grade comparisons, whenever they cross profiles or backends. In particular, the root-baseline table compares the accepted `baseline` `smoke` row against `iterate` champions, and the `metal-layout` lineage table starts from `ml-1`, a CPU `smoke` milestone rather than the first accepted Metal `iterate` node.

The policy-grade performance claims in this repository remain the accepted same-profile parent-vs-child records in [results/history.tsv](./results/history.tsv).

Compared to the root baseline:

| Family | Champion | MFLOPS | Delta vs root baseline |
| --- | --- | ---: | ---: |
| `cpu-neon` | `cn-1-2-4-6` | `10700.079598` | `+27.64%` |
| `metal-layout` | `ml-1-1-2-1-4-1` | `14440.841797` | `+72.26%` |
| `metal-port` | `mp-1-1-1-2-2-1-1` | `100774.390625` | `+1102.14%` |

Compared to the first accepted node in each family line:

| Family | First accepted node | First MFLOPS | Final champion | Final MFLOPS | Speedup |
| --- | --- | ---: | --- | ---: | ---: |
| `cpu-neon` | `cn-1` | `9433.973443` | `cn-1-2-4-6` | `10700.079598` | `1.13x` |
| `metal-layout` | `ml-1` | `9634.255190` | `ml-1-1-2-1-4-1` | `14440.841797` | `1.50x` |
| `metal-port` | `mp-1` | `11748.138672` | `mp-1-1-1-2-2-1-1` | `100774.390625` | `8.58x` |

For the layout family, the first accepted Metal-only layout node was `ml-1-1` at `11701.717773 MFLOPS`, so the Metal-only lineage improvement was `1.23x`.

## Tree Visualization

Condensed final tree with labeled statuses and notable outcomes.

Plain-text form is used here because it renders reliably in all Markdown viewers:

```text
baseline [reference, 8382.95 MFLOPS]
├── cpu-neon
│   └── cn-1 [candidate, 9433.97]
│       └── cn-1-2 [candidate, 9548.70]
│           └── cn-1-2-4 [candidate, 10516.89]
│               ├── cn-1-2-4-3 [dead-end, correctness-suspect]
│               ├── cn-1-2-4-4 [dead-end, 9142.89]
│               ├── cn-1-2-4-5 [dead-end, 9861.27]
│               └── cn-1-2-4-6 [champion, 10700.08]
├── metal-layout
│   └── ml-1 [candidate, 9634.26, CPU prep]
│       └── ml-1-1 [candidate, 11701.72]
│           └── ml-1-1-2 [candidate, 12742.50]
│               ├── ml-1-1-2-2 [dead-end]
│               └── ml-1-1-2-1 [candidate, 13336.26]
│                   ├── ml-1-1-2-1-3 [candidate, 13737.09]
│                   └── ml-1-1-2-1-4 [candidate, 14190.98]
│                       └── ml-1-1-2-1-4-1 [champion, 14440.84]
└── metal-port
    └── mp-1 [candidate, 11748.14]
        └── mp-1-1 [candidate, 12143.01]
            ├── mp-1-1-2 [dead-end]
            └── mp-1-1-1 [candidate, 13167.01]
                ├── mp-1-1-1-1 [dead-end]
                └── mp-1-1-1-2 [candidate, 17059.89]
                    ├── mp-1-1-1-2-1 [candidate, 30252.91]
                    └── mp-1-1-1-2-2 [candidate, 32827.57]
                        ├── mp-1-1-1-2-2-2 [candidate, 54367.63]
                        ├── mp-1-1-1-2-2-3 [candidate, 49249.71]
                        └── mp-1-1-1-2-2-1 [candidate, 71168.05]
                            ├── mp-1-1-1-2-2-1-2 [dead-end, 62165.62]
                            ├── mp-1-1-1-2-2-1-3 [candidate, 84160.22]
                            └── mp-1-1-1-2-2-1-1 [champion, 100774.39]
```

## Winning Lineages

CPU winning lineage:

`cn-1` -> `cn-1-2` -> `cn-1-2-4` -> `cn-1-2-4-6`

Layout winning lineage:

`ml-1` -> `ml-1-1` -> `ml-1-1-2` -> `ml-1-1-2-1` -> `ml-1-1-2-1-4` -> `ml-1-1-2-1-4-1`

Metal winning lineage:

`mp-1` -> `mp-1-1` -> `mp-1-1-1` -> `mp-1-1-1-2` -> `mp-1-1-1-2-2` -> `mp-1-1-1-2-2-1` -> `mp-1-1-1-2-2-1-1`

## What Happened

### Setup Phase

- Imported the RIKEN Himeno reference into a new benchmark lab repo.
- Added a CPU baseline harness with a machine-parseable `RESULT` line.
- Built a tree-based experiment control plane with node metadata, worktrees, accepted history, and progress summaries.
- Added `AGENTS.md`, `program.md`, `benchmark_spec.md`, family docs, and node docs so fresh sessions and worker agents could operate consistently.

### Optimization Phase

The project then ran seven waves of branch-based exploration.

Wave 1:

- opened `mp-1`, `cn-1`, and `ml-1`
- established the first working Metal path
- established the first CPU and layout candidate branches

Wave 2:

- expanded the tree under CPU and Metal
- validated that deeper command-buffer batching on Metal was promising
- identified several CPU ideas that did not pay off

Wave 3:

- improved the packed-layout path
- improved the Metal path again through boundary-sync removal and batching
- established that not all superficially promising CPU branches survive coordinator reruns

Wave 4:

- moved tiling under the Metal-port subtree rather than keeping it as a separate top-level family
- produced the first large tiling win on top of the batched Metal path

Wave 5:

- explored additional CPU, layout, and Metal children under the fourth-wave champions
- confirmed that the strongest upside remained in the Metal subtree

Wave 6:

- fixed `bench-run` so Metal families default to the Metal binary automatically
- found that deep command-buffer batching on the tiled kernel was a major Metal win
- found that moving all read-only layout inputs into private GPU storage improved the layout family further
- found that CPU alignment retries could either regress or damage the convergence story

Wave 7:

- found a small but real CPU winner via compiler vectorization and interleave hints
- found a small but real layout winner by moving mutable ping-pong state into private GPU storage
- found the best overall Metal result by combining the deep-batch champion with the asymmetric tile shape

## Accepted Result Counts

Accepted results in [results/history.tsv](./results/history.tsv):

- total accepted rows: `26`
- `baseline`: `1`
- `cpu-neon`: `6`
- `metal-layout`: `7`
- `metal-port`: `12`

## Major Positive Findings

### CPU

- Carry-forward reuse in the inner `k` loop was a solid CPU improvement.
- Conservative compiler guidance on top of the accepted scalar structure produced a further small win.
- The CPU line improved, but the gains were modest.

### Layout

- Packing coefficients into a GPU-oriented view helped.
- Splitting immutable/read-only inputs into private GPU storage helped incrementally.
- Moving even the mutable ping-pong state into private GPU storage produced another small win.
- The layout family improved steadily, but each step was relatively incremental.

### Metal Port

- Persistent buffers and removal of repeated CPU-side boundary work helped early.
- Batching multiple iterations per command buffer was a large win.
- Tiling on top of the batched path was much stronger than tiling on the earlier unbatched path.
- Retuning the tiled path to use much deeper batching was another major win.
- Combining the deep-batch path with the asymmetric tile shape produced the best result in the project.

## Important Dead Ends And Lessons

### CPU

- `cn-1-2-4-3` looked fast on raw MFLOPS, but its `gosa` changed sharply on the coordinator rerun, so it was rejected as correctness-suspect.
- `cn-1-2-4-4` and `cn-1-2-4-5` preserved correctness but were slower than the parent.
- Lesson: on the CPU line, apparently simple memory-alignment changes can alter the behavior story enough that coordinator verification is mandatory.

### Layout

- Several earlier storage-layout ideas improved structure but not performance.
- Later layout wins were real, but they were smaller and steadier than the Metal-port wins.
- Lesson: data movement and storage mode matter, but they do not dominate as much as dispatch and kernel geometry on this workload.

### Metal

- Early tiling attempts on the wrong parent did not help.
- The dual-k-per-thread kernel was promising on one branch but regressed once moved onto the deep-batch champion.
- Runtime batch-depth autotuning was beneficial, but still slower than the fixed asymmetric-tile champion because the extra rehearsal work cost more than it saved at `XS/iterate`.
- Lesson: compounding the right wins in the right order mattered more than any single optimization in isolation.

## Tooling And Process Outcomes

What worked:

- worktree-per-node branching
- coordinator-owned ledger and dashboards
- one-hypothesis-per-node discipline
- worker parallelism with coordinator reruns

What needed correction:

- worker-local benchmark claims were sometimes misleading until rerun from the coordinator side
- `bench-run` originally defaulted Metal layout nodes to the CPU binary, which was fixed in `175ff13`

## Key Milestone Commits

| Commit | Meaning |
| --- | --- |
| `ecff579` | initial scaffold |
| `a2a386e` | experiment control plane and tree docs |
| `6193d39` | `AGENTS.md` entrypoint |
| `83bce27` | first-wave candidate results |
| `31c7ebe` | second-wave outcomes |
| `dae14bc` | third-wave outcomes |
| `4c72431` | fourth-wave outcomes |
| `28ff6eb` | fifth-wave outcomes |
| `175ff13` | sixth-wave outcomes and fixed benchmark defaults |
| `e619e88` | seventh-wave outcomes |

## Final Assessment

The project succeeded.

It produced:

- a functioning Apple Silicon GPU port of Himeno
- a disciplined experiment tree with preserved lineage
- a benchmark harness and accepted ledger
- a strong final Metal result of `100774.390625 MFLOPS`

The clearest conclusion is that the Metal-port subtree dominated the project. The CPU and layout lines both improved, but the overwhelming performance upside came from combining batching and tiling in the right order on the GPU path.

If this work remains exploratory, stop here.

If this work becomes publishable or productized, the next phase should be validation and cleanup rather than more blind optimization branching.
