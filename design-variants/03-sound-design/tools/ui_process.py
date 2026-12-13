"""Shape the decoded UI-sound takes (out/ui*_48000.f32) into short WAVs.

Each take is cut around its main event, gets a fast fade-in and a curved
fade-out, a high-pass against rumble, and is set to a quiet loudness: these
play on every tap, so they sit well under the timer ticks.
Output: wav/<name>.wav, 24 kHz mono 16-bit.
"""
import glob
import os
import wave

import numpy as np

ROOT = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(ROOT, 'wav')
os.makedirs(OUT, exist_ok=True)
RATE = 24000

# kind: (longest seconds, keep several events, loudness dB, high-pass Hz)
KINDS = {
    'uitap': (0.12, False, -33, 200),
    'uicheck': (0.35, False, -29, 150),
    'uisave': (0.3, False, -28, 70),
    'uidelete': (0.45, True, -30, 150),
    'uipage': (0.45, True, -31, 150),
    'uistart': (0.9, True, -24, 70),
    'uierror': (0.5, True, -27, 70),
}


def resample(x, sr, new, hp):
    n = int(round(len(x) * new / sr))
    out_n = n
    x = np.pad(x, (0, int(sr * 0.25)))
    n = int(round(len(x) * new / sr))
    spec = np.fft.rfft(x)
    f = np.fft.rfftfreq(len(x), 1 / sr)
    spec *= 1 / np.sqrt(1 + (hp / np.maximum(f, 1e-3)) ** 8)
    keep = n // 2 + 1
    spec = spec[:keep] if keep <= len(spec) else np.pad(spec, (0, keep - len(spec)))
    return (np.fft.irfft(spec, n) * (n / len(x)))[:out_n]


def envelope(x, sr, ms=3):
    w = max(1, int(sr * ms / 1000))
    return np.sqrt(np.convolve(x * x, np.ones(w) / w, mode='same'))


def limit(y, sr, ceiling):
    need = np.minimum(1.0, ceiling / np.maximum(np.abs(y), 1e-9))
    ahead = int(sr * 0.002)
    padded = np.pad(need, (0, ahead), constant_values=1.0)
    win = np.lib.stride_tricks.sliding_window_view(padded, ahead + 1).min(axis=1)
    rel = np.exp(-1 / (sr * 0.08))
    g = np.empty_like(win)
    cur = 1.0
    for i, t in enumerate(win):
        cur = t if t < cur else t + (cur - t) * rel
        g[i] = cur
    return y * g


def loudness(y, sr):
    """Loudest 100 ms of a roughly K-weighted signal (short UI sounds), dB."""
    spec = np.fft.rfft(np.pad(y, (0, sr)))
    f = np.fft.rfftfreq(len(y) + sr, 1 / sr)
    hp = 1 / np.sqrt(1 + (60 / np.maximum(f, 1e-3)) ** 4)
    shelf = 1 + (10 ** (4 / 20) - 1) / (1 + (1500 / np.maximum(f, 1e-3)) ** 2)
    k = np.fft.irfft(spec * hp * shelf, len(y) + sr)[:len(y)]
    n = int(sr * 0.1)
    k = np.pad(k, (0, max(0, n - len(k))))
    p = np.convolve(k * k, np.ones(n) / n, 'valid')
    return 10 * np.log10(p.max() + 1e-12)


def densest(x, sr, seconds):
    """The start of the loudest stretch of the given length."""
    n = int(sr * seconds)
    p = np.convolve(x * x, np.ones(n), 'valid')
    return int(p.argmax())


def stroke(x, sr, start, attack, length, tau):
    """A piece of continuous texture (scribble, crumple) given the envelope
    of one gesture: quick rise, then a natural die-away."""
    seg = x[start:start + int(sr * length)].copy()
    t = np.arange(len(seg)) / sr
    env = np.minimum(t / attack, 1) * np.exp(-np.maximum(t - attack, 0) / tau)
    return seg * env


