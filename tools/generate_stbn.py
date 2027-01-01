"""Bake the RSM RG8 atlas offline with Python, NumPy and SciPy."""
from pathlib import Path

import numpy as np
from scipy import fft


SIDE, FRAMES, TILES = 128, 64, 8
OUTPUT = Path(__file__).resolve().parents[1] / 'shaders/textures/stbn.dat'


def bake():
    # Penalize low frequencies in each XY slice and each pixel's time
    # sequence separately. Circular FFT boundaries include the frame wrap.
    f = fft.fftfreq(SIDE)
    xy = np.hypot(f[:, None], f[None, :])
    t = fft.fftfreq(FRAMES)[:, None, None]
    loss = np.exp(-(xy / 0.17)**2) + np.exp(-(t / 0.115)**2)
    loss = loss[:, :, :SIDE // 2 + 1].astype(np.float32)

    def low(x):
        return fft.irfftn(fft.rfftn(x, workers=4) * loss, workers=4)

    rng = np.random.default_rng(731590)
    channels = []
    for angular in (True, False):
        x = rng.random((FRAMES, SIDE, SIDE), dtype=np.float32)
        # Project back onto uniform ranks after each descent step. For
        # rotation, suppress noise in the actual disc direction as well.
        ranks = (np.arange(x.size, dtype=np.float32) + 0.5) / x.size
        tau = 2 * np.pi
        for _ in range(32):
            gradient = low(x - 0.5)
            if angular:
                c, s = np.cos(tau * x), np.sin(tau * x)
                angular_gradient = (c * low(s) - s * low(c)) / tau
                gradient = 0.35 * gradient + 0.65 * angular_gradient
            order = np.argsort((x - 0.8 * gradient).ravel())
            x.ravel()[order] = ranks
        channels.append((x * 256).astype(np.uint8))
    return np.stack(channels, axis=-1)


def validate(data):
    # Power relative to white noise of the same variance, excluding DC.
    angle = (data[..., 0].astype(np.float32) + 0.5) * (2 * np.pi / 256)
    f = fft.fftfreq(SIDE)
    band = np.hypot(f[:, None], f[None, :]) < 0.1
    band[0, 0] = False
    for name, channel in [('angle', data[..., 0]), ('radius', data[..., 1]),
                          ('cos', np.cos(angle)), ('sin', np.sin(angle))]:
        x = channel.astype(np.float32)
        x = (x - x.mean()) / x.std()
        spatial = np.mean(abs(fft.fft2(x, norm='ortho')[:, band])**2)
        temporal = np.mean(abs(fft.rfft(x, axis=0, norm='ortho')[1:7])**2)
        print(f'{name}: XY {spatial:.4f}, time {temporal:.4f}')
        if max(spatial, temporal) >= 0.5:
            raise ValueError(f'Insufficient low-frequency suppression: {name}')


if __name__ == '__main__':
    data = bake()
    validate(data)
    atlas = data.reshape(TILES, TILES, SIDE, SIDE, 2).transpose(0, 2, 1, 3, 4)
    atlas.tofile(OUTPUT)
