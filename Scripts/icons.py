"""Turns Mochy's Android drawings into assets for the app. Needs the clone in reference/ and Pillow.

python Scripts/icons.py          converts every icon and picture the Swift code names, and draws the app icons
Icons are named Ic("name") or icon: "name" in Swift, pictures Image("mochy/name").
"""
import glob, json, os, re, shutil, sys
import xml.etree.ElementTree as ET

RES = 'reference/Mochy-Music/app/src/main/res/'
OUT = 'App/Resources/Assets.xcassets/'
A = '{http://schemas.android.com/apk/res/android}'


def color(value):
    """Icons are tinted in Swift, so only whether something is painted counts."""
    if not value or value.lower() in ('#00000000', '@android:color/transparent'): return 'none'
    return '#000'


def shape(node):
    out = ''
    for child in node:
        if child.tag == 'group':
            g = lambda k, d=0.0: float(child.get(A + k, d))
            px, py = g('pivotX'), g('pivotY')
            move = f'translate({g("translateX") + px} {g("translateY") + py}) rotate({g("rotation")}) scale({g("scaleX", 1)} {g("scaleY", 1)}) translate({-px} {-py})'
            out += f'<g transform="{move}">{shape(child)}</g>'
        elif child.tag == 'path':
            stroke = color(child.get(A + 'strokeColor'))
            fill = color(child.get(A + 'fillColor'))
            if any('gradient' in inner.tag for inner in child.iter()): fill = '#000'
            extra = ''
            if stroke != 'none':
                extra = (f' stroke="{stroke}" stroke-width="{child.get(A + "strokeWidth", "1")}" stroke-linecap="{child.get(A + "strokeLineCap", "butt")}"'
                         f' stroke-linejoin="{child.get(A + "strokeLineJoin", "miter")}"')
            for key, name in (('fillAlpha', 'fill-opacity'), ('strokeAlpha', 'stroke-opacity')):
                if child.get(A + key): extra += f' {name}="{child.get(A + key)}"'
            rule = ' fill-rule="evenodd"' if child.get(A + 'fillType') == 'evenOdd' else ''
            out += f'<path d="{child.get(A + "pathData")}" fill="{fill}"{rule}{extra}/>'
    return out


def imageset(folder, name, file, properties):
    path = f'{OUT}{folder}/{name}.imageset/'
    os.makedirs(path, exist_ok=True)
    with open(path + 'Contents.json', 'w', newline='\n') as f:
        json.dump({'images': [{'filename': file, 'idiom': 'universal'}], 'info': {'author': 'xcode', 'version': 1}, 'properties': properties}, f, indent=2)
    return path + file


def group(folder):
    shutil.rmtree(OUT + folder, ignore_errors=True)
    os.makedirs(OUT + folder)
    with open(f'{OUT}{folder}/Contents.json', 'w', newline='\n') as f:
        json.dump({'info': {'author': 'xcode', 'version': 1}, 'properties': {'provides-namespace': True}}, f, indent=2)


# The launcher icons: utils/AppIcons.kt, values/colors and drawable/ic_launcher_*.xml. iPhone has no transparent icons.
COLORS = {'Red': 'E5484D', 'Orange': 'F76B15', 'Yellow': 'FFC53D', 'Green': '46A758', 'Teal': '12A594', 'Sky': '68DDFD', 'Blue': '0090FF', 'Indigo': '3E63DD',
          'Purple': '8E4EC6', 'Pink': 'E93D82', 'Graphite': '2E3135', 'Cream': 'F1E7D0'}
PALE = {'White', 'Yellow', 'Sky', 'Cream'}


