"""Record compatibility metadata from local content; never copy game content."""
import argparse
import hashlib
import json
import re
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--data-dir", required=True, type=Path)
parser.add_argument("--output", type=Path, default=Path("content/remastered-profile.json"))
parser.add_argument("--profile-id", default="remastered-content-v3")
args = parser.parse_args()
if not re.fullmatch(r"[a-z0-9_-]{1,96}", args.profile_id):
    parser.error("Profile IDs must contain 1-96 lowercase letters, digits, underscores or hyphens.")
root = args.data_dir.resolve(strict=True)
required = ["maps/human01.bin", "scripts/script.bin", "hd/backgrounds/FE_Background.png", "fonts/BLQ55.ttf"]
for name in required:
    if not (root / name).is_file():
        parser.error(f"Missing Remastered content: {name}")
records = []
shipped_skins = {
    "Classic_HUD_Widgets.json", "Classic_HUD_Widgets.png", "hwaroom_hd.png",
    "Maps.json", "Maps.png", "Modern_Graphics.json", "Modern_Graphics.png",
    "Modern_HUD_Widgets.json", "Modern_HUD_Widgets.png", "Modern_Widgets.json",
    "Modern_Widgets.png", "owaroom_hd.png", "skins.json",
}
for category in ("art", "maps", "scripts", "hd", "classic", "skins", "sound", "fonts", "strings"):
    for file in sorted((root / category).rglob("*")):
        if not file.is_file():
            continue
        path = file.relative_to(root).as_posix()
        # Never turn local conversions/debug output into installation requirements.
        if category == "skins" and (file.parent != root / "skins" or file.name not in shipped_skins):
            continue
        if category == "fonts" and path != "fonts/BLQ55.ttf":
            continue
        if category == "strings" and path != "strings/enUS.json":
            continue
        simulation = category in ("art", "maps", "scripts")
        record = {"path": path, "bytes": file.stat().st_size, "simulation": simulation, "sha256": ""}
        if simulation:
            with file.open("rb") as stream:
                record["sha256"] = hashlib.file_digest(stream, "sha256").hexdigest()
        records.append(record)
simulation_records = sorted((f for f in records if f["simulation"]), key=lambda f: f["path"])
simulation_bytes = "".join(f"{f['path']}\0{f['bytes']}\0{f['sha256']}\n" for f in simulation_records).encode("utf-8")
profile = {"schema": 1, "id": args.profile_id, "simulation_id": hashlib.sha256(simulation_bytes).hexdigest(), "edition": "Warcraft I Remastered",
           "build": "Local content fingerprint; publisher build number not established",
           "files": records}
if args.output.exists():
    previous = json.loads(args.output.read_text(encoding="utf-8"))
    if previous.get("files") != records and previous.get("id") == args.profile_id:
        parser.error("Content changed. Review compatibility and supply a new --profile-id; do not reuse the old identifier.")
args.output.parent.mkdir(parents=True, exist_ok=True)
args.output.write_text(json.dumps(profile, indent=2) + "\n", encoding="utf-8")
print(f"Recorded {len(records)} paths and {sum(bool(f['sha256']) for f in records)} simulation hashes. No game content copied.")
