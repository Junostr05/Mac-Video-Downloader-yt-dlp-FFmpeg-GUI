import json, math, os, sys
OUT = sys.argv[1]

def rounded(points, radius):
    """SVG path of a polygon with rounded corners."""
    d = []
    n = len(points)
    for i, p in enumerate(points):
        a, b = points[i - 1], points[(i + 1) % n]
        def toward(q):
            v = (q[0] - p[0], q[1] - p[1]); l = math.hypot(*v)
            ang = math.acos(max(-1, min(1, ((a[0]-p[0])*(b[0]-p[0]) + (a[1]-p[1])*(b[1]-p[1])) /
                  (math.hypot(a[0]-p[0], a[1]-p[1]) * math.hypot(b[0]-p[0], b[1]-p[1])))))
            t = radius / math.tan(ang / 2)
            return (p[0] + v[0] / l * t, p[1] + v[1] / l * t)
        s, e = toward(a), toward(b)
        d.append(f"{'M' if i == 0 else 'L'}{s[0]:.1f} {s[1]:.1f}A{radius} {radius} 0 0 {1 if cross(a,p,b)>0 else 0} {e[0]:.1f} {e[1]:.1f}")
    return "".join(d) + "Z"

def cross(a, p, b):
    return (p[0]-a[0])*(b[1]-p[1]) - (p[1]-a[1])*(b[0]-p[0])

def svg(path, color, rule="nonzero"):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
            f'<path fill="{color}" fill-rule="{rule}" d="{path}"/></svg>\n')

def p3(hexcolor):
    h = hexcolor.lstrip("#")
    return "srgb:" + ",".join(f"{int(h[i:i+2],16)/255:.5f}" for i in (0, 2, 4)) + ",1.00000"

def icon(name, top, bottom, layers, translucency, blend=None, fills=None):
    """layers: front to back, each its own group so the glass overlaps."""
    folder = os.path.join(OUT, name, "AppIcon.icon")
    os.makedirs(folder + "/Assets", exist_ok=True)
    groups = []
    for layer_name, content in layers:
        open(f"{folder}/Assets/{layer_name}.svg", "w").write(content)
        layer = {"glass": True, "image-name": layer_name + ".svg", "name": layer_name}
        if blend: layer["blend-mode"] = blend
        if fills:
            layer["fill-specializations"] = [{"value": "automatic"}] + [
                {"appearance": k, "value": {"solid": p3(v)}} for k, v in fills.items()]
        groups.append({"layers": [layer], "shadow": {"kind": "layer-color", "opacity": 0.45},
                       "specular": True, "translucency": {"enabled": True, "value": translucency}})
    json.dump({"fill": {"linear-gradient": [p3(top), p3(bottom)],
                        "orientation": {"start": {"x": 0.5, "y": 0}, "stop": {"x": 0.5, "y": 1}}},
               "groups": groups, "supported-platforms": {"squares": ["macOS"]}},
              open(folder + "/icon.json", "w"), indent=2)

# A: three-strip Technicolor. Three dye layers slightly out of register; where
# they overlap they mix, and all three together make the picture.
def down(cx, cy, size, r):
    pts = [(cx + size*math.cos(math.radians(a)), cy + size*math.sin(math.radians(a))) for a in (210, 330, 90)]
    return rounded(pts, r)
def spread(angle, d=104):
    return (512 + d*math.cos(math.radians(angle)), 486 + d*math.sin(math.radians(angle)))
icon("technicolor", "#FFF8EA", "#EFE0C4",
     [("magenta", svg(down(*spread(150), 344, 58), "#EC1E79")),
      ("cyan",    svg(down(*spread(30), 344, 58), "#00AFC9")),
      ("yellow",  svg(down(*spread(270), 344, 58), "#FFC400"))],
     0.75, blend="multiply")

# B: a length of film that runs downwards and ends in an arrowhead.
def box(x, y, w, h, r):
    return (f"M{x+r} {y}h{w-2*r}a{r} {r} 0 0 1 {r} {r}v{h-2*r}a{r} {r} 0 0 1 {-r} {r}"
            f"h{-(w-2*r)}a{r} {r} 0 0 1 {-r} {-r}v{-(h-2*r)}a{r} {r} 0 0 1 {r} {-r}Z")
film = rounded([(318, 112), (706, 112), (706, 560), (842, 560), (512, 912), (182, 560), (318, 560)], 34)
for row in range(4):
    y = 164 + row * 100
    film += box(350, y, 44, 58, 12) + box(630, y, 44, 58, 12)
film += box(426, 164, 172, 158, 26) + box(426, 364, 172, 158, 26)
icon("film", "#E4FB4E", "#B9DC14", [("film", svg(film, "#14160F", "evenodd"))], 0.15,
     fills={"dark": "#D7F23A", "tinted": "#FFFFFF"})

# C: a play triangle pointing down, folded from three strips of tape that weave
# over one another in a circle.
def strip(a, b, width, cap_a=True, cap_b=True):
    dx, dy = b[0]-a[0], b[1]-a[1]; l = math.hypot(dx, dy); nx, ny = -dy/l*width/2, dx/l*width/2
    r = width/2
    d = f"M{a[0]+nx:.1f} {a[1]+ny:.1f}L{b[0]+nx:.1f} {b[1]+ny:.1f}"
    d += f"A{r} {r} 0 0 0 {b[0]-nx:.1f} {b[1]-ny:.1f}" if cap_b else f"L{b[0]-nx:.1f} {b[1]-ny:.1f}"
    d += f"L{a[0]-nx:.1f} {a[1]-ny:.1f}"
    d += f"A{r} {r} 0 0 0 {a[0]+nx:.1f} {a[1]+ny:.1f}Z" if cap_a else "Z"
    return d
L, R, T = (246, 316), (778, 316), (512, 778)
icon("band", "#0F514F", "#031A1D",
     [("mint", svg(strip(L, R, 164), "#7FF7C6")),
      ("tangerine", svg(strip(R, T, 164), "#FF6F2C")),
      ("sand", svg(strip(T, L, 164), "#FFD97A"))],
     0.5)
