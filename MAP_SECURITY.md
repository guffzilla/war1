# Custom map security

The client and gateway treat Warcraft I `.wcamap` files as data. They validate maps
before invoking the game loader. Transfers are limited to 8 MiB and identify exact
bytes by SHA-256. The hash determines the cached filename.

Validation checks the JSON schema, including duplicate keys, dimensions,
coordinates, terrain, objects, player settings and size limits. The schema has no
script, command or external dependency fields. Native section payloads are rejected.
The same checks apply to uploads, gateway-served files, downloads and cached maps.

Run `go test ./...` from `server/` to exercise map validation and transfer tests.
