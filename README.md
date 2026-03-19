# Himeno Benchmark Lab

This repository is an optimization lab for the RIKEN Himeno benchmark on Apple Silicon. It is organized around a tree of benchmark hypotheses, where each node has a parent, a dedicated git branch, a dedicated worktree, benchmark results, and a short Markdown brief for agent context.

## What was done

The project produced three benchmark families and one current champion in each:

- `cpu-neon`: `cn-1-2-4-6` at `10700.079598` MFLOPS (`backend=cpu`, `profile=iterate`, `size=XS`)
- `metal-layout`: `ml-1-1-2-1-4-1` at `14440.841797` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)
- `metal-port`: `mp-1-1-1-2-2-1-1` at `100774.390625` MFLOPS (`backend=metal`, `profile=iterate`, `size=XS`)

The strongest accepted result in the repository is the `metal-port` champion, which combines deeper command-buffer batching with an asymmetric tiled kernel.

For the full write-up, see `FINAL_REPORT.md`.

## How to browse this repo

`main` is the control-plane branch. It keeps the benchmark policy, experiment tree, accepted-result ledger, baseline CPU harness, and generated summaries.

The interesting implementation snapshots live on the experiment branches, not on `main`. In particular:

- `opt/cpu-neon/node/1-2-4-6`: current CPU-family champion
- `opt/metal-layout/node/1-1-2-1-4-1`: current Metal-layout champion
- `opt/metal-port/node/1-1-1-2-2-1-1`: current overall performance champion

If you clone the repository, use `git switch <branch>` to inspect or build one of those implementations. The `worktree` paths recorded in `.himeno/nodes.json` and `nodes/*.md` are local development metadata, not paths that need to exist for readers of a public clone.

## Source of truth

- Official source page: <https://i.riken.jp/en/supercom/documents/himenobmt/>
- Official download page: <https://i.riken.jp/en/supercom/documents/himenobmt/download/win-mac/>
- Imported upstream source: `vendor/riken/himenoBMTxpa.c`

The upstream page states that the Himeno Benchmark is available under LGPL 2.0 or later. The imported vendor file is kept verbatim for reference.

## Control plane

These files define the operating model for humans and agents:

- `AGENTS.md`: entrypoint for fresh agent sessions and new clones
- `program.md`: standing rules for how work is organized
- `benchmark_spec.md`: invariant benchmark policy
- `progress.md`: generated dashboard of current state
- `results/history.tsv`: canonical accepted-result ledger
- `results/champions.md`: generated summary of current subtree winners
- `families/*.md`: strategy-family briefs
- `nodes/*.md`: node briefs
- `.himeno/nodes.json`: machine-readable tree registry

## Repository layout

- `vendor/riken/`: upstream source and provenance notes
- `src/cpu/`: buildable baseline on `main`; CPU experiment variants on family branches
- `src/metal/`: Metal implementations on experiment branches; intentionally minimal on `main`
- `tools/himeno_lab.py`: CLI for tree management and result recording
- `results/runs/`: raw local JSON run artifacts

## Naming

Use separate names for family, path, and stable id:

- Family slug: `metal-port`
- Family code: `mp`
- Human path: `1.1.2`
- Stable node id: `mp-1-1-2`
- Branch: `opt/metal-port/node/1-1-2`

This keeps the tree readable while avoiding awkward branch names like `metal-port-v1.1.2`.
Family roots still use `opt/<family>/root`. Experiment descendants use `opt/<family>/node/<path-with-dashes>` such as `opt/metal-port/node/1-2-1`, which keeps arbitrary-depth node paths ref-safe.

## Recommended tree shape

```text
baseline
└── mp                # family root: Metal Port
    └── mp-1
        ├── mp-1-1
        │   ├── mp-1-1-1
        │   └── mp-1-1-2
        └── mp-1-2
```

Every child should represent one concrete change from its parent.

## Quick start

On `main`, the quick start builds and runs the reference CPU harness.

If you want a champion implementation from a public clone, switch to that branch and build there:

```sh
git switch opt/metal-port/node/1-1-1-2-2-1-1
make metal
./build/himeno_metal XS 1
```

The `bench-run --node ...` workflow below is for the full lab setup, where the node worktrees recorded in `.himeno/nodes.json` actually exist on disk.

Build the CPU baseline:

```sh
make baseline
```

Run a short smoke benchmark:

```sh
python3 tools/himeno_lab.py bench-run --node baseline --profile smoke --size XS --target-seconds 1
```

If you are using the full multi-worktree lab layout, run a Metal node through the same recorder:

```sh
python3 tools/himeno_lab.py bench-run \
  --node mp-1 \
  --profile smoke \
  --size XS \
  --target-seconds 1 \
  --build-target metal \
  --binary build/himeno_metal
```

Record an accepted result in the canonical history and refresh dashboards:

```sh
python3 tools/himeno_lab.py history-add \
  results/runs/<result-file>.json \
  --note "Initial accepted smoke baseline"
```

Print the current tree:

```sh
python3 tools/himeno_lab.py tree
```

Create a new family root:

```sh
python3 tools/himeno_lab.py family-create metal-port mp \
  --title "Metal Port" \
  --focus "Correctness-first Apple GPU port of the Jacobi kernel"
```

Create the first experiment under that family:

```sh
python3 tools/himeno_lab.py node-create \
  --parent mp \
  --suffix 1 \
  --hypothesis "First end-to-end Metal implementation"
```

Fork from an existing experiment:

```sh
python3 tools/himeno_lab.py node-create \
  --parent mp-1 \
  --suffix 2 \
  --hypothesis "Alternative memory layout for p and wrk2"
```

Refresh generated dashboards:

```sh
python3 tools/himeno_lab.py refresh-progress
```

## Workflow recommendation

1. Create a family root for each strategy direction.
2. Create descendants only for concrete, isolated hypotheses.
3. Benchmark each node against its direct parent first.
4. Record only accepted runs in `results/history.tsv`.
5. Use `progress.md` and `results/champions.md` as summaries, not as raw logs.
6. Promote winners within each family before comparing across families.

## Current baseline

The initial CPU baseline is in `src/cpu/himeno_cpu_baseline.c`. It preserves the upstream kernel structure but adds:

- configurable target duration
- a parseable `RESULT ...` line for tooling
- safe CLI-driven automation for iterative benchmarking
