"""Synthesises the app's celebration sounds (original, no samples):
  four.wav   - a short crowd cheer
  six.wav    - a big crowd roar
  wicket.wav - a drum hit and two falling notes, with a crowd "ooh"
Usage: python3 tool/make_sounds.py assets/sounds
Pure Python (no numpy); 22.05 kHz mono 16-bit keeps the files small.
"""
import math
import random
import struct
import sys
import wave

RATE = 22050


def one_pole(signal, cutoff):
    """Simple low-pass filter."""
    a = math.exp(-2 * math.pi * cutoff / RATE)
    out, y = [], 0.0
    for x in signal:
        y = (1 - a) * x + a * y
        out.append(y)
    return out


def band(signal, lo, hi):
    """Band-pass as the difference of two low-passes."""
    return [h - l for h, l in zip(one_pole(signal, hi), one_pole(signal, lo))]


def envelope(n, attack, release, shape=1.0):
    out = []
    for i in range(n):
        t = i / RATE
        dur = n / RATE
        if t < attack:
            e = (t / attack) ** 0.6
        elif t > dur - release:
            e = max(0.0, (dur - t) / release) ** shape
        else:
            e = 1.0
        out.append(e)
    return out


def crowd(seconds, swell, seed):
    """Many voices: noise in the 'ahh' band, with slowly wandering loudness
    per voice group, over a low rumble."""
    rnd = random.Random(seed)
    n = int(seconds * RATE)
    noise = [rnd.uniform(-1, 1) for _ in range(n)]
    rumble = one_pole(one_pole(noise, 220), 220)
    out = [0.0] * n
    for k in range(6):  # voice groups at different pitches
        lo = 250 + k * 140
        part = band([rnd.uniform(-1, 1) for _ in range(n)], lo, lo + 500)
        phase = rnd.uniform(0, 6.28)
        rate = rnd.uniform(1.5, 4.0)
        for i in range(n):
            lfo = 0.65 + 0.35 * math.sin(phase + 2 * math.pi * rate * i / RATE)
            out[i] += part[i] * lfo
    env = envelope(n, swell, seconds * 0.55, 1.6)
    return [(o * 1.4 + r * 3.0) * e for o, r, e in zip(out, rumble, env)]


def tone(freq, seconds, decay, harmonics=6):
    n = int(seconds * RATE)
    out = []
    for i in range(n):
        t = i / RATE
        s = sum(
            math.sin(2 * math.pi * freq * h * t) / h for h in range(1, harmonics + 1)
        )
        out.append(s * math.exp(-t / decay))
    return out


def mix(length, *tracks):
    out = [0.0] * length
    for start, data, gain in tracks:
        for i, x in enumerate(data):
            j = start + i
            if j < length:
                out[j] += x * gain
    return out


def save(path, samples):
    peak = max(abs(x) for x in samples) or 1.0
    scale = 0.7 * 32767 / peak  # about -3 dB
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(x * scale)) for x in samples))


def main(out_dir):
    save(f"{out_dir}/four.wav", crowd(1.2, 0.15, seed=4))
    save(f"{out_dir}/six.wav", crowd(2.2, 0.25, seed=6))

    # Wicket: drum hit, "dun-dun" falling notes, crowd "ooh".
    n = int(1.8 * RATE)
    rnd = random.Random(1)
    hit = [
        math.sin(2 * math.pi * 55 * (i / RATE)) * math.exp(-(i / RATE) / 0.25)
        + rnd.uniform(-1, 1) * math.exp(-(i / RATE) / 0.03) * 0.6
        for i in range(int(0.8 * RATE))
    ]
    note1 = one_pole(tone(220.0, 0.45, 0.25), 1800)  # A3
    note2 = one_pole(tone(174.6, 0.9, 0.45), 1800)  # F3
    ooh = band([rnd.uniform(-1, 1) for _ in range(n)], 300, 650)
    ooh_env = [
        math.sin(math.pi * min(1.0, i / n)) ** 1.5 for i in range(n)
    ]
    ooh = [o * e for o, e in zip(ooh, ooh_env)]
    save(
        f"{out_dir}/wicket.wav",
        mix(
            n,
            (0, hit, 1.0),
            (int(0.02 * RATE), note1, 0.55),
            (int(0.38 * RATE), note2, 0.6),
            (int(0.25 * RATE), ooh, 1.6),
        ),
    )


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "assets/sounds")
