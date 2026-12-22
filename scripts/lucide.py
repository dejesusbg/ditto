#!/usr/bin/env python3
"""Turn design/lucide/*.svg into Sources/DittoApp/LucideData.swift, so icons are shapes the app can
draw and animate. Every curve becomes absolute M/L/C/Z. To add an icon: put its SVG in design/lucide
(from lucide.dev) and run this."""
import math, re
from pathlib import Path
import xml.etree.ElementTree as ET

root = Path(__file__).resolve().parent.parent

def arc(x1, y1, rx, ry, phi, large, sweep, x2, y2):
    """An SVG arc as cubic curves (SVG spec, appendix B.2.4)."""
    if (x1, y1) == (x2, y2): return []
    phi = math.radians(phi); c, s = math.cos(phi), math.sin(phi)
    dx, dy = (x1 - x2) / 2, (y1 - y2) / 2
    xp, yp = c * dx + s * dy, -s * dx + c * dy
    k = xp * xp / (rx * rx) + yp * yp / (ry * ry)
    if k > 1: rx, ry = rx * math.sqrt(k), ry * math.sqrt(k)
    top = max(0, rx*rx*ry*ry - rx*rx*yp*yp - ry*ry*xp*xp)
    f = math.sqrt(top / (rx*rx*yp*yp + ry*ry*xp*xp)) * (-1 if large == sweep else 1)
    cxp, cyp = f * rx * yp / ry, -f * ry * xp / rx
    cx, cy = c * cxp - s * cyp + (x1 + x2) / 2, s * cxp + c * cyp + (y1 + y2) / 2
    a = math.atan2((yp - cyp) / ry, (xp - cxp) / rx)
    d = math.atan2((-yp - cyp) / ry, (-xp - cxp) / rx) - a
    if sweep and d < 0: d += 2 * math.pi
    if not sweep and d > 0: d -= 2 * math.pi
    n = max(1, math.ceil(abs(d) / (math.pi / 2) - 1e-9)); step = d / n; t = 4 / 3 * math.tan(step / 4)
    out = []
    def at(ux, uy): return c * rx * ux - s * ry * uy + cx, s * rx * ux + c * ry * uy + cy
    for i in range(n):
        a0, a1 = a + i * step, a + (i + 1) * step
        out.append(("C", *at(math.cos(a0) - t * math.sin(a0), math.sin(a0) + t * math.cos(a0)),
                    *at(math.cos(a1) + t * math.sin(a1), math.sin(a1) - t * math.cos(a1)), *at(math.cos(a1), math.sin(a1))))
    return out

SIZES = dict(M=2, L=2, H=1, V=1, C=6, S=4, Q=4, A=7, Z=0)

def path(d):
    tokens = re.findall(r"[A-Za-z]|-?(?:\d+\.\d*|\.\d+|\d+)(?:e-?\d+)?", d)
    # Arc flags can be glued to the next number ("0 01.5"), so read them one character at a time.
    out, x, y, sx, sy, i, op = [], 0.0, 0.0, 0.0, 0.0, 0, None
    while i < len(tokens):
        if tokens[i].isalpha(): op = tokens[i]; i += 1
        up, rel = op.upper(), op.islower()
        args = []
        while len(args) < SIZES[up]:
            tok = tokens[i]
            if up == "A" and len(args) in (3, 4) and len(tok) > 1: args.append(float(tok[0])); tokens[i] = tok[1:]; continue
            args.append(float(tok)); i += 1
        ox, oy = (x, y) if rel else (0, 0)
        if up == "Z": out.append(("Z",)); x, y = sx, sy; continue
        if up == "H": x = args[0] + ox; out.append(("L", x, y))
        elif up == "V": y = args[0] + oy; out.append(("L", x, y))
        elif up in "ML":
            x, y = args[0] + ox, args[1] + oy; out.append((up, x, y))
            if up == "M": sx, sy = x, y; op = "l" if rel else "L"
        elif up == "C":
            p = [v + (ox if k % 2 == 0 else oy) for k, v in enumerate(args)]; out.append(("C", *p)); x, y = p[4], p[5]
        elif up == "A":
            ex, ey = args[5] + ox, args[6] + oy; out += arc(x, y, args[0], args[1], args[2], args[3], args[4], ex, ey); x, y = ex, ey
        else: raise ValueError(f"unsupported {op}")
    return out

def circle(cx, cy, r): return [("M", cx + r, cy)] + arc(cx + r, cy, r, r, 0, 0, 1, cx - r, cy) + arc(cx - r, cy, r, r, 0, 0, 1, cx + r, cy)

def shape(e):
    tag = e.tag.split("}")[-1]; g = lambda k, v=0: float(e.get(k, v))
    if tag == "path": return path(e.get("d"))
    if tag == "circle": return circle(g("cx"), g("cy"), g("r"))
    if tag == "line": return [("M", g("x1"), g("y1")), ("L", g("x2"), g("y2"))]
    if tag == "rect":
        x, y, w, h = g("x"), g("y"), g("width"), g("height"); r = g("rx", e.get("ry", 0))
        return path(f"M{x+r} {y}H{x+w-r}A{r} {r} 0 0 1 {x+w} {y+r}V{y+h-r}A{r} {r} 0 0 1 {x+w-r} {y+h}H{x+r}A{r} {r} 0 0 1 {x} {y+h-r}V{y+r}A{r} {r} 0 0 1 {x+r} {y}Z")
    raise ValueError(tag)

num = lambda v: f"{v:.3f}".rstrip("0").rstrip(".")
lines = []
for f in sorted((root / "design/lucide").glob("*.svg")):
    name = re.sub(r"-(\w)", lambda m: m[1].upper(), f.stem)
    parts = [" ".join([p[0]] + [num(v) for v in p[1:]]) for e in ET.parse(f).getroot() for p in shape(e)]
    lines.append(f'        .{name}: "{" ".join(parts)}",')
cases = ", ".join(l.split(":")[0].strip().lstrip(".") for l in lines)
(root / "Sources/DittoApp/LucideData.swift").write_text(f"""// Made by scripts/lucide.py from design/lucide. Icons by Lucide (lucide.dev), ISC license.

enum LucideName: CaseIterable {{
    case {cases}
}}

extension LucideName {{
    static let data: [LucideName: String] = [
""" + "\n".join(lines) + "\n    ]\n}\n")
print(cases)
