"""Optional offline probe. Run on Observatory --cook output.
Python 3.11, numpy, imagecodecs 2026.3.6 and ispc_texcomp 1.0.1.
No build or runtime dependency for the engine or kit.
"""
from pathlib import Path
import struct
import sys
import time
import numpy as np
import ispc_texcomp as enc
import imagecodecs as dec


def color(path):
    # S3PK entry 2, STP1 first slice at mip zero.
    data = path.read_bytes()
    assert data[8:12] == b"S3PK"
    start, size = struct.unpack_from("<QQ", data, 40 + 48 + 24)
    stp = memoryview(data)[start:start + size]
    assert stp[8:12] == b"STP1"
    w, h, _, _, offset, n = struct.unpack_from("<IIIIQQ", stp, 56)
    assert n == w * h * 4 and w % 4 == h % 4 == 0
    return np.frombuffer(stp, np.uint8, n, offset).reshape(h, w, 4)


def light():
    # Unsigned hemispherical radiance with dark sky and a bright source.
    v, u = np.indices((256, 512)) / 256
    sun = np.exp(-((u - 0.7)**2 + (v - 0.3)**2) * 3000)
    return np.stack([0.001 + v**4 + sun * 64, 0.005 + v**2 + sun * 32,
                     0.01 + 2 * v + sun * 8, np.ones_like(v)], -1).astype(np.float16)


def trial(image, fmt, profile):
    hdr = fmt == 6
    h, w = image.shape[:2]
    settings = (enc.BC6HEncSettings if hdr else enc.BC7EncSettings).from_profile(profile)
    compress = enc.compress_blocks_bc6h if hdr else enc.compress_blocks_bc7
    surface = enc.RGBASurface(image.tobytes(), w, h, image.strides[0])
    start = time.perf_counter()
    data = compress(surface, settings)
    elapsed = (time.perf_counter() - start) * 1000
    assert len(data) == w * h
    reference = image[:, :, :3] if hdr else image
    result = dec.bcn_decode(data, fmt, shape=reference.shape)
    delta = np.abs(reference.astype(float) - result.astype(float))
    assert np.isfinite(delta).all()
    coverage = 0 if hdr else np.count_nonzero((reference[:, :, 3] >= 128) != (result[:, :, 3] >= 128))
    print(f"{fmt},{profile},{reference.nbytes},{len(data)},{elapsed:.3f},"
          f"{delta.mean():.6f},{np.percentile(delta, 95):.6f},{delta.max():.6f},{coverage}")


if __name__ == "__main__":
    print("bc,profile,raw,bytes,encode_ms,mean_abs,p95_abs,peak_abs,alpha_crossings")
    for effort in ("fast", "basic", "slow"):
        trial(color(Path(sys.argv[1])), 7, "alpha_" + effort)
        trial(light(), 6, effort)
