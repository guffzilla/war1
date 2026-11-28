# Warcraft I verification tooling

Run `.\maintenance\check.ps1` from the repo root for Odin package tests, Go vet
and tests, and the fixture streaming tests.

To run installed-data checks, set `WAR1ARENA_DATA` to compatible installed Warcraft
I data and use `.\maintenance\check.ps1 -Installed`. The streaming comparison
uses the local oracle fixture. Run `python maintenance/run_parity.py --help` for
fixture and output paths. To check the installed cursor set separately, run
`odin run maintenance/cursor_assets -- "<installed data directory>"`.

`arena_state` generates the module reset used by the launcher when re-entering the
game. The build scripts regenerate it automatically.
