"""Shape the decoded takes into the app's sound files.

Each take is cut around its main event (the loudest moment), not the first
noise: start a few ms before the attack, end when the tail fades.

finish_*: 24 kHz mono 16-bit, up to 4.6 s, slow fade, loudness matched
          (RMS of the first 1.5 s = -13 dBFS, like the current files) with a soft limiter so the
          attacks stay under -1 dBFS.
tick_*:   16 kHz mono 16-bit, short, peak -12 dBFS like the current ticks.
"""
import glob
import os
import sys
import wave

import numpy as np

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, 'wav')
os.makedirs(OUT, exist_ok=True)

FINISH = {'bowl', 'gong', 'tingsha', 'bamboo', 'kalimba'}
TICK_LENGTH = {'wood': 0.22, 'drop': 0.4, 'paper': 0.3, 'softbell': 0.6, 'marimba': 0.5}


def db(x):
    return 20 * np.log10(max(x, 1e-9))


def resample(x, sr, new, hp):
    """FFT resample with a gentle high-pass at `hp` Hz (removes rumble)."""
    n = int(round(len(x) * new / sr))
    # Zero padding keeps the filter from wrapping the attack onto the tail.
    pad = int(sr * 0.25)
    out_n = n
    x = np.pad(x, (0, pad))
    n = int(round(len(x) * new / sr))
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / sr)
    spec *= 1 / np.sqrt(1 + (hp / np.maximum(f, 1e-3)) ** 8)
    keep = n // 2 + 1
    spec = spec[:keep] if keep <= len(spec) else np.pad(spec, (0, keep - len(spec)))
    return (np.fft.irfft(spec, n) * (n / len(x)))[:out_n]


def envelope(x, sr, ms=5):
    w = max(1, int(sr * ms / 1000))
    return np.sqrt(np.convolve(x * x, np.ones(w) / w, mode='same'))


def limit(y, sr, ceiling):
    """Peak limiter: 2 ms look-ahead, 120 ms release."""
    need = np.minimum(1.0, ceiling / np.maximum(np.abs(y), 1e-9))
    ahead = int(sr * 0.002)
    padded = np.pad(need, (0, ahead), constant_values=1.0)
    win = np.lib.stride_tricks.sliding_window_view(padded, ahead + 1).min(axis=1)
    rel = np.exp(-1 / (sr * 0.12))
    g = np.empty_like(win)
    cur = 1.0
    for i, t in enumerate(win):
        cur = t if t < cur else t + (cur - t) * rel
        g[i] = cur
    return y * g


def shape(kind, x, sr):
    finish = kind in FINISH
    env = envelope(x, sr)
    top_i = int(env.argmax())
    top = env[top_i]
    # Attack: walk back from the loudest moment while the sound is still rising.
    look = int(sr * (0.15 if finish else 0.025))
    rise = 10 ** ((-30 if finish else -18) / 20)
    start = top_i
    while start > max(0, top_i - look) and env[start] > top * rise:
        start -= 1
    start = max(0, start - int(sr * 0.003))
    x = x[start:]
    env = env[start:]
    if finish:
        longest = int(sr * {'bamboo': 3.0, 'gong': 4.2}.get(kind, 4.6))
    else:
        longest = int(sr * TICK_LENGTH[kind])
    if finish:
        # Finish sounds may have several strikes (bamboo): keep until the last loud moment.
        loud = np.nonzero(env > top * 10 ** (-50 / 20))[0]
        end = min(longest, len(x), loud[-1] + int(sr * 0.05))
    else:
        # Ticks keep only the first event.
        quiet = np.nonzero(env[top_i - start:] < top * 10 ** (-38 / 20))[0]
        end = min(longest, len(x), (top_i - start + quiet[0] + int(sr * 0.03)) if len(quiet) else len(x))
    x = x[:end].copy()
    # Tail: a long curved fade so nothing is cut off.
    fade = int(len(x) * (0.25 if finish else 0.5))
    x[-fade:] *= np.linspace(1, 0, fade) ** 2
    ramp = int(sr * (0.015 if kind == 'paper' else 0.002))
    x[:ramp] *= np.linspace(0, 1, ramp)
    new = 24000 if finish else 16000
    y = resample(x, sr, new, 40 if finish else {'paper': 250}.get(kind, 70))
    # The zero-phase filter can lift the first and last samples: ramp them again.
    edge = int(new * 0.002)
    y[:edge] *= np.linspace(0, 1, edge)
    y[-edge:] *= np.linspace(1, 0, edge)
    # Match perceived loudness to the current files (see TARGET), limiting the
    # peaks; at most MAX_LIMIT dB of limiting so attacks keep some bite.
    ceiling = 10 ** ((-1 if finish else -6) / 20)
    gain = 10 ** ((TARGET['finish' if finish else 'tick'] - loudness(y, new)) / 20)
    gain = min(gain, ceiling / np.abs(y).max() * 10 ** ((14 if kind == "bamboo" else MAX_LIMIT) / 20))
    y = limit(y * gain, new, ceiling)
    return y, new


MAX_LIMIT = 10


def loudness(y, sr):
    """Momentary loudness: the loudest 400 ms of a roughly K-weighted signal, dB."""
    spec = np.fft.rfft(np.pad(y, (0, sr)))
    f = np.fft.rfftfreq(len(y) + sr, 1 / sr)
    hp = 1 / np.sqrt(1 + (60 / np.maximum(f, 1e-3)) ** 4)
    shelf = 1 + (10 ** (4 / 20) - 1) / (1 + (1500 / np.maximum(f, 1e-3)) ** 2)
    k = np.fft.irfft(spec * hp * shelf, len(y) + sr)[:len(y)]
    n = int(sr * 0.4)
    k = np.pad(k, (0, max(0, n - len(k))))
    p = np.convolve(k * k, np.ones(n) / n, 'valid')
    return 10 * np.log10(p.max() + 1e-12)


def read_wav(path):
    with wave.open(path) as w:
        a = np.frombuffer(w.readframes(w.getnframes()), '<i2').astype(np.float64) / 32768
        return a, w.getframerate()


# Targets: the average loudness of the current app sounds of each kind.
CURRENT = 'C:/Sadhana/design-variants/03-sound-design/old'
TARGET = {}
for group in ('finish', 'tick'):
    values = [loudness(*read_wav(p)) for p in glob.glob(os.path.join(CURRENT, group + '_*.wav'))]
    TARGET[group] = float(np.mean(values))
print('targets', {k: round(v, 1) for k, v in TARGET.items()})


# Extra takes cut from another source: name -> source take.
ALIAS = {'softbell_t': 'tingsha_a'}
names = sys.argv[1:]
sources = {os.path.basename(f)[:-4].rsplit('_', 1)[0]: f for f in glob.glob(os.path.join(ROOT, 'out', '*.f32'))}
for name in sorted(set(sources) | set(ALIAS)):
    f = sources[ALIAS.get(name, name)]
    sr = os.path.basename(f)[:-4].rsplit('_', 1)[1]
    if names and name not in names:
        continue
    x = np.fromfile(f, dtype='<f4').astype(np.float64)
    y, new = shape(name.split('_')[0], x, int(sr))
    pcm = np.clip(np.round(y * 32767), -32768, 32767).astype('<i2')
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(new)
        w.writeframes(pcm.tobytes())
    rms = np.sqrt((y[:int(new * 1.5)] ** 2).mean())
    print(f'{name:12s} {len(y) / new:4.2f}s peak {db(np.abs(y).max()):6.1f} dB rms {db(rms):6.1f} dB')
