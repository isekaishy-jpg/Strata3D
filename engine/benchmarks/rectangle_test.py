"""Numerical check of the fixed-size two-horizon LTC integration.

Run with Python 3. No GPU dependencies. Compare the edge fit to the exact
angle integral and a mirrored scalar implementation of the shader to a
general polygon clipper. The GPU fixture comparison tests the shader itself.
"""
from math import acos, atan2, cos, pi, sin, sqrt
from pathlib import Path
from random import Random


def dot(a, b):
    return sum(x*y for x, y in zip(a, b))


def cross(a, b):
    x, y, z = a
    i, j, k = b
    return y*k-z*j, z*i-x*k, x*j-y*i


def norm(v):
    return sqrt(dot(v, v))


def unit(v):
    d = max(1e-16, norm(v))
    return tuple(x/d for x in v)


def fit(x):
    return (.25+x*(.259258534+x*(.055792231+x*.000706329511))) / (
        1.+x*(1.67365363+x*(.788654788+x*.0924482388)))


def edge(a, b):
    c = dot(a, b)
    v = cross(a, b)
    f = fit(abs(c))
    return v[2]*(f if c >= 0 else .5/max(1e-12, norm(v))-f)


def cut(a, b):
    x, y, _ = tuple(abs(b[2])*s + abs(a[2])*t for s, t in zip(a, b))
    return unit((x, y, 0.))


def pairs(p):
    return zip(p, p[1:] + p[:1])


def fixed(points, transform):
    a, b, c, d = points
    e = a
    if min(p[2] for p in points) <= 0:
        if a[2] <= 0 < b[2]:
            a, b, c, d = b, c, d, a
        elif b[2] <= 0 < c[2]:
            a, b, c, d = c, d, a, b
        elif c[2] <= 0 < d[2]:
            a, b, c, d = d, a, b, c
        if a[2] <= 0:
            return 0.
        e = cut(d, a)
        if b[2] <= 0:
            b, c, d = cut(a, b), e, e
        elif c[2] <= 0:
            c, d = cut(b, c), e
        else:
            d = cut(c, d)
    total = 0.
    exit_point = entry = (0., 0., 0.)
    for x, y in pairs([unit(transform(unit(p))) for p in (a, b, c, d, e)]):
        if x[2] > 0:
            if y[2] <= 0:
                exit_point = y = cut(x, y)
        elif y[2] > 0:
            entry = x = cut(x, y)
        else:
            continue
        total += edge(x, y)
    return min(1., abs(total + edge(exit_point, entry)))


def clip(points):
    out = []
    for p, q in pairs(points):
        if p[2] > 0:
            out.append(p)
        if (p[2] > 0) != (q[2] > 0):
            t = p[2]/(p[2]-q[2])
            out.append((p[0]+(q[0]-p[0])*t, p[1]+(q[1]-p[1])*t, 0.))
    return out


def reference(points, transform):
    clipped = clip([transform(p) for p in clip(points)])
    total = 0.
    for x, y in pairs(clipped):
        axis = cross(x, y)
        d = norm(axis)
        if d:
            total += axis[2]*atan2(d, dot(x, y))/d
    return min(1., abs(total)/(2*pi))


def verify():
    code = (Path(__file__).resolve().parents[2]/'shaders/lighting/rectangle.glsl').read_text()
    for c in ('.259258534', '.055792231', '.000706329511', '1.67365363', '.788654788', '.0924482388'):
        assert c in code, 'check the edge coefficients'
    error = max(abs(fit(i/100000)-acos(i/100000)/(2*pi*sqrt(1-(i/100000)**2))) for i in range(100000))
    assert error < 1.3e-9, error
    r = Random(25)
    vec = lambda: tuple(r.uniform(-1, 1) for _ in range(3))
    worst = 0.
    cases = set()
    for _ in range(12000):
        origin, u = vec(), unit(vec())
        v = unit(cross(u, vec()))
        w, h = 10**r.uniform(-2, 1), 10**r.uniform(-2, 1)
        points = [tuple(o+i*w*x+j*h*y for o, x, y in zip(origin, u, v))
                  for i, j in ((-1,-1), (1,-1), (1,1), (-1,1))]
        cases.add(sum((p[2] > 0) << i for i, p in enumerate(points)))
        a, sx, sy, skew = r.uniform(-1.56, 1.56), 10**r.uniform(-1, 1), 10**r.uniform(-1, 1), r.uniform(-1, 1)

        def transform(p):
            x, y, z = p
            u = sx*(cos(a)*x+sin(a)*z)
            return u, sy*y, -sin(a)*x+cos(a)*z+skew*u

        for op in (lambda p: p, transform):
            worst = max(worst, abs(fixed(points, op)-reference(points, op)))
    assert cases == set(range(16))-{5, 10}
    assert worst < 6e-9, worst
    print(f'edge {error:.3g}, 24000 projected integrals {worst:.3g}, {len(cases)} corner patterns')


if __name__ == '__main__':
    verify()