def gesture(kind, x, sr):
    if kind == 'uicheck':
        # A check mark is two pencil strokes: a short one down, a longer
        # one up, with the lead barely lifting in between.
        at = densest(x, sr, 0.2)
        first = stroke(x, sr, at, 0.004, 0.05, 0.018)
        second = stroke(x, sr, at + int(sr * 0.05), 0.012, 0.13, 0.045)
        gap = np.zeros(int(sr * 0.012))
        return np.concatenate([first, gap, second, np.zeros(int(sr * 0.01))])
    if kind == 'uidelete':
        # One squeeze of the paper.
        at = densest(x, sr, 0.3)
        return np.concatenate([stroke(x, sr, at, 0.008, 0.32, 0.09), np.zeros(int(sr * 0.01))])
    return None


def shape(kind, x, sr):
    longest, several, target, hp = KINDS[kind]
    made = gesture(kind, x, sr)
    if made is not None:
        y = resample(made, sr, RATE, hp)
        edge = int(RATE * 0.002)
        y[:edge] *= np.linspace(0, 1, edge)
        y[-edge:] *= np.linspace(1, 0, edge)
        ceiling = 10 ** (-6 / 20)
        gain = 10 ** ((target - loudness(y, RATE)) / 20)
        gain = min(gain, ceiling / np.abs(y).max() * 10 ** (8 / 20))
        return limit(y * gain, RATE, ceiling)
    env = envelope(x, sr)
    top_i = int(env.argmax())
    top = env[top_i]
    # In a sequence (two knocks, knock then bell) start at the first event
    # that is loud enough, not at the loudest one.
    first = int(np.argmax(env > top * 10 ** (-12 / 20))) if several else top_i
    start = first
    # Taps must sound the instant the finger lands: almost no lead-in.
    lead = 0.003 if kind in ('uitap', 'uisave') else 0.02
    while start > max(0, first - int(sr * lead)) and env[start] > top * 10 ** (-24 / 20):
        start -= 1
    start = max(0, start - int(sr * 0.002))
    x = x[start:]
    env = env[start:]
    end_cap = int(sr * longest)
    if several:
        loud = np.nonzero(env[:end_cap] > top * 10 ** (-40 / 20))[0]
        end = loud[-1] + int(sr * 0.02)
    else:
        rel = first - start
        quiet = np.nonzero(env[rel:] < top * 10 ** (-36 / 20))[0]
        end = rel + quiet[0] + int(sr * 0.01) if len(quiet) else len(x)
    x = x[:min(end, end_cap, len(x))].copy()
    fade = max(int(len(x) * 0.4), 2)
    x[-fade:] *= np.linspace(1, 0, fade) ** 2
    ramp = int(sr * 0.002)
    x[:ramp] *= np.linspace(0, 1, ramp)
    y = resample(x, sr, RATE, hp)
    edge = int(RATE * 0.002)
    y[:edge] *= np.linspace(0, 1, edge)
    y[-edge:] *= np.linspace(1, 0, edge)
    ceiling = 10 ** (-6 / 20)
    gain = 10 ** ((target - loudness(y, RATE)) / 20)
    gain = min(gain, ceiling / np.abs(y).max() * 10 ** (8 / 20))
    return limit(y * gain, RATE, ceiling)


for f in sorted(glob.glob(os.path.join(ROOT, 'out', 'ui*_48000.f32'))):
    name = os.path.basename(f)[:-len('_48000.f32')]
    kind = name.rsplit('_', 1)[0]
    x = np.fromfile(f, dtype='<f4').astype(np.float64)
    y = shape(kind, x, 48000)
    pcm = np.clip(np.round(y * 32767), -32768, 32767).astype('<i2')
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(pcm.tobytes())
    print(f'{name:12s} {len(y) / RATE:4.2f}s peak {20 * np.log10(np.abs(y).max()):6.1f} dB '
          f'loud {loudness(y, RATE):6.1f} dB')
