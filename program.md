# Program

This repository is run as a tree of benchmark experiments. The goal is to port and optimize the Himeno benchmark on Apple Silicon while preserving a clear lineage of ideas and a clean benchmark history.

## Read Order For Agents

If the session started from `AGENTS.md`, continue in this order:

1. `README.md`
2. `benchmark_spec.md`
3. `progress.md`
4. the relevant `families/<slug>.md`
5. the relevant `nodes/<id>.md`

## Roles

- The `main` worktree is the control plane.
- Worker nodes live on dedicated branches and worktrees.
- The coordinator owns `.himeno/nodes.json`, `progress.md`, `results/champions.md`, and `results/history.tsv`.
- Worker agents should focus on code changes inside their assigned node branch and use the control-plane files as read-only context unless explicitly told otherwise.

## Rules

- One node equals one concrete hypothesis.
- Compare against the direct parent before making broader claims.
- Do not change `benchmark_spec.md` casually.
- Do not edit `vendor/riken/` except to update provenance.
- Record only accepted runs in `results/history.tsv`.
- Keep raw local run artifacts in `results/runs/`.
- Use `results/champions.md` and `progress.md` as summaries, not as scratchpads.

## Naming

- Family slug example: `metal-port`
- Family code example: `mp`
- Node id example: `mp-1-2`
- Branch example: `opt/metal-port/node/1-2`
- Human title example: `Metal Port 1.2`

## Status Vocabulary

- `reference`: canonical baseline
- `planned`: not started yet
- `active`: current work in progress
- `candidate`: promising and worth deeper benchmarking
- `champion`: current winner within a subtree or family
- `dead-end`: explored and not worth continuing

## Minimal Loop

1. Create or select a node.
2. Read its parent context and benchmark policy.
3. Make one scoped change.
4. Run a benchmark under a named profile.
5. Compare against the parent.
6. If the run is accepted, append it to `results/history.tsv`.
7. Refresh `progress.md` and `results/champions.md`.

## Tree Discipline

- Family roots are strategic directions.
- Experiment nodes are descendants under a family.
- Promote one champion per family before comparing families globally.
- If a node becomes a fork point, branch beneath it instead of overloading the node with multiple ideas.
