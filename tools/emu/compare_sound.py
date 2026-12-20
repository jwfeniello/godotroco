"""Compares two recordings of the same stage: the real game's (PPSSPP, DumpAudio) and ours (tests/listen.gd).

    python tools/emu/compare_sound.py real.wav start length ours.wav

Finds where our song stands when the real recording begins, and prints for both: how well the waves agree,
the level, and the level of each octave band. start and length in seconds; a negative start counts from the end.
"""
import sys
import numpy as np
from scipy.io import wavfile
from scipy.signal import correlate, resample_poly

RATE, LOW = 44100, 11025


def read(path):
    rate, x = wavfile.read(path)
    assert rate == RATE, rate
    return x.astype(np.float32) / 32768


def low(x):
    return resample_poly(x.mean(1), 1, RATE // LOW)


def bands(x):
    """Level in dB per octave band."""
    n = 1 << 14
    m = x.mean(1)
    s = np.mean([np.abs(np.fft.rfft(m[i:i + n] * np.hanning(n))) ** 2 for i in range(0, len(m) - n, n // 2)], 0)
    f = np.fft.rfftfreq(n, 1 / RATE)
    edges = [44, 88, 177, 354, 707, 1414, 2828, 5657, 11314, 20000]
    return [10 * np.log10(s[(f >= a) & (f < b)].sum() + 1e-9) for a, b in zip(edges, edges[1:])]


def place(real, ours):
    """Sample of ours at which the real piece begins, and the correlation there."""
    a, b = low(real), low(ours)
    c = correlate(b, a, 'valid', 'fft')
    power = np.sqrt(np.convolve(b ** 2, np.ones(len(a), np.float32), 'valid') * (a ** 2).sum() + 1e-9) if len(a) < 4000 else \
        np.sqrt((np.cumsum(np.concatenate(([0], b ** 2)))[len(a):] - np.cumsum(np.concatenate(([0], b ** 2)))[:-len(a)]) * (a ** 2).sum() + 1e-9)
    r = c / power
    k = int(np.argmax(r))
    return k * (RATE // LOW), float(r[k])


def main():
    real, start, length, ours = read(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3]), read(sys.argv[4])
    at = int(start * RATE) if start >= 0 else len(real) + int(start * RATE)
    real = real[at:at + int(length * RATE)]
    print('real level %.1f dB, ours %.1f dB (whole files)' % tuple(20 * np.log10(np.sqrt((x ** 2).mean()) + 1e-9) for x in (real, ours)))
    step = int(5 * RATE)
    for t in range(0, len(real) - step + 1, step):
        piece = real[t:t + step]
        k, r = place(piece, ours)
        match = ours[k:k + step]
        gain = 20 * np.log10(np.sqrt((match ** 2).mean()) / (np.sqrt((piece ** 2).mean()) + 1e-9))
        print('real %5.1f s = ours %6.2f s  agreement %.3f  ours louder by %+.1f dB   octaves %s' % (
            t / RATE, k / RATE, r, gain, ' '.join('%+.1f' % (b - a) for a, b in zip(bands(piece), bands(match)))))


if __name__ == '__main__':
    main()
