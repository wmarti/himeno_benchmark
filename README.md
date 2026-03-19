# Himeno Benchmark Lab

This repository is set up as an optimization lab for the RIKEN Himeno benchmark, with a CPU baseline, benchmark result tracking, and a simple node graph layered on top of `git` branches and worktrees.

## Source of truth

- Official source page: <https://i.riken.jp/en/supercom/documents/himenobmt/>
- Official download page: <https://i.riken.jp/en/supercom/documents/himenobmt/download/win-mac/>
- Imported upstream source: `vendor/riken/himenoBMTxpa.c`

The upstream page states that the Himeno Benchmark is available under LGPL 2.0 or later. The imported vendor file is kept verbatim for reference.

## Repository layout

- `vendor/riken/`: upstream source and provenance notes
- `src/cpu/`: buildable baseline and future CPU variants
- `src/metal/`: future Apple GPU port
- `.himeno/nodes.json`: optimization tree metadata
- `results/runs/`: benchmark result JSON files
- `tools/himeno_lab.py`: CLI for tree management and benchmark recording

## Quick start

Build the baseline:

```sh
make baseline
```

Run a short smoke benchmark:

```sh
python3 tools/himeno_lab.py bench-run --node baseline --size XS --target-seconds 1
```

Print the optimization tree:

```sh
python3 tools/himeno_lab.py tree
```

Create a new optimization direction as a branch plus worktree:

```sh
python3 tools/himeno_lab.py node-create metal-port \
  --parent baseline \
  --title "Initial Metal port" \
  --focus "Move the Jacobi kernel to Apple GPU"
```

This creates:

- a git branch, by default `opt/<node-id>`
- a dedicated git worktree, by default `../himeno_benchmark-worktrees/<node-id>`
- a node entry in `.himeno/nodes.json`

## Workflow recommendation

Use one optimization hypothesis per node. Examples:

- `metal-port`: first correct GPU version
- `metal-tiled`: shared-memory or tile-based changes
- `metal-soa-layout`: data layout experiments
- `cpu-neon`: SIMD-oriented CPU path

For each node:

1. record the node purpose in `.himeno/nodes.json`
2. make code changes in that node's worktree
3. run `bench-run` and save result JSON
4. compare against prior results with `compare`
5. merge only measured improvements back into the parent direction

That gives you a tree of experiments instead of a single linear history, and it maps well to parallel work by multiple agents because each agent can stay inside its own worktree.

