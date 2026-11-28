# Local content preparation

The Warcraft II generators read the user's supported Remastered installation.
They recover the same native tables and sprite/terrain atlases used by the engine
and write only to the selected runtime cache. No original content is checked in.
The supported executable SHA-256 is enforced by the helper and unit generator.

`package.ps1` stages a pinned, isolated Windows Python interpreter with Pillow
and pefile using `maintenance/stage_preparation.py`. All downloads are checked
against SHA-256 identities; the package copies only manifest-listed runtime
files, including their licenses. Users do not install Python or download packages.
Runtime dependencies originate from [Python](https://www.python.org/downloads/release/python-31410/),
[Pillow](https://pypi.org/project/Pillow/13.0.0/) and
[pefile](https://pypi.org/project/pefile/2024.8.26/).

The helper commands `locate-war2` and `prepare-war2 -data-dir PATH -runtime-dir PATH`
also support unattended operator setup. A per-runtime OS lock excludes concurrent
writers. Generation uses a temporary child directory and leaves existing saves
alone. Existing generated folders are retained as dated backups on replacement.
The manifest records generated file hashes; corrupt files trigger regeneration
when the helper is called. This is content preparation, not an ownership check.

The bundled preparation runtime currently targets Windows x64. Native Linux/macOS
packaging still needs platform-specific preparation runtimes and validation.
