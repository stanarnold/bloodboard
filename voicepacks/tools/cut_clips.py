#!/usr/bin/env python3
"""Cut Bloodboard voice pack clips out of one long recording.

Needs Python 3 and ffmpeg (https://ffmpeg.org) on your PATH. Works on Windows,
macOS and Linux.

Write a cue file, one callout per line: the callout name, where the line starts
and where it ends in the recording (seconds, or minutes:seconds):

    doublekill   1:10.8   1:11.9
    firstblood   83.2     84.6
    # lines starting with # are ignored

Then run:

    python cut_clips.py recording.wav cues.txt path/to/Bloodboard_Voice_MyPack/Sounds

Each clip is trimmed of leading and trailing silence, mixed to mono, evened out
in loudness so every callout plays at about the same volume, and saved as
<callout>.ogg. Use --pad to keep a little more around each cut.
"""

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

CALLOUTS = [
    "doublekill", "triplekill", "quadkill", "massacre",
    "killingspree", "rampage", "dominating", "unstoppable", "godlike", "legendary",
    "firstblood", "revenge", "takenlead", "nemesis", "bountyhunter",
    "bully", "spawncamper", "landlord",
]


def seconds(text):
    """'83.2', '1:23.2' or '0:01:23.2' -> seconds"""
    total = 0.0
    for part in text.split(":"):
        total = total * 60 + float(part)
    return total


def read_cues(path):
    cues = []
    for n, line in enumerate(Path(path).read_text(encoding="utf-8").splitlines(), 1):
        line = line.split("#", 1)[0].strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) != 3:
            sys.exit(f"{path}:{n}: expected 'callout start end', got: {line}")
        name, start, end = parts[0].lower(), seconds(parts[1]), seconds(parts[2])
        if end <= start:
            sys.exit(f"{path}:{n}: the end ({parts[2]}) must come after the start ({parts[1]})")
        if name not in CALLOUTS:
            print(f"warning: {path}:{n}: '{name}' isn't a Bloodboard callout; "
                  f"it will only play if your Pack.lua maps a callout to {name}.ogg")
        cues.append((name, start, end))
    return cues


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("recording", help="the long audio or video file")
    ap.add_argument("cues", help="text file: callout start end, one per line")
    ap.add_argument("out", help="the pack's Sounds folder")
    ap.add_argument("--pad", type=float, default=0.15, help="seconds kept before and after each cut (default 0.15)")
    ap.add_argument("--no-trim", action="store_true", help="don't trim silence at the ends")
    args = ap.parse_args()

    if not shutil.which("ffmpeg"):
        sys.exit("ffmpeg isn't installed or isn't on your PATH: https://ffmpeg.org/download.html")
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)

    filters = []
    if not args.no_trim:
        # trim silence from the start, then (by reversing) from the end
        trim = "silenceremove=start_periods=1:start_threshold=-45dB:start_silence=0.05"
        filters += [trim, "areverse", trim, "areverse"]
    # even out loudness, then a short fade at each end so a cut through music doesn't click
    filters += ["loudnorm=I=-16:TP=-1.5:LRA=11", "afade=t=in:d=0.02",
                "areverse", "afade=t=in:d=0.04", "areverse"]

    for name, start, end in read_cues(args.cues):
        a, b = max(0.0, start - args.pad), end + args.pad
        target = out / f"{name}.ogg"
        cmd = ["ffmpeg", "-v", "error", "-y", "-ss", f"{a:.3f}", "-to", f"{b:.3f}", "-i", args.recording,
               "-vn", "-ac", "1", "-ar", "44100", "-af", ",".join(filters),
               "-c:a", "libvorbis", "-q:a", "5", str(target)]
        subprocess.run(cmd, check=True)
        print(f"{target}  ({b - a:.1f}s cut)")

    missing = [c for c in CALLOUTS if not (out / f"{c}.ogg").exists() and not (out / f"{c}.mp3").exists()]
    if missing:
        print("No clip yet (text-to-speech will read these): " + ", ".join(missing))


if __name__ == "__main__":
    main()
