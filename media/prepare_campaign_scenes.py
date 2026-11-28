"""Prepare local campaign presentation sidecars from a Warcraft I Remastered install."""

import argparse
import subprocess
from pathlib import Path

import imageio_ffmpeg


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--data-dir",
        type=Path,
        default=Path("Warcraft I Remastered/x86/data"),
        help="path to the installed x86/data directory",
    )
    args = parser.parse_args()
    data = args.data_dir.resolve()
    movies = data.parent / "movies"
    output = data / "campaign_scenes"
    output.mkdir(parents=True, exist_ok=True)
    ffmpeg = imageio_ffmpeg.get_ffmpeg_exe()

    def transcode(source: Path, target: Path, *options: str) -> None:
        if not source.is_file():
            raise FileNotFoundError(f"Original game movie not found: {source}")
        if (
            target.is_file()
            and target.stat().st_size > 0
            and target.stat().st_mtime_ns >= source.stat().st_mtime_ns
        ):
            return
        temporary_target = target.with_name(f"{target.stem}.tmp{target.suffix}")
        try:
            subprocess.run(
                [
                    ffmpeg,
                    "-y",
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-i",
                    str(source),
                    *options,
                    str(temporary_target),
                ],
                check=True,
            )
            temporary_target.replace(target)
        finally:
            temporary_target.unlink(missing_ok=True)

    movies_to_prepare = (
        ("human_briefing", "human_intro", "10"),
        ("orc_briefing", "orc_intro", "10"),
        ("logocentered", "logocentered_intro", "30000/1001"),
        ("intro", "opening_story", "30000/1001"),
    )
    for movie_name, output_name, frame_rate in movies_to_prepare:
        source = movies / f"{movie_name}.webm"
        if movie_name == "intro":
            video_filter = f"fps={frame_rate},scale=1280:720:flags=lanczos"
            lossless = "0"
            quality = "92"
        else:
            video_filter = f"fps={frame_rate},scale=1280:798:flags=lanczos,pad=1280:800:0:1"
            lossless = "1"
            quality = "100"
        transcode(
            source,
            output / f"{output_name}.webp",
            "-an",
            "-vf",
            video_filter,
            "-c:v",
            "libwebp_anim",
            "-lossless",
            lossless,
            "-quality",
            quality,
            "-loop",
            "1",
        )
        transcode(
            source,
            output / f"{output_name}.opus",
            "-vn",
            "-c:a",
            "copy",
        )

    print(f"Prepared startup and briefing sidecars in {output}")


if __name__ == "__main__":
    main()
