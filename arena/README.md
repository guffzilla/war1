# Warcraft Arena launcher

The launcher opens Warcraft I and its map editor in a shared SDL window.
The same executable runs the authoritative headless worker with
`--server-worker --worker-game=warcraft1`.

From the repo root, run `.\build-arena.ps1` and launch `Warcraft Arena.exe`.
The app defaults to the executable directory as the Warcraft I runtime.
An optional `arena.json` beside the executable can override it.

```json
{
  "warcraft1": {
    "working_directory": "D:/Games/WarcraftArenaRuntime",
    "arguments": ["--data-dir", "D:/Games/Warcraft I Remastered"]
  }
}
```

See the [main README](../README.md) for installation selection and
[local server setup](../LOCAL_SERVER.md) for multiplayer testing.
