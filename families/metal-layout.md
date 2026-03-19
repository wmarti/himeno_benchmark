# Family: Metal Layout

- Family slug: `metal-layout`
- Family code: `ml`
- Root node id: `ml`
- Root branch: `opt/metal-layout/root`
- Status: `planned`
- Focus: Data-layout experiments for the Metal implementation

## Objective

Define a shared data layout and problem representation that makes later Metal compute integration straightforward, while keeping the host-side benchmark path correct and measurable.

## Success Criteria

- Produce a correct Himeno implementation for this direction.
- Beat the direct parent when compared under the same benchmark profile.
- Promote exactly one subtree champion at a time.

## Open Hypotheses

- A single aligned backing store with explicit offsets will be easier to map to Metal buffers.
- Host-side validation of the layout should catch integration errors before GPU work starts.
- Separating layout metadata from execution code will reduce friction for later kernel variants.

## Risks

- Risk 1:
- Risk 2:

## Notes For Agents

Read [program.md](../program.md) and [benchmark_spec.md](../benchmark_spec.md) before making changes.
Use the node tree and `results/history.tsv` as the authoritative record of what has been tried and accepted.
