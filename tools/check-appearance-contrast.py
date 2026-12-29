#!/usr/bin/env python3
"""Check shared text colors on Ufuq's solid and representative tinted surfaces.

This is a palette regression check, not a substitute for inspecting rendered glass,
images, disabled controls, Dynamic Type and Increase Contrast on a simulator.
"""
import json
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / 'Ufuq/Shared/UfuqTheme.swift').read_text()
tokens = {
    name: {'light': int(light, 16), 'dark': int(dark, 16)}
    for name, light, dark in re.findall(
        r'static let (\w+) = adaptive\(light: 0x([0-9A-Fa-f]+), dark: 0x([0-9A-Fa-f]+)\)', source
    )
}


def rgb(value):
    return tuple(((value >> shift) & 255) / 255 for shift in (16, 8, 0))


def blend(front, back, alpha):
    return tuple(f * alpha + b * (1 - alpha) for f, b in zip(front, back))


def luminance(color):
    linear = [c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4 for c in color]
    return sum(c * w for c, w in zip(linear, (.2126, .7152, .0722)))


def contrast(a, b):
    hi, lo = sorted((luminance(a), luminance(b)), reverse=True)
    return (hi + .05) / (lo + .05)


failures = []
checks = []


def check(label, foreground, background):
    ratio = contrast(foreground, background)
    checks.append((ratio, label))
    if ratio < 4.5:
        failures.append(f'{label}: {ratio:.2f}:1 (requires 4.5:1)')


for appearance in ('light', 'dark'):
    color = {name: rgb(values[appearance]) for name, values in tokens.items()}
    surfaces = {
        'page': color['background'], 'card': color['surface'],
        'violet card': blend(color['accent'], color['surface'], .12),
        'secondary button': blend(color['action'], color['surface'], .15),
    }
    for name in ('ink', 'secondaryText', 'action', 'gold', 'success', 'info', 'destructive'):
        for surface, background in surfaces.items():
            check(f'{appearance}/{name}/{surface}', color[name], background)
    for name in ('managementPeriwinkle', 'managementSand', 'managementSage', 'managementRose'):
        for surface, background in surfaces.items():
            check(f'{appearance}/{name}/{surface} icon tile', color[name], blend(color[name], background, .12))
    for fill in ('action', 'gold', 'destructive'):
        check(f'{appearance}/onAction/{fill}', color['onAction'], color[fill])
    for asset in ('JourneyMuted', 'JourneyAccent'):
        data = json.loads((ROOT / f'Ufuq/Assets.xcassets/{asset}.colorset/Contents.json').read_text())
        variants = data['colors']
        entry = next((v for v in variants if any(a.get('value') == appearance for a in v.get('appearances', []))), variants[0])
        components = entry['color']['components']
        foreground = tuple(float(components[k]) for k in ('red', 'green', 'blue'))
        for surface, background in surfaces.items():
            check(f'{appearance}/{asset}/{surface}', foreground, background)

if failures:
    raise SystemExit('\n'.join(failures))
lowest, label = min(checks)
print(f'Passed {len(checks)} contrast checks; minimum {lowest:.2f}:1 ({label}).')
