"""Extract the original UI reference without automating the user's desktop.

No frames or original game assets belong in git. Output stays under analysis.
"""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess

FRAMES = {
    'frontend-options': 360, 'frontend-sound': 370, 'frontend-speeds': 400,
    'title-menu': 530, 'custom-setup': 600, 'tips': 910,
    'pause-menu': 930, 'pause-speeds': 940, 'preferences-top': 1010,
    'preferences-scroll': 1100, 'game-options': 1120,
    'gameplay-top': 1140, 'gameplay-scroll': 1200,
}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--video', type=Path, default=Path.home()/'Videos/twitchtutorial.mov')
    p.add_argument('--output', type=Path, default=Path('analysis/menu-reference'))
    p.add_argument('--ffmpeg', type=Path)
    args = p.parse_args()
    ffmpeg = str(args.ffmpeg) if args.ffmpeg else str(Path('ffmpeg.exe').resolve()) if Path('ffmpeg.exe').is_file() else shutil.which('ffmpeg')
    if not ffmpeg or not args.video.is_file():
        raise SystemExit('Provide the tutorial video and ffmpeg')
    args.output.mkdir(parents=True, exist_ok=True)
    records = []
    for name, seconds in FRAMES.items():
        out = args.output/(name+'.png')
        subprocess.run([ffmpeg, '-hide_banner', '-loglevel', 'error', '-ss', str(seconds),
                        '-i', str(args.video), '-frames:v', '1', '-y', str(out)], check=True)
        records.append(dict(name=name, seconds=seconds, sha256=hashlib.sha256(out.read_bytes()).hexdigest()))
    (args.output/'index.json').write_text(json.dumps(dict(video_name=args.video.name,
        video_bytes=args.video.stat().st_size, frames=records), indent=2))
    print(f'Extracted {len(records)} timestamped menu reference frames into {args.output}')


if __name__ == '__main__':
    main()
