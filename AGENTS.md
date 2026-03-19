# AGENTS

Start here in any new session, context-compacted session, or fresh clone.

## Purpose

This repository is an optimization lab for the RIKEN Himeno benchmark on Apple Silicon. Work is organized as a tree of benchmark hypotheses. Each node has:

- a parent node
- a dedicated git branch
- a dedicated git worktree
- a node brief in `nodes/`
- benchmark artifacts in `results/`

## Read Order

1. `README.md`
2. `program.md`
3. `benchmark_spec.md`
4. `progress.md`
5. the relevant `families/<slug>.md`
6. the relevant `nodes/<id>.md`

## Source Of Truth

- Machine-readable tree registry: `.himeno/nodes.json`
- Accepted benchmark ledger: `results/history.tsv`
- Current summaries: `progress.md` and `results/champions.md`
- Upstream reference source: `vendor/riken/himenoBMTxpa.c`

Do not treat ad hoc terminal output or stale Markdown notes as authoritative when these files disagree.

## Working Model

- `main` is the control-plane worktree.
- Strategy families are top-level children under `baseline`.
- Experiment nodes are descendants beneath a family.
- One node should represent one concrete hypothesis.
- Compare a node against its direct parent before making broader claims.

## Naming

- Family slug example: `metal-port`
- Family code example: `mp`
- Node id example: `mp-1-2`
- Branch example: `opt/metal-port/node/1-2`

## Agent Rules

- Keep `main` clean unless you are intentionally updating the control plane.
- Use worker worktrees for node-specific implementation work.
- Do not edit `vendor/riken/` except for provenance documentation.
- Do not change `benchmark_spec.md` casually.
- Record only accepted runs in `results/history.tsv`.
- Keep raw exploratory runs in `results/runs/`.

## Common Commands

Print the current tree:

```sh
python3 tools/himeno_lab.py tree
```

Create a family root:

```sh
python3 tools/himeno_lab.py family-create metal-port mp --title "Metal Port"
```

Create a child node:

```sh
python3 tools/himeno_lab.py node-create --parent mp --suffix 1 --hypothesis "First Metal implementation"
```

Run a benchmark:

```sh
python3 tools/himeno_lab.py bench-run --node baseline --profile smoke --size XS --target-seconds 1
```

Accept a result:

```sh
python3 tools/himeno_lab.py history-add results/runs/<result>.json --note "Why this run matters"
```

Refresh summaries:

```sh
python3 tools/himeno_lab.py refresh-progress
```

## First Place To Look

If you are about to work on a node, inspect:

- `.himeno/nodes.json`
- `nodes/<id>.md`
- the parent node brief
- `results/history.tsv`

If you are about to coordinate the overall repo, inspect:

- `progress.md`
- `results/champions.md`
- `families/*.md`
