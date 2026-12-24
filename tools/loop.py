#!/usr/bin/env python3
"""Cut a song so its end runs seamlessly into its start.
usage: loop.py song.mp3 start_seconds end_seconds out.oggdata [crossfade_ms]
The last 60 ms (or crossfade_ms) are crossfaded (equal power) into the audio just
before start. Use a few ms when there is only silence before start."""
import os, subprocess, sys, tempfile
import numpy as np
from scipy.io import wavfile

src, start, end, out = sys.argv[1], float(sys.argv[2]), float(sys.argv[3]), sys.argv[4]
work = tempfile.mkdtemp()
wav, looped = os.path.join(work, "in.wav"), os.path.join(work, "loop.wav")
subprocess.run(["ffmpeg", "-loglevel", "error", "-i", src, "-c:a", "pcm_s16le", wav], check=True)
rate, x = wavfile.read(wav)
x = x.astype(np.float64)
if x.ndim == 1:
    x = x[:, None]
a, b, fade = int(start * rate), int(end * rate), int((float(sys.argv[5]) if len(sys.argv) > 5 else 60) / 1000 * rate)
assert a >= fade and b <= len(x), "start must be at least one crossfade in, and end inside the song"
y = x[a:b].copy()
t = np.linspace(0, np.pi / 2, fade)[:, None]
y[-fade:] = y[-fade:] * np.cos(t) + x[a - fade:a] * np.sin(t)
wavfile.write(looped, rate, np.clip(y, -32768, 32767).astype(np.int16))
subprocess.run(["ffmpeg", "-loglevel", "error", "-y", "-i", looped, "-c:a", "libvorbis", "-q:a", "5", "-f", "ogg", out], check=True)
print("length %.2f s, jump at wrap %d, typical step %d" % (
    len(y) / rate, np.abs(y[0] - y[-1]).max(), np.percentile(np.abs(np.diff(y, axis=0)), 99)))
