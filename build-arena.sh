#!/usr/bin/env sh
set -eu
cd "$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
: "${ODIN:=odin}"
# Build on the target OS with Go, Odin, SDL3 and SDL3_ttf installed.
(cd server && go build -trimpath -o ../war1-network .)
"$ODIN" run maintenance/arena_state -- games/warcraft1 games/warcraft2
"$ODIN" build arena -out:warcraft-arena -o:none
