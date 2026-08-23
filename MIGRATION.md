# Rename migration

On 2026-08-23, the experimental project was renamed from **Soulidity Scene Engine** to **Infinite Flow Engine**.

Update pre-release integrations as follows:

| Surface | Previous | Current |
| --- | --- | --- |
| GitHub repository | `redefine-digital-labs/soulidity-scene-engine` | `redefine-digital-labs/infinite-flow-engine` |
| Move package/address | `soulidity_scene_engine` | `infinite_flow_engine` |
| TypeScript SDK | `@soulidity/scene-engine-sdk` | `@soulidity/infinite-flow-engine` |
| Release schema namespace | `soulidity.scene-engine.*` | `soulidity.infinite-flow-engine.*` |
| Release confirmation variable | `SOULIDITY_IMMUTABLE_CONFIRM` | `INFINITE_FLOW_ENGINE_IMMUTABLE_CONFIRM` |

This is a source-breaking pre-release rename. The repository has not published an accepted immutable production package, so it intentionally provides no legacy Move-address or module aliases. Rebuild external template packages against `infinite_flow_engine`.

The renamed v1 release schemas are not compatible with evidence produced under the previous identifiers. Generate fresh evidence from the exact renamed commit; never rewrite or relabel historical evidence.

Soulidity remains the persistent identity layer, the vendored dependency name, and the npm organization scope. Scene, Run, Receipt, Outcome, and runtime API terminology is unchanged.
