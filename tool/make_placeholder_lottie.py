"""Writes simple placeholder Lottie animations to assets/lottie/ (run: python tool/make_placeholder_lottie.py).

They are small shape animations in the app's colours, so the app works before real animations are added.
Replace any file with a real Lottie JSON of the same name (see assets/README.md).
"""
import json
import os

GREEN = [0.118, 0.62, 0.416, 1]  # XColors.primary #1E9E6A
RED = [0.898, 0.224, 0.208, 1]
GREY = [0.62, 0.65, 0.64, 1]
WHITE = [1, 1, 1, 1]
EASE = {'i': {'x': [0.3, 0.3, 0.3], 'y': [1, 1, 1]}, 'o': {'x': [0.7, 0.7, 0.7], 'y': [0, 0, 0]}}


def static(v):
    return {'a': 0, 'k': v}


def animated(frames):
    """frames: list of (time, value)."""
    keys = []
    for i, (t, v) in enumerate(frames):
        k = {'t': t, 's': v}
        if i < len(frames) - 1:
            k.update(EASE)
        keys.append(k)
    return {'a': 1, 'k': keys}


def transform(position=(0, 0), scale=static([100, 100]), rotation=static(0)):
    return {'ty': 'tr', 'p': static(list(position)), 'a': static([0, 0]), 's': scale, 'r': rotation,
            'o': static(100)}


def ellipse(size, position=(0, 0)):
    return {'ty': 'el', 'p': static(list(position)), 's': static([size, size]), 'd': 1}


def rect(w, h, position=(0, 0), radius=0):
    return {'ty': 'rc', 'p': static(list(position)), 's': static([w, h]), 'r': static(radius), 'd': 1}


def path(points, closed=False):
    zeros = [[0, 0] for _ in points]
    return {'ty': 'sh', 'ks': static({'i': zeros, 'o': zeros, 'v': [list(p) for p in points], 'c': closed})}


def fill(color):
    return {'ty': 'fl', 'c': static(color), 'o': static(100), 'r': 1}


def stroke(color, width):
    return {'ty': 'st', 'c': static(color), 'o': static(100), 'w': static(width), 'lc': 2, 'lj': 2}


def group(items, tr=None):
    return {'ty': 'gr', 'it': items + [tr or transform()]}


def layer(name, shapes, scale=static([100, 100, 100]), rotation=static(0), frames=60):
    return {'ddd': 0, 'ind': 1, 'ty': 4, 'nm': name, 'sr': 1,
            'ks': {'o': static(100), 'r': rotation, 'p': static([100, 100, 0]), 'a': static([0, 0, 0]), 's': scale},
            'ao': 0, 'shapes': shapes, 'ip': 0, 'op': frames, 'st': 0, 'bm': 0}


def animation(name, layers, frames=60):
    return {'v': '5.7.4', 'fr': 30, 'ip': 0, 'op': frames, 'w': 200, 'h': 200, 'nm': name, 'ddd': 0,
            'assets': [], 'layers': layers}


pop_in = animated([(0, [0, 0, 100]), (18, [110, 110, 100]), (26, [100, 100, 100])])
pulse = animated([(0, [92, 92, 100]), (30, [104, 104, 100]), (60, [92, 92, 100])])

files = {
    'loading': animation('loading', [layer('dots', [
        group([ellipse(26, (0, -58)), fill(GREEN)]),
        group([ellipse(20, (50, 29)), fill(GREEN)]),
        group([ellipse(14, (-50, 29)), fill(GREEN)]),
    ], rotation=animated([(0, [0]), (60, [360])]))]),
    'success': animation('success', [layer('tick', [
        group([path([(-36, 2), (-10, 28), (40, -26)]), stroke(WHITE, 16)]),
        group([ellipse(160), fill(GREEN)]),
    ], scale=pop_in)], frames=40),
    'error': animation('error', [layer('cross', [
        group([path([(-30, -30), (30, 30)]), path([(30, -30), (-30, 30)]), stroke(WHITE, 16)]),
        group([ellipse(160), fill(RED)]),
    ], scale=pop_in)], frames=40),
    'empty': animation('empty', [layer('box', [
        group([rect(84, 60, (0, 14), 10), stroke(WHITE, 10)]),
        group([path([(-42, -6), (0, -34), (42, -6)]), stroke(WHITE, 10)]),
        group([ellipse(170), fill(GREY)]),
    ], scale=pop_in)], frames=40),
    'email_sent': animation('email_sent', [layer('envelope', [
        group([rect(96, 66, (0, 0), 8), stroke(WHITE, 9)]),
        group([path([(-46, -30), (0, 6), (46, -30)]), stroke(WHITE, 9)]),
        group([ellipse(170), fill(GREEN)]),
    ], scale=pulse)]),
    'onboarding': animation('onboarding', [layer('book', [
        group([path([(-50, -34), (-4, -24), (-4, 40), (-50, 30)], closed=True), fill(WHITE)]),
        group([path([(50, -34), (4, -24), (4, 40), (50, 30)], closed=True), fill(WHITE)]),
        group([ellipse(170), fill(GREEN)]),
    ], scale=pulse)]),
}

root = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets', 'lottie')
os.makedirs(root, exist_ok=True)
for name, data in files.items():
    with open(os.path.join(root, f'{name}.json'), 'w', encoding='utf-8') as f:
        json.dump(data, f, separators=(',', ':'))
print('wrote', ', '.join(f'{n}.json' for n in files))
