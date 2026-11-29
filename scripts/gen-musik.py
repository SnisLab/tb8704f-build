#!/usr/bin/env python3
"""Generate a quiet stereo test melody (48 kHz, 16 bit) for the speaker/headphone tests.
usage: gen-musik.py out.wav
Not bit-identical to the file used during bring-up (that generator was not kept), but the same kind:
short sine notes with fade in/out (no abrupt note ends -> no crackling) at low level."""
import math, struct, sys, wave
RATE = 48000
NOTES = [262, 294, 330, 349, 392, 440, 494, 523, 494, 440, 392, 349, 330, 294, 262, 0]  # C major up/down
frames = bytearray()
for rep in range(3):
    for f in NOTES:
        n = int(RATE * 0.4)
        for i in range(n):
            env = min(1.0, i / (RATE * 0.03), (n - 1 - i) / (RATE * 0.06))
            v = 0.0 if f == 0 else 0.25 * env * (math.sin(2 * math.pi * f * i / RATE) + 0.3 * math.sin(4 * math.pi * f * i / RATE)) / 1.3
            s = int(v * 32767)
            frames += struct.pack("<hh", s, s)
w = wave.open(sys.argv[1], "wb")
w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE)
w.writeframes(bytes(frames)); w.close()
