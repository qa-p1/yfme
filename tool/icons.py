"""Draws every system's icon from the shapes in assets/icon/icon.svg. Run again after changing the icon."""
import json, os, re
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TILE, BARS = '#0F0F11', '#E79BF5'
S = 4  # drawn four times larger, then made small, for smooth edges


def bars(d, size, color, scale=1.0, dx=0.0, dy=0.0):
    k = size / 1024 * scale
    ox, oy = size * (1 - scale) / 2 + dx * size, size * (1 - scale) / 2 + dy * size
    def r(x, y, w, h):
        d.rounded_rectangle([ox + x * k, oy + y * k, ox + (x + w) * k, oy + (y + h) * k], 76 * k, fill=color)
    r(204, 228, 616, 152); r(428, 436, 392, 152); r(428, 644, 392, 152)
    d.ellipse([ox + 204 * k, oy + 644 * k, ox + 356 * k, oy + 796 * k], fill=color)


def icon(size, radius=0.219, inset=0.0, tile=TILE, color=BARS, scale=1.0, opaque=False):
    n = size * S
    im = Image.new('RGBA', (n, n), TILE if opaque else (0, 0, 0, 0))
    d = ImageDraw.Draw(im)
    if tile and not opaque:
        i = n * inset
        d.rounded_rectangle([i, i, n - 1 - i, n - 1 - i], n * (1 - 2 * inset) * radius, fill=tile)
    bars(d, n, color, scale=scale * (1 - 2 * inset))
    im = im.resize((size, size), Image.LANCZOS)
    return im.convert('RGB') if opaque else im


def save(im, *path):
    p = os.path.join(HERE, *path)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    im.save(p)


def main():
    res = 'android/app/src/main/res'
    for name, k in (('mdpi', 1), ('hdpi', 1.5), ('xhdpi', 2), ('xxhdpi', 3), ('xxxhdpi', 4)):
        save(icon(int(48 * k)), res, f'mipmap-{name}', 'ic_launcher.png')
        n = int(24 * k)
        save(icon(n, tile=None, color='#FFFFFF', scale=1.5), res, f'drawable-{name}', 'ic_stat_yfme.png')
    for plat in ('ios', 'macos'):
        d = f'{plat}/Runner/Assets.xcassets/AppIcon.appiconset'
        for i in json.load(open(os.path.join(HERE, d, 'Contents.json')))['images']:
            if 'filename' not in i:
                continue
            px = round(float(i['size'].split('x')[0]) * int(i['scale'][0]))
            save(icon(px, opaque=True) if plat == 'ios' else icon(px, inset=0.098), d, i['filename'])
    p = os.path.join(HERE, 'windows/runner/resources/app_icon.ico')
    icon(256).save(p, sizes=[(s, s) for s in (16, 20, 24, 32, 40, 48, 64, 128, 256)])
    save(icon(512), 'linux/packaging/yfme.png')
    save(icon(64, tile=None, color='#9C2BB0', scale=1.45), 'assets/icon/tray.png')
    save(icon(64, tile=None, color='#000000', scale=1.45), 'assets/icon/tray_template.png')
    icon(64, tile=None, color='#9C2BB0', scale=1.45).save(os.path.join(HERE, 'assets/icon/tray.ico'), sizes=[(16, 16), (24, 24), (32, 32), (48, 48)])


if __name__ == '__main__':
    main()
