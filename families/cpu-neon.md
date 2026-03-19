# Family: CPU NEON

- Family slug: `cpu-neon`
- Family code: `cn`
- Root node id: `cn`
- Root branch: `opt/cpu-neon/root`
- Status: `active`
- Focus: SIMD-oriented CPU experiments for comparison against Metal

## Objective

Describe what this strategy family is trying to achieve and why it is distinct from the other families.

## Success Criteria

- Produce a correct Himeno implementation for this direction.
- Beat the direct parent when compared under the same benchmark profile.
- Promote exactly one subtree champion at a time.

## Open Hypotheses

- Hypothesis 1: Flat-index the hot Jacobi loop to reduce repeated multidimensional address arithmetic.
- Hypothesis 2: Separate stencil update and copy-back into distinct helpers so Apple clang can schedule each phase more cleanly.
- Hypothesis 3:

## Risks

- Risk 1: A CPU-side cleanup pass may plateau quickly if the compiler already vectorizes the existing kernel well.
- Risk 2:

## Notes For Agents

Read [program.md](../program.md) and [benchmark_spec.md](../benchmark_spec.md) before making changes.
Use the node tree and `results/history.tsv` as the authoritative record of what has been tried and accepted.
