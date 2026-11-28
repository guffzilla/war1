# Supported Warcraft I local content

Current assessment: **2026-11-05**. See [project status](../PROJECT_STATUS.md) and [audit results](../AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

The Warcraft I client supports one fingerprint profile: `remastered-content-v3`.
It was recorded from the local Remastered installation, not from a publisher
version API. Its exact Blizzard build number has **not** been established.
Do not advertise support for every Remastered revision or for Classic-only data.

`remastered-profile.json` records only relative paths, byte lengths, a simulation
flag and SHA-256 fingerprints for simulation content. The engine embeds it at
compile time, so no external profile can silently weaken runtime validation.
The external copy in a deployment is informational.

The profile also contains `simulation_id`: SHA-256 of the simulation records
sorted by relative path, each encoded as UTF-8
`path + NUL + decimal byte length + NUL + lowercase file SHA-256 + LF`.
Startup recomputes that digest from the embedded records and rejects an
inconsistent manifest, duplicate/unsafe paths, or invalid simulation hashes.

Authoritative protocol 2 advertises this fingerprint and profile ID in `/health`
and lobby state. The helper compares them before obtaining a join ticket; the
gateway independently requires matching declarations in `/v1/join` before
redeeming a ticket or assigning a slot. Standalone servers and LAN hosts probe
their own validated worker before advertising/accepting players, and match
startup rechecks the worker identity. Update the client, helper, gateway and
worker together; protocol 1 builds are incompatible.

These declarations help prevent accidental version mismatches. A modified
client can claim a fingerprint without possessing the files. This is not
remote attestation, an ownership check, or a replacement for server authority.

Current checks cover:

- 423 simulation files in `art`, `maps`, and `scripts`, with exact size and SHA-256.
- 276 presentation files in `hd`, `classic`, `skins`, `sound`, the required font and English
  strings, with presence/readability checks. Their recorded lengths are
  informational; presentation files do not have to match the development
  installation's byte lengths. This is not full integrity
  verification of those large files; SDL decodes them when used.
- A headless worker checks the simulation subset. It does not need frontend
  graphics or prompt a server operator with a folder picker.

Campaign video sidecars are generated automatically in a per-user cache from
the selected installation's movies and are excluded from this profile. Extra localization, manuals, executables, launcher account data
and unrelated files are not inspected or required. Extra files in the selected
installation are ignored; game files are not uploaded or copied by setup.

Profile revision 2 removes four accidentally required local conversions in
`skins/rebuild_campaign`. The renderer uses the shipped `skins/Maps` atlas and
does not need those generated files. The profile generator now only includes
known shipped, top-level skin files. Simulation files/fingerprint are unchanged;
the profile ID changed, so update clients and servers together.

On Windows, graphical startup automatically looks for a compatible installation
when there is no usable saved selection. The setup dialog also provides **Scan**,
**Browse**, and **Exit**. Scanning reads Warcraft I Remastered's uninstall
registration and checks common game folders on local fixed drives, plus the
selected/saved folder, the executable's nearby installation, and common user
game folders. It validates each detected candidate before saving/using one.
It does not recursively search entire disks, inspect Battle.net account stores,
or access network services. Custom locations remain available through Browse.
Explicit command-line/environment paths and headless workers do not auto-scan.

The path can be the installation root, `x86`, or `x86/data`. A folder that lacks
the supported Remastered content cannot be made compatible by claiming Classic
ownership. Supporting Classic requires a separate loader and rendering/content
path; this change does not implement one.

## Updating support

From the repository root:

```powershell
python maintenance/generate_content_profile.py --data-dir 'D:\Games\Warcraft I Remastered\x86\data'
```

The generator reads the local installation and writes metadata only. It does not
test gameplay or establish that a new data revision is compatible with the
existing decoders/simulation. Review differences and implementation requirements
before approving a new profile, assign a distinct profile ID for changed data,
and rebuild. Do not regenerate the profile automatically on a player's computer
or treat a generated profile as proof of purchase.

For changed content, supply `--profile-id remastered-content-v4` (or the next
reviewed identifier). The generator refuses changed metadata under the existing
ID. That protection is bookkeeping, not a compatibility test or approval.

No publisher entitlement verification or rights clearance is implemented here.
See [SOURCE-PROVENANCE.md](../SOURCE-PROVENANCE.md) for the release review.

## Warcraft II distinction

This profile and the W1 first-run scanner do not certify W2 content. W2 currently
uses its own installed rule files plus generated local terrain/unit metadata,
with a separate worker simulation fingerprint. Its automatic installation/runtime
preparation is unfinished; see [arena/README.md](../arena/README.md). Neither game
implements publisher entitlement verification or Classic-only data support here.
