# Source provenance and public-release status

Public-release clearance is **not established**. Packaging, player-supplied data,
Google/Discord authentication, and file fingerprints do not establish permission
to distribute this engine or operate its public multiplayer service.

## Findings from the current source

| Area | Evidence | Required review |
|---|---|---|
| Embedded executable tables | `native_command_data.odin` explicitly identifies extracted HUD records and callback addresses; `rules.odin` identifies executable tables and contains their values. | Identify source, authorship, applicable permissions and treatment of each table. Moving values into Odin does not establish independent authorship. |
| Behavior reconstructed from original functions | Numerous `native_*.odin` files and gameplay files cite original function addresses and recovered behavior. | Record who produced each implementation, what material they used, and whether implementation contains copied expression. Do not describe this as a clean-room implementation without evidence. |
| Comparison/verification code | Verification sources reference local original-game traces and replay fixtures. | Review embedded expected values and fixtures separately from the independently written comparison harness. Local analysis files remain excluded from packaging. |
| New network/account/installation code | Go service files, Odin networking/installation glue and build scripts implement new project infrastructure. | Review authorship and third-party dependencies; this inventory does not certify that any file is cleared. |
| Installed game content | Artwork, sound, scripts, strings, fonts and converted campaign media remain in the user's separate installation/cache. Selected PUD/Arena map bytes can now be transferred by the gateway; they are not just hash declarations. | Installed asset delivery remains excluded. Review the actual maps being shared separately; format validation does not establish redistribution rights. |
| Compatibility profile | `content/remastered-profile.json` contains relative paths, sizes and simulation SHA-256 fingerprints from the local installation. No file contents or purchase data. | Document the supported content revision; publisher build number has not been established. Fingerprints are not entitlement verification. |
| Server-side data | The authoritative Odin worker also reads original simulation content. | Assess the operator's use of that content and the public service separately from end-user ownership. No cloud/server-use permission has been established. |

## Reproducible inventory

Warcraft I source now resides under `games/warcraft1/`. Warcraft II Odin source
was imported into `games/warcraft2/`; its `IMPORT.json` records the source
revision and hashes of the actual imported working files. These sources retain
their recovered tables, routine references and existing review status. No
original artwork, audio, maps, generated atlases or analysis databases were
imported. The adjacent Warcraft II checkout remains intact.

Run `python maintenance/inventory_source.py` to write an ignored
`dist/source-inventory.json` with per-file hashes, line references to provenance
indicators and an explicit unreviewed status. It inventories tracked and
non-ignored pending sources. An absence of indicators is **not** evidence of
independent authorship or a legal conclusion. It does not inspect Git history,
previous releases, ignored files, or decompiler projects.

The package manifest separately records the exact distributed files and hashes.
Neither inventory is a license or legal opinion. No blanket open-source license
has been added to the project: rights to the existing material need resolution.

## Before public distribution or hosting

1. Complete a file-by-file provenance review, including recovered constants and
   any material already published in repository history.
2. Obtain advice on the intended distribution and hosting jurisdictions, and
   resolve any required Blizzard permissions for the actual implementation.
3. Review branding, dependency/license notices, content conversion and server
   data use. The current package is a development artifact.
4. If verified ownership is a requirement, establish a publisher-authorized
   entitlement mechanism. A folder picker, file hash, Google/Discord account or
   Battle.net identity alone does not prove Warcraft I ownership.

This change does not contact Blizzard, request permission, register domains,
deploy services or certify that the game is ready for a public launch.

## Packaging audit, 2026-11-05

The current `package.ps1` is still a standalone W1 development package; it does
not stage the merged Arena application or prepare W2's local runtime. The audit
also found a tracked `war1-network.exe~` backup. These are inventory/release gaps,
not files removed or release clearance established by this documentation update.
See [PROJECT_STATUS.md](PROJECT_STATUS.md) and [AUDIT.md](AUDIT.md).
