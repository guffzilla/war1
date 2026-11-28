"""Stage the offline Windows asset-preparation runtime, without installing Python.

Source packages: python.org and PyPI. Wheels are checked against PyPI SHA-256;
the embedded interpreter is pinned to the Python release's published SHA-256.
No original game content is included.
"""
import hashlib
import io
import json
from pathlib import Path
import subprocess
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
DEST = ROOT / "runtime-python"
PYTHON = "3.14.10"
PYTHON_SHA256 = "90905e64a840557d8c1bc4f5b74db3d7ee85e3ffb217611cac1c7813acea4159"
PACKAGES = [("Pillow", "13.0.0", "cp314-cp314-win_amd64.whl"),
            ("pefile", "2024.8.26", "py3-none-any.whl")]


def download(url, sha):
    with urllib.request.urlopen(url, timeout=120) as response:
        data = response.read(80 * 1024 * 1024 + 1)
    if len(data) > 80 * 1024 * 1024 or hashlib.sha256(data).hexdigest() != sha:
        raise ValueError(f"Download identity mismatch: {url}")
    return data


def extract(data, dest):
    with zipfile.ZipFile(io.BytesIO(data)) as archive:
        for entry in archive.infolist():
            target = (dest / entry.filename).resolve()
            if not target.is_relative_to(dest.resolve()) or entry.file_size > 100 * 1024 * 1024:
                raise ValueError("Unsafe runtime archive")
        archive.extractall(dest)


def main():
    DEST.mkdir(exist_ok=True)
    manifest_path = DEST / "RUNTIME-MANIFEST.json"
    versions = {name: version for name, version, _ in PACKAGES}
    if manifest_path.exists():
        manifest = json.loads(manifest_path.read_text())
        if manifest.get("python") == PYTHON and manifest.get("packages") == versions:
            if all((DEST / f["path"]).is_file() and hashlib.sha256((DEST / f["path"]).read_bytes()).hexdigest() == f["sha256"] for f in manifest["files"]):
                print("Offline preparation runtime already staged and verified.")
                return
    url = f"https://www.python.org/ftp/python/{PYTHON}/python-{PYTHON}-embed-amd64.zip"
    extract(download(url, PYTHON_SHA256), DEST)
    sources = [{"url": url, "sha256": PYTHON_SHA256}]
    site = DEST / "site-packages"
    site.mkdir(exist_ok=True)
    for name, version, suffix in PACKAGES:
        with urllib.request.urlopen(f"https://pypi.org/pypi/{name}/{version}/json", timeout=30) as response:
            metadata = json.load(response)
        wheel = next(item for item in metadata["urls"] if item["filename"].endswith(suffix) and not item.get("yanked"))
        sha = wheel["digests"]["sha256"]
        extract(download(wheel["url"], sha), site)
        sources.append({"url": wheel["url"], "sha256": sha})
    # Isolated interpreter search path: never import from cwd or user installs.
    (DEST / "python314._pth").write_text("python314.zip\n.\nsite-packages\n../preparation/warcraft2\n", encoding="utf-8")
    subprocess.run([str(DEST / "python.exe"), "-c", "import PIL, pefile; print('Preparation runtime:', PIL.__version__)"], check=True)
    files = [{"path": str(p.relative_to(DEST)).replace("\\", "/"), "sha256": hashlib.sha256(p.read_bytes()).hexdigest()}
             for p in sorted(DEST.rglob("*")) if p.is_file() and p != manifest_path]
    manifest_path.write_text(json.dumps({"python": PYTHON, "packages": versions, "sources": sources, "files": files}, indent=2), encoding="utf-8")
    print("Staged verified offline preparation runtime.")


if __name__ == "__main__":
    main()
