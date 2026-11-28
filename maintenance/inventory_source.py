"""Inventory source provenance indicators; this cannot establish legal clearance."""
import argparse
import hashlib
import json
import re
import subprocess
from pathlib import Path

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--output", type=Path, default=Path("dist/source-inventory.json"))
args = parser.parse_args()
root = Path(__file__).resolve().parent.parent
files = subprocess.check_output(["git", "ls-files", "--cached", "--others", "--exclude-standard", "-z"], cwd=root).decode().split("\0")
pattern = re.compile(r"extracted|FUN_[0-9a-fA-F]{6,}|DAT_[0-9a-fA-F]{6,}|\bVA\s+0x|original.*table", re.I)
records = []
for name in sorted(set(files)):
    path = root / name
    if not path.is_file() or path.suffix not in {".odin", ".go", ".py", ".ps1", ".json", ".mod"}:
        continue
    data = path.read_bytes()
    lines = data.decode("utf-8", errors="replace").splitlines()
    indicators = [{"line": i, "text": line.strip()[:240]} for i, line in enumerate(lines, 1) if pattern.search(line)]
    records.append({"path": name, "sha256": hashlib.sha256(data).hexdigest(),
                    "review_status": "unreviewed", "indicators": indicators})
output = args.output if args.output.is_absolute() else root / args.output
output.parent.mkdir(parents=True, exist_ok=True)
output.write_text(json.dumps({"schema": 1, "clearance": "not established", "files": records}, indent=2) + "\n", encoding="utf-8")
print(f"Inventoried {len(records)} files; {sum(bool(f['indicators']) for f in records)} contain provenance indicators. All remain unreviewed.")