def curve(points, steps=24):
    """A cubic as short lines."""
    a, b, c, d = points
    for i in range(1, steps + 1):
        t = i / steps; u = 1 - t
        yield tuple(u**3 * a[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t**3 * d[k] for k in (0, 1))


def app_icons():
    from PIL import Image, ImageDraw
    size, big = 1024, 3072
    # Android shows the middle 72 of the 108 units, which are 292 in the drawing.
    scale = big / (292 * 72 / 108); off = 28.5 - 292 * 18 / 108
    at = lambda p: ((p[0] + off) * scale, (p[1] + off) * scale)
    body = [(163.5, 96.3493)]
    for part in ([(163.5, 96.3493), (180.167, 105.972), (180.167, 130.028), (163.5, 139.651)], [(108, 171.694), (91.3333, 181.316), (70.5, 169.288), (70.5, 150.043)],
                 [(70.5, 85.9569), (70.5, 66.7119), (91.3333, 54.6838), (108, 64.3063)]):
        body += [part[0], *curve(part)]
    body.append(body[0])
    arrow = [(97, 112), (108.5, 98), (120, 112)]
    tail = [(110.325, 125), *curve([(110.325, 125), (111.871, 133.439), (121.868, 148.704), (142.944, 149.92)])]
    anime = Image.open(RES + 'drawable-nodpi/ic_launcher_anime.webp').convert('RGBA')
    side = round(anime.width * 72 / 108); edge = (anime.width - side) // 2
    anime = anime.crop((edge, edge, edge + side, edge + side)).resize((size, size), Image.LANCZOS)

    def draw(name, back, family):
        color = tuple(int(back[i:i + 2], 16) for i in (0, 2, 4))
        if family == 'Anime':
            image = Image.new('RGBA', (size, size), color + (255,)); image.alpha_composite(anime)
        else:
            image = Image.new('RGB', (big, big), color); pen = ImageDraw.Draw(image)
            ink = '#212121' if family == 'Mark' or name[7:] in PALE else '#FFFFFF'
            if family == 'Mark': pen.polygon([at(p) for p in body], fill='#FFFFFF')
            for line, width in ((body, 19), (arrow, 11), (tail, 11)):
                line = [at(p) for p in line]; r = width * scale / 2
                pen.line(line, fill=ink, width=round(width * scale))
                for x, y in line: pen.ellipse((x - r, y - r, x + r, y + r), fill=ink)
            image = image.resize((size, size), Image.LANCZOS)
        folder = f'{OUT}AppIcons/{name}.appiconset/'
        os.makedirs(folder, exist_ok=True)
        image.convert('RGB').quantize(128 if family == 'Anime' else 32).save(folder + 'icon.png', optimize=True)
        with open(folder + 'Contents.json', 'w', newline='\n') as f:
            json.dump({'images': [{'filename': 'icon.png', 'idiom': 'universal', 'platform': 'ios', 'size': '1024x1024'}], 'info': {'author': 'xcode', 'version': 1}}, f, indent=2)
        small = image.convert('RGB').resize((200, 200), Image.LANCZOS)
        small.save(imageset('mochy', 'icon' + name, 'icon.png', {}), optimize=True)

    shutil.rmtree(OUT + 'AppIcons', ignore_errors=True)
    for family in ('Mark', 'Outline', 'Anime'):
        for name, back in {'White': 'D9D9D9', 'Black': '000000', 'Material': '4E7D55', **COLORS}.items(): draw(family + name, back, family)
    draw('OutlineDefault', '1A1A1A', 'Outline')
    draw('MarkDefault', '1A1A1A', 'Mark')
    # The one the app starts with has a name of its own.
    shutil.move(OUT + 'AppIcons/MarkDefault.appiconset/icon.png', OUT + 'AppIcon.appiconset/icon.png')
    shutil.rmtree(OUT + 'AppIcons/MarkDefault.appiconset')


def main():
    swift = '\n'.join(open(f, encoding='utf-8').read() for f in glob.glob('App/**/*.swift', recursive=True))
    words = set(re.findall(r'"([a-z0-9_]+)"', swift))
    pictures = set(re.findall(r'"mochy/([a-z0-9_]+)"', swift)) - {'icon'}  # "icon" starts the app icons' names
    group('ic'); group('mochy')
    count = 0
    for file in sorted(glob.glob(RES + 'drawable/*.xml')):
        name = os.path.basename(file)[:-4]
        if name not in words: continue
        root = ET.parse(file).getroot()
        if root.tag != 'vector': continue
        w, h = root.get(A + 'viewportWidth'), root.get(A + 'viewportHeight')
        target = imageset('ic', name, name + '.svg', {'preserves-vector-representation': True, 'template-rendering-intent': 'template'})
        with open(target, 'w', newline='\n') as f:
            f.write(f'<svg xmlns="http://www.w3.org/2000/svg" width="{w}" height="{h}" viewBox="0 0 {w} {h}">{shape(root)}</svg>\n')
        count += 1
    from PIL import Image
    for name in sorted(pictures):
        found = glob.glob(RES + f'drawable*/{name}.*')
        if not found: sys.exit('No picture named ' + name)
        Image.open(found[0]).save(imageset('mochy', name, name + '.png', {}), optimize=True)
    app_icons()
    print(count, 'icons,', len(pictures), 'pictures')
    missing = [n for n in re.findall(r'Ic\("([a-z0-9_]+)"', swift) if not os.path.isdir(f'{OUT}ic/{n}.imageset')]
    if missing: sys.exit('No icon named ' + ', '.join(sorted(set(missing))))


if __name__ == '__main__': main()
