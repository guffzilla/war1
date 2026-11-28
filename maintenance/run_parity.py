"""Replay a large local W1 oracle fixture one case at a time, with bounded memory.

No fixture expectations are changed. Original traces remain local user data.
Each subprocess runs the same Odin comparison for both recorded player views.
"""
import argparse
import json
from pathlib import Path
import subprocess
import tempfile


class JSONStream:
    def __init__(self, source, chunk=256 * 1024, maximum=256 * 1024 * 1024):
        self.source, self.chunk, self.maximum = source, chunk, maximum
        self.buffer, self.at, self.eof = "", 0, False
        self.decoder = json.JSONDecoder()

    def more(self):
        self.buffer = self.buffer[self.at:]
        self.at = 0
        data = self.source.read(self.chunk)
        self.eof = not data
        self.buffer += data
        if len(self.buffer) > self.maximum:
            raise ValueError("One fixture value exceeds the case memory limit")

    def peek(self):
        while True:
            while self.at < len(self.buffer) and self.buffer[self.at].isspace():
                self.at += 1
            if self.at < len(self.buffer):
                return self.buffer[self.at]
            if self.eof:
                return ""
            self.more()

    def take(self, expected):
        if self.peek() != expected:
            raise ValueError(f"Expected {expected!r} in fixture")
        self.at += 1

    def value(self):
        self.peek()
        while True:
            try:
                value, end = self.decoder.raw_decode(self.buffer, self.at)
                # A scalar at a chunk boundary might have more digits coming.
                if end == len(self.buffer) and not self.eof:
                    self.more()
                    continue
                if end < len(self.buffer) and self.buffer[end] not in " \r\n\t,:]}":
                    raise ValueError("Missing JSON value delimiter")
                self.at = end
                return value
            except json.JSONDecodeError:
                if self.eof:
                    raise ValueError("Incomplete or invalid fixture JSON") from None
                self.more()


def fixture_cases(source, metadata, chunk=256 * 1024):
    stream = JSONStream(source, chunk)
    stream.take("{")
    seen = set()
    while True:
        key = stream.value()
        if not isinstance(key, str) or key in seen:
            raise ValueError("Invalid or duplicate fixture field")
        seen.add(key)
        stream.take(":")
        if key == "cases":
            if metadata.get("format_version") != 1 or metadata.get("dispatcher") != "0050a2f0":
                raise ValueError("Required native fixture metadata must precede cases")
            stream.take("[")
            if stream.peek() != "]":
                while True:
                    case = stream.value()
                    if not isinstance(case, dict) or not case.get("frames"):
                        raise ValueError("Empty or invalid oracle case")
                    yield case
                    if stream.peek() == "]":
                        break
                    stream.take(",")
            stream.take("]")
        else:
            metadata[key] = stream.value()
        if stream.peek() == "}":
            break
        stream.take(",")
    stream.take("}")
    if stream.peek() or "cases" not in seen:
        raise ValueError("Trailing data or missing fixture cases")


def main():
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture", type=Path, default=root / "analysis/native_interaction_parity.json")
    parser.add_argument("--worker", type=Path, default=root / "war1arena.exe")
    parser.add_argument("--data-dir", type=Path, required=True)
    parser.add_argument("--timeout", type=float, default=120)
    parser.add_argument("--report", type=Path, default=root / "analysis/full-interaction-report.json")
    args = parser.parse_args()
    analysis = (root / "analysis").resolve()
    analysis.mkdir(exist_ok=True)
    metadata, results = {}, []
    count, ticks = 0, 0
    # TemporaryDirectory's recursive cleanup is confined to this verified path.
    with tempfile.TemporaryDirectory(prefix="parity-", dir=analysis) as temporary:
        staging = Path(temporary).resolve()
        if not staging.is_relative_to(analysis):
            raise ValueError("Invalid fixture staging directory")
        with args.fixture.open(encoding="utf-8-sig") as source:
            for count, case in enumerate(fixture_cases(source, metadata), 1):
                path = staging / "case.json"
                path.write_text(json.dumps({**metadata, "cases": [case]}, separators=(",", ":")), encoding="utf-8")
                command = [str(args.worker.resolve()), "--native-interaction-parity-check",
                           "--native-interaction-fixture=" + str(path), "--data-dir", str(args.data_dir.resolve())]
                run = subprocess.run(command, cwd=root, capture_output=True, timeout=args.timeout)
                output = (run.stdout + run.stderr).decode("utf-8", errors="replace")
                if run.returncode:
                    print(output, flush=True)
                    raise RuntimeError(f"Native comparison failed: {case.get('name')}")
                report = json.loads((analysis / "odin_interaction_parity_report.json").read_text())
                if report["source_sha256"] != metadata["source_sha256"] or report["script_sha256"] != metadata["script_sha256"]:
                    raise ValueError("Comparison source identity changed")
                expected_views = 2 if case.get("network_humans") else 1
                batch = report["results"]
                if len(batch) != expected_views or any(not r["passed"] or r["matched_ticks"] != len(case["frames"]) for r in batch):
                    raise ValueError("Missing or incomplete comparison views")
                results.extend(batch)
                ticks += sum(r["matched_ticks"] for r in batch)
                print(f"[{count}] {case['name']}: {expected_views} views, {ticks} total matching ticks", flush=True)
    if not count:
        raise ValueError("No cases compared")
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps({"source_sha256": metadata["source_sha256"],
        "script_sha256": metadata["script_sha256"], "cases": count, "views": len(results),
        "matching_ticks": ticks, "results": results}, indent=2), encoding="utf-8")
    print(f"PASS: {count} cases, {len(results)} views, {ticks} matching ticks; {args.report}")


if __name__ == "__main__":
    main()
