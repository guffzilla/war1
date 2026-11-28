# Custom map security

Current assessment: **2026-11-05**. See [project status](PROJECT_STATUS.md) and [audit results](AUDIT.md) for implementation status, current failures and verification limits. Dated sections below retain their original scope.

Maps shared through Arena's HTTP gateway are treated as untrusted data. Both
server and client enforce policy 1 in `server/map_audit.go` before invoking the
native game loader. A successful structural audit is not a malware-free certificate.

## Transfer policy

- Warcraft I accepts `.wcamap`; Warcraft II accepts `.wcamap` and `.pud`.
- SHA-256 identifies the exact bytes. Transfers are limited to 8 MiB; native PUD
  data is limited to 4 MiB. HTTP redirects are rejected. Remote filenames never
  become destination paths; downloads use the content hash and an allowed suffix.
- Arena JSON must follow the exact data schema. Unknown fields, duplicate keys,
  case variants, invalid UTF-8, null scalars, non-integral numbers, overflow,
  excessive nesting, and excessive arrays are rejected before native parsing.
  Fields for scripts, commands, paths, URLs or external dependencies are not supported.
  A description containing code-like text is still just text; it is never evaluated.
- Dimensions, object counts, coordinates, unit IDs, owners, resources, player
  settings, walls and native rule-record sizes are bounded. PUD sections must have
  valid lengths and unique tags. Missing mandatory native sections are rejected.
- Shared PUD sections are allowlisted: TYPE, VER, DESC, OWNR, ERA, ERAX, SIGN,
  DIM, UDTA, UGRD, ALOW, SIDE, SGLD, SLBR, SOIL, AIPL, MTXM, SQM, OILM, REGM, UNIT
  (native four-byte tags retain their trailing spaces). Unknown extension sections
  are rejected, including inside an Arena map's preserved `native_chunks`.
  Supported custom unit/research settings remain available. Offline editor
  preservation of unknown PUD sections is unchanged; those extensions cannot be
  shared through the gateway without a reviewed policy update.
- Auditing applies to uploads, gateway-served local maps, downloads from an
  untrusted server, and previously cached/local copies selected for online play.
  Content is checked before staging downloads. A separate native worker then
  validates fresh uploads/downloads against the installed game data before atomic
  promotion from `.incoming` into the map library. Host uploads are rate limited.
- The Warcraft II native loader additionally limits file size, section count and
  unit count, and validates object coordinates/types/owners before allocation.

## Operator audit

Build with `./build-servers.ps1`, then run the console service executable:

```powershell
.\dist\war1-service.exe audit-map -game warcraft2 -map 'C:\Maps\example.pud'
.\dist\war1-service.exe audit-map -game warcraft1 -map 'C:\Maps\example.wcamap'
```

Exit code 0 prints JSON with the policy number, SHA-256, byte count and structural
result. A failure prints the rejection reason and exits nonzero. This command
never launches the native parser. `native_loader_checked` is therefore false.

## Verification and limits

`go test ./...` includes malformed schema/section cases, network rejection before
worker startup, direct-file serving and old-cache bypass cases. Run the auditor
fuzzer with `go test -run '^$' -fuzz '^FuzzMapAudit$' -fuzztime=30s`.
Separate `FuzzArenaMapAudit` and `FuzzPUDMapAudit` targets now provide focused
format runs, including valid W1/W2 Arena seeds. On 2026-11-05, bounded local
smokes completed 66,364 Arena and 252,320 PUD executions without a crash.
These short runs cover the Go admission parser; they do not establish native
parser safety or replace sustained fuzzing.
Set `WCA_AUDIT_CORPUS` to a PUD collection to run `TestMapAuditLocalCorpus`;
it logs every rejection for compatibility review. This is not a signature scan.

The native worker runs as the current OS user. It provides crash separation and
a timeout, not an OS security boundary. OS sandboxing of native parsing, sustained
native-loader fuzzing, and least-privilege production service deployment remain
additional defenses. Local files opened directly in the editor do not pass
through the Go network auditor. Structural checks cannot establish the absence
of every parser or simulation bug, nor decide whether a map is fair for ranked play.
