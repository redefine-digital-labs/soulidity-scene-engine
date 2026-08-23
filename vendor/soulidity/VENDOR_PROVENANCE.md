# Vendored Soulidity package

This directory is an exact source snapshot imported on 2026-07-31 from the
local Soulidity workspace path `clawnews/move/soulidity`. The source package
was not tracked by that workspace's Git commit, so no Git revision is claimed.
Reproducibility comes from committing this complete package snapshot and its
lock/publication metadata in the Infinite Flow Engine repository.

This is sufficient for repository review but **not** sufficient for an immutable
production release. The release gate requires `SOURCE_REVISION` to be an exact
upstream Git commit and separately requires a fresh successful
`sui client verify-source --verify-deps` artifact that binds that commit/tree to
the target on-chain package. The current `local-snapshot-...` marker therefore
remains an intentional fail-closed release blocker.

Included:

- `Move.toml`, `Move.lock`, `Published.toml`;
- machine-readable `SOURCE_REVISION`;
- all eight files under `sources/`;
- no generated `build/` output.

Important checksums:

| File | SHA-256 |
|---|---|
| `Move.toml` | `89e5d40c2604b92ae96d15fef6def7342c07effadd7971d679723825da4f2f8d` |
| `Move.lock` | `bcdd17f6a883498f7e98577bf3295400d77b59b901e8d4487905a3d6aa034439` |
| `Published.toml` | `08ec3635ec53078e787266c0fd5fa65d3df2a9d7ad2ff7e3d8ea7d2f12c43854` |
| `sources/soul.move` | `23cb65673884d5f980b461c49c84d0649a4a5a8be179ba29f81044cbf23336fd` |

The release verifier computes a compile-tree SHA-256 over sorted relative paths
and bytes for `Move.toml`, `Move.lock`, `Published.toml`, `SOURCE_REVISION` and every
`sources/**/*.move` file, separated by NUL bytes. For this snapshot it is
`595cb6e799cb1ff7516caaccd0edaf49246c7f3550360cff1991f338e32bd939`.
This provenance prose and generated build output are excluded.

`Published.toml` identifies mainnet/testnet publications. Current UpgradeCap
ownership is separately recorded in
`release/soulidity-dependency-governance.json`; it must be re-verified for each
immutable Engine release.
