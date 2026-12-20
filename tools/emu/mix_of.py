"""Works out how loud each part of a song is in a recording of the real game, by least squares.

    python tools/emu/mix_of.py real.wav start length song

Prints each part's gain in the real recording next to the one our player uses when the part is on.
"""
import json, os, subprocess, sys
import numpy as np
from compare_sound import RATE, read
from scipy.signal import correlate

SONGS = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'local_assets', 'audio', 'songs')


def part(file):
    raw = subprocess.run(['ffmpeg', '-v', 'error', '-i', os.path.join(SONGS, file), '-f', 'f32le', '-ac', '2', '-ar', str(RATE), '-'],
                         stdout=subprocess.PIPE, check=True).stdout
    return np.frombuffer(raw, np.float32).reshape(-1, 2)


def main():
    real, start, length = read(sys.argv[1]), float(sys.argv[2]), float(sys.argv[3])
    at = int(start * RATE) if start >= 0 else len(real) + int(start * RATE)
    real = real[at:at + int(length * RATE)]
    song = json.load(open(os.path.join(SONGS, sys.argv[4] + '.json')))
    files = [(c, part(f)) for c, f, *_ in song['parts']]
    print('song %s: %.2f s, loops from %.2f s' % (sys.argv[4], song['seconds'], song['loop']))
    step = int(5 * RATE)
    back = files[0][1].mean(1)
    for t in range(0, len(real) - step + 1, step):
        piece = real[t:t + step]
        c = correlate(back, piece.mean(1), 'valid', 'fft')
        power = np.cumsum(np.concatenate(([0.0], back.astype(np.float64) ** 2)))
        power = np.sqrt(power[step:] - power[:-step]) + 1e-3
        k = int(np.argmax(c[:len(power)] / power))
        rows = [f[k:k + step] for _c, f in files]
        A = np.stack([r.reshape(-1) for r in rows], 1).astype(np.float64)
        loud = np.sqrt((A ** 2).mean(0))
        use = loud > 1e-4
        g = np.zeros(len(rows))
        g[use] = np.linalg.lstsq(A[:, use], piece.reshape(-1).astype(np.float64), rcond=None)[0]
        rest = piece.reshape(-1) - A @ g
        print('real %5.1f s = song %7.3f s  left over %4.1f%%  %s' % (t / RATE, k / RATE, 100 * (rest ** 2).sum() / (piece ** 2).sum(),
              '  '.join('%s:%s' % (c if c >= 0 else 'stream', '%.2f' % x if u else '-') for (c, _f), x, u in zip(files, g, use))))


if __name__ == '__main__':
    main()
