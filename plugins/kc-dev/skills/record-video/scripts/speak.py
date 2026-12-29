"""Speaks texts with the Kokoro voice. Run with the Python it is installed in.

Reads {"voice": name, "models": folder, "items": [{"text", "file"}]} on stdin and writes one WAV per item. The
model loads once for all of them.
"""
import json
import sys
from pathlib import Path

import soundfile
from kokoro_onnx import Kokoro

job = json.load(sys.stdin)
models = Path(job["models"])
kokoro = Kokoro(str(models / "kokoro-v1.0.fp16.onnx"), str(models / "voices-v1.0.bin"))
for item in job["items"]:
    samples, rate = kokoro.create(item["text"], voice=job["voice"], lang="en-us")
    soundfile.write(item["file"], samples, rate)
