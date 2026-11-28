"""Stage the locally installed FFmpeg decoder; no game content is copied."""
import argparse
import os
from pathlib import Path
import shutil

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--ffmpeg", type=Path)
args = parser.parse_args()
source = args.ffmpeg or os.environ.get("FFMPEG_EXE") or shutil.which("ffmpeg")
if not source:
    import imageio_ffmpeg
    source = imageio_ffmpeg.get_ffmpeg_exe()
source = Path(source).resolve(strict=True)
target = Path(__file__).resolve().parent.parent / "ffmpeg.exe"
if source != target:
    shutil.copy2(source, target)
print(f"Staged campaign decoder: {target}")
