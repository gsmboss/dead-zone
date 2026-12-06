"""Синтез звуков Dead Zone, которых нет в наборах: взмах оружия ближнего боя и шаги по траве,
снегу, металлу. Запуск: python3 tools/sfx/make_sfx.py (нужны numpy и ffmpeg с libvorbis).
Пишет audio/player/footstep_<grass|snow|metal>_0N.ogg и audio/weapons/melee_swing_0N.ogg."""
import os
import subprocess
import tempfile
import wave

import numpy as np

RATE = 22050
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def lowpass(signal, cutoff):
    """Однополюсный фильтр; cutoff — число или массив (Гц) на каждый отсчёт."""
    cutoff = np.broadcast_to(np.asarray(cutoff, dtype=float), signal.shape)
    alpha = 1.0 - np.exp(-2.0 * np.pi * cutoff / RATE)
    out = np.empty_like(signal)
    acc = 0.0
    for i, (x, a) in enumerate(zip(signal, alpha)):
        acc += a * (x - acc)
        out[i] = acc
    return out


def highpass(signal, cutoff):
    return signal - lowpass(signal, cutoff)


def envelope(length, attack, release_power=2.0):
    t = np.linspace(0.0, 1.0, length)
    attack_part = np.clip(t / max(attack, 1e-4), 0.0, 1.0)
    return attack_part * (1.0 - t) ** release_power


def normalize(signal, peak=0.85):
    return signal / (np.max(np.abs(signal)) + 1e-9) * peak


def swing(rng, heavy):
    duration = 0.38 if heavy else 0.3
    n = int(RATE * duration)
    t = np.linspace(0.0, 1.0, n)
    noise = rng.standard_normal(n)
    # Свист рассекаемого воздуха: полоса шума, частота растёт к середине взмаха и падает
    centre = (500.0 if heavy else 800.0) + (1800.0 if heavy else 2600.0) * np.sin(np.pi * t) ** 2
    band = lowpass(highpass(noise, centre * 0.55), centre)
    amp = np.sin(np.pi * np.clip(t * 1.15, 0.0, 1.0)) ** 3
    return normalize(band * amp, 0.7)


def crackles(rng, n, count, width, cutoff):
    out = np.zeros(n)
    for _ in range(count):
        start = rng.integers(0, max(1, n - width))
        burst = rng.standard_normal(width) * envelope(width, 0.05, 3.0) * rng.uniform(0.4, 1.0)
        out[start:start + width] += burst
    return highpass(out, cutoff)


def footstep_grass(rng):
    n = int(RATE * 0.2)
    rustle = highpass(rng.standard_normal(n), 2500.0) * envelope(n, 0.08, 2.5) * 0.5
    thump = lowpass(rng.standard_normal(n), 180.0) * envelope(n, 0.02, 6.0) * 3.0
    return normalize(rustle + crackles(rng, n, 14, 90, 1800.0) * 0.6 + thump, 0.75)


def footstep_snow(rng):
    n = int(RATE * 0.26)
    crunch = crackles(rng, n, 40, 60, 900.0)
    crunch = lowpass(crunch, 3500.0) * envelope(n, 0.15, 1.6)
    thump = lowpass(rng.standard_normal(n), 140.0) * envelope(n, 0.02, 5.0) * 3.0
    return normalize(crunch + thump, 0.75)


def footstep_metal(rng):
    n = int(RATE * 0.32)
    t = np.arange(n) / RATE
    ring = np.zeros(n)
    base = rng.uniform(330.0, 420.0)
    for ratio, decay, gain in ((1.0, 14.0, 1.0), (2.76, 20.0, 0.6), (5.4, 28.0, 0.35), (8.9, 40.0, 0.2)):
        ring += np.sin(2 * np.pi * base * ratio * t + rng.uniform(0, 6.28)) * np.exp(-decay * t) * gain
    click = highpass(rng.standard_normal(n), 1500.0) * envelope(n, 0.005, 25.0)
    thump = lowpass(rng.standard_normal(n), 160.0) * envelope(n, 0.01, 7.0) * 2.5
    return normalize(ring * 0.5 + click * 0.8 + thump, 0.8)


def write_ogg(signal, path):
    pcm = (np.clip(signal, -1.0, 1.0) * 32767).astype(np.int16)
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tmp:
        wav_path = tmp.name
    with wave.open(wav_path, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(RATE)
        wav.writeframes(pcm.tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", wav_path, "-c:a", "libvorbis", "-q:a", "4", path],
                   check=True)
    os.remove(wav_path)
    print(os.path.relpath(path, ROOT))


def main():
    rng = np.random.default_rng(2026)
    for i in range(3):
        write_ogg(swing(rng, heavy=i == 2), os.path.join(ROOT, "audio/weapons/melee_swing_%02d.ogg" % (i + 1)))
    for surface, make in (("grass", footstep_grass), ("snow", footstep_snow), ("metal", footstep_metal)):
        for i in range(4):
            write_ogg(make(rng), os.path.join(ROOT, "audio/player/footstep_%s_%02d.ogg" % (surface, i + 1)))


if __name__ == "__main__":
    main()
