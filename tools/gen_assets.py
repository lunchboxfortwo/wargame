"""Generate Wargame's procedural model pack with Blender 4.x.

    blender -b --factory-startup -t 8 --python-exit-code 1 --python tools/gen_assets.py
    # Add -- --output-dir /path/to/models --preview-dir /path/to/renders for previews.

The preview option renders the two contact sheets in Blender. No image files,
fonts, plug-ins or other external assets are needed to build the meshes.
Previews use Cycles and Pillow 10.1+ in Blender's Python environment.
"""

import argparse
import json
import math
import random
import struct
import sys
import tempfile
import zlib
from pathlib import Path

import bpy
from mathutils import Vector

TAU = math.tau
FACTION = "FactionColor"
SURFACE = "ModelColor"
SWATCH = "WargamePalette"
SWATCH_SIZE = 8
PALETTE = {
    FACTION: "ffffff", "Limestone": "ead9b5", "Plaster": "f9e8c6",
    "Ashlar": "849398", "Granite": "69787a", "StoneLight": "a6aeaa",
    "Mortar": "4d6166", "Basalt": "3c5157",
    "Oak": "815537", "Timber": "513627", "CutWood": "bd8d56",
    "Slate": "344b62", "SlateLight": "526e80", "Terracotta": "aa5138",
    "TileLight": "c97650", "Lacquer": "943936", "Vermilion": "d9583d",
    "Bronze": "c4863b", "Gold": "f4bc54", "Patina": "3d9790",
    "PatinaLight": "71b7a2", "Steel": "a7bdcb", "Iron": "536675",
    "Shadow": "263039", "Skin": "d89564", "Leather": "80533c",
    "Linen": "f3e3c3", "Cloth": "5f7169", "Fur": "af8e6d",
    "Grass": "79984f", "GrassLight": "a0b864", "Earth": "76513b",
    "Sand": "cead72", "Wheat": "e2a43d", "WheatLight": "ffcf64",
    "Pine": "2e6b50", "PineLight": "539363", "OakLeaf": "718e38",
    "OakLight": "9caf4d", "Cherry": "d77191", "CherryLight": "ffb0bb",
    "Water": "469a9e", "WaterLight": "76bab7", "Parchment": "f0dfaf",
}
SWATCHES = {name: i for i, name in enumerate(name for name in PALETTE if name != FACTION)}
TEAM_COLORS = {"Red": "#D54648", "Blue": "#3978D0", "Gold": "#E7AD3E",
               "Emerald": "#23966C"}
CIVS = {
    "teutons": ("Teutons", "Red", "Ashlar & slate"),
    "vikings": ("Vikings", "Blue", "Timber & canvas"),
    "ottomans": ("Turks / Ottomans", "Gold", "Limestone & copper"),
    "japanese": ("Japanese", "Emerald", "Plaster & lacquer"),
}
MATERIALS = {}


def linear_color(hex_color):
    rgb = [int(hex_color.lstrip("#")[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    return tuple(c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4
                 for c in rgb) + (1.0,)


def palette_image():
    # A tiny procedural palette keeps the two surfaces compatible with Godot's
    # glTF importer, including versions that skip first-surface vertex colors.
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data)))

    colors = [bytes.fromhex(PALETTE[name]) for name in SWATCHES]
    colors.extend([b"\xff\xff\xff"] * (SWATCH_SIZE ** 2 - len(colors)))
    rows = [b"\x00" + b"".join(colors[y:y + SWATCH_SIZE])
            for y in range(0, len(colors), SWATCH_SIZE)]
    data = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", SWATCH_SIZE, SWATCH_SIZE, 8, 2, 0, 0, 0))
            + chunk(b"sRGB", b"\x00") + chunk(b"IDAT", zlib.compress(b"".join(rows), 9))
            + chunk(b"IEND", b""))
    with tempfile.TemporaryDirectory() as folder:
        source = Path(folder) / f"{SWATCH}.png"
        source.write_bytes(data)
        image = bpy.data.images.load(str(source))
        image.pack()
        image.filepath = "//" + source.name
    return image


def material(name):
    if name not in MATERIALS:
        mat = bpy.data.materials.new(name)
        mat.use_nodes = True
        color = linear_color(PALETTE.get(name, "ffffff"))
        mat.diffuse_color = color
        bsdf = mat.node_tree.nodes.get("Principled BSDF")
        bsdf.inputs["Base Color"].default_value = color
        bsdf.inputs["Roughness"].default_value = .82
        if name == SURFACE:
            swatch = mat.node_tree.nodes.new("ShaderNodeTexImage")
            swatch.image = palette_image()
            swatch.interpolation = "Closest"
            swatch.extension = "EXTEND"
            mat.node_tree.links.new(swatch.outputs["Color"], bsdf.inputs["Base Color"])
        MATERIALS[name] = mat
    return MATERIALS[name]


class Model:
    def __init__(self):
        self.vertices = []
        self.faces = []
        self.colors = []
        self.children = []
        self.sockets = {}

    def add(self, vertices, faces, color):
        offset = len(self.vertices)
        self.vertices.extend(vertices)
        self.faces.extend(tuple(offset + index for index in face) for face in faces)
        self.colors.extend([color] * len(faces))

    def box(self, center, size, color, turn=0):
        x, y, z = center
        a, b, c = (v / 2 for v in size)
        cos, sin = math.cos(turn), math.sin(turn)
        vertices = [(x + dx * cos - dy * sin, y + dx * sin + dy * cos, z + dz)
                    for dz in (-c, c) for dx, dy in ((-a, -b), (a, -b), (a, b), (-a, b))]
        self.add(vertices, [(3, 2, 1, 0), (4, 5, 6, 7), (0, 1, 5, 4),
                            (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)], color)

    def rings(self, rings, color, caps=True):
        """Join equal-sized counterclockwise loops along their outward axis."""
        n = len(rings[0])
        faces = [(k * n + i, k * n + (i + 1) % n, (k + 1) * n + (i + 1) % n,
                  (k + 1) * n + i) for k in range(len(rings) - 1) for i in range(n)]
        if caps:
            faces.extend([tuple(reversed(range(n))),
                          tuple(range((len(rings) - 1) * n, len(rings) * n))])
        self.add([point for ring in rings for point in ring], faces, color)

    def beam(self, start, end, r0, color, sides=6, r1=None, caps=True):
        a, b = Vector(start), Vector(end)
        axis = (b - a).normalized()
        ref = Vector((0, 0, 1)) if abs(axis.z) < .95 else Vector((0, 1, 0))
        u = ref.cross(axis).normalized()
        v = axis.cross(u)
        rings = [[tuple(pos + radius * (u * math.cos(i * TAU / sides)
                                         + v * math.sin(i * TAU / sides)))
                  for i in range(sides)] for pos, radius in ((a, r0), (b, r0 if r1 is None else r1))]
        self.rings(rings, color, caps)

    def lathe(self, center, profile, color, sides=10, phase=0, stretch=1, caps=True):
        """Profile pairs give local height and radius, from bottom to top."""
        x, y, z = center
        self.rings([[(x + r * math.cos(phase + i * TAU / sides),
                      y + r * stretch * math.sin(phase + i * TAU / sides), z + h)
                     for i in range(sides)] for h, r in profile], color, caps)

    def loft(self, center, profile, color, bevel=.12, caps=True):
        """Stack chamfered rectangles defined by height, width and depth."""
        x, y, z = center
        rings = []
        for h, w, d in profile:
            a, b = w / 2, d / 2
            k = min(w, d) * bevel
            outline = [(-a + k, -b), (a - k, -b), (a, -b + k), (a, b - k),
                       (a - k, b), (-a + k, b), (-a, b - k), (-a, -b + k)]
            rings.append([(x + px, y + py, z + h) for px, py in outline])
        self.rings(rings, color, caps)

    def along_y(self, start_y, end_y, outline_xz, color):
        """Extrude a counterclockwise X/Z polygon from back to front."""
        self.rings([[(x, y, z) for x, z in outline_xz] for y in (end_y, start_y)], color)

    def gem(self, center, size, color, rings=1, phase=0):
        x, y, z = center
        w, d, h = size
        profile = ([(-.5, .11), (-.18, .48), (.31, .29), (.5, .08)] if rings == 2
                   else [(-.5, .12), (0, .5), (.5, .12)])
        self.lathe((x, y, z), [(k * h, r * w) for k, r in profile], color, 5,
                   phase=phase, stretch=d / w)

    def mesh_object(self, name):
        mesh = bpy.data.meshes.new(name)
        mesh.from_pydata(self.vertices, [], self.faces)
        mesh.update()
        # Static colors share a single surface. Keep team paint separate so an
        # instance can tint it without splitting the neutral geometry by color.
        mesh.materials.append(material(SURFACE))
        if FACTION in self.colors:
            mesh.materials.append(material(FACTION))
        palette_uv = mesh.uv_layers.new(name="Palette")
        for face, color in zip(mesh.polygons, self.colors):
            face.material_index = int(color == FACTION)
            face.use_smooth = False
            swatch = SWATCHES.get(color, 0)
            row, col = divmod(swatch, SWATCH_SIZE)
            uv = ((col + .5) / SWATCH_SIZE, 1 - (row + .5) / SWATCH_SIZE)
            for corner in face.loop_indices:
                palette_uv.data[corner].uv = uv
        obj = bpy.data.objects.new(name, mesh)
        bpy.context.scene.collection.objects.link(obj)
        return obj

    def spawn(self, name):
        obj = self.mesh_object(name)
        for child_name, model, pivot in self.children:
            child = model.spawn(child_name)
            child.parent = obj
            child.location = pivot
            for vertex in child.data.vertices:
                vertex.co -= Vector(pivot)
        for socket, point in self.sockets.items():
            marker = bpy.data.objects.new(socket, None)
            bpy.context.scene.collection.objects.link(marker)
            marker.parent = obj
            marker.location = point
        return obj

    def faction_sign(self, x, y, z, w=.48, h=.65, symbol=None):
        self.along_y(y - .025, y + .018,
                     [(x - w / 2, z - h / 3), (x, z - h / 2), (x + w / 2, z - h / 3),
                      (x + w / 2, z + h / 2), (x - w / 2, z + h / 2)], FACTION)
        self.box((x, y - .01, z + h / 2), (w * 1.17, .055, .06), "Bronze")
        if symbol == "cross":
            self.box((x, y - .034, z + .01), (.074, .018, h * .66), "Linen")
            self.box((x, y - .034, z + .035), (w * .57, .018, .074), "Linen")
        if symbol == "crescent":
            arc(self, (x + .029, y - .038, z + .025), w * .27, w * .172,
                math.radians(62), math.radians(298), 8, "Linen", .012)


def arc(m, center, outer, inner, start, end, steps, color, depth=.02):
    x, y, z = center
    loops = []
    for i in range(steps + 1):
        angle = start + (end - start) * i / steps
        c, sn = math.cos(angle), math.sin(angle)
        loops.append([(x + r * c, y + offset, z + r * sn)
                      for r, offset in ((inner, -depth / 2), (outer, -depth / 2),
                                        (outer, depth / 2), (inner, depth / 2))])
    m.rings(loops, color)


def door(m, x, y, z, width, height, timber="Timber"):
    m.box((x, y, z + height / 2), (width, .1, height), "Shadow")
    for side in (-1, 1):
        m.box((x + side * width / 2, y - .035, z + height / 2),
              (.11, .15, height), timber)
    m.box((x, y - .035, z + height), (width + .2, .16, .14), timber)


def roof(m, x, y, z, w, d, peak, color="Slate", trim="SlateLight"):
    # The low outer break gives these roofs a thick exposed eave.
    a, b = w / 2, d / 2
    outline = [(x - a, z), (x + a, z), (x + a, z + .10), (x + a * .48, z + peak * .63),
               (x, z + peak), (x - a * .48, z + peak * .63), (x - a, z + .10)]
    m.along_y(y - b, y + b, outline, color)
    m.beam((x, y - b - .05, z + peak), (x, y + b + .05, z + peak), .065, trim, 4)
    for sign in (-1, 1):
        a0 = (x + sign * a, y - b - .025, z + .075)
        a1 = (x + sign * a * .48, y - b - .025, z + peak * .63)
        a2 = (x, y - b - .025, z + peak)
        m.beam(a0, a1, .055, trim, 4)
        m.beam(a1, a2, .055, trim, 4)
        m.box((x + sign * a, y, z + .02), (.10, d + .06, .10), trim)


def stone_foundation(m, x, y, z, w, d, h):
    m.loft((x, y, z), [(0, w, d), (h * .74, w * .98, d * .98),
                       (h, w * .92, d * .92)], "Granite", .09)


def half_timber(m, x, y, z, w, d, h, walls="Plaster"):
    m.box((x, y, z + h / 2), (w, d, h), walls)
    for sx in (-1, 1):
        for sy in (-1, 1):
            m.box((x + sx * w / 2, y + sy * d / 2, z + h / 2), (.13, .13, h), "Timber")
    for level in (z + .08, z + h - .07):
        m.box((x, y - d / 2, level), (w, .12, .11), "Timber")
        m.box((x + w / 2, y, level), (.12, d, .11), "Timber")
    for a, b in ((-1, 0), (0, 1)):
        m.beam((x + a * w * .46, y - d / 2 - .025, z + .13),
               (x + b * w * .46, y - d / 2 - .025, z + h - .13), .044, "Oak", 4)
    m.beam((x + w / 2 + .023, y - d * .46, z + .12),
           (x + w / 2 + .023, y + d * .46, z + h - .12), .046, "Oak", 4)


def window(m, x, y, z, w=.30, h=.37):
    m.box((x, y, z), (w, .046, h), "Shadow")
    m.box((x, y - .035, z - h / 2), (w + .13, .11, .07), "CutWood")
    m.box((x, y - .032, z), (.035, .04, h), "Oak")


def barrel(m, x, y, z, radius=.16):
    m.lathe((x, y, z), [(0, radius * .82), (radius, radius), (radius * 2, radius * .82)],
            "CutWood", 7)
    for h in (.35, 1.63):
        m.lathe((x, y, z), [(radius * h, radius * .94), (radius * (h + .15), radius * .94)],
                "Iron", 7, caps=False)


def cliff(m):
    for x, y, z, w, d, h in [(0, .23, 0, 2.75, 1.96, 1.11),
                              (-.7, -.52, 0, 1.33, 1.03, .60),
                              (.81, -.46, 0, 1.12, .9, .46),
                              (-.1, .38, 1.1, 1.85, 1.31, .44)]:
        m.loft((x, y, z), [(0, w * .91, d), (h * .57, w, d), (h, w * .83, d * .84)],
               "Granite" if z else "Ashlar", .19)
        m.loft((x, y, z + h - .02), [(0, w * .835, d * .848),
                                      (.075, w * .80, d * .81)], "Grass", .19)
    m.gem((.8, -.87, .18), (.55, .47, .36), "StoneLight")
    m.gem((-.23, -.87, .14), (.46, .35, .28), "Mortar")


def tree(m, species):
    m.beam((0, 0, 0), (.035, .05, 1.58), .17, "Timber", 6, .085)
    for i in range(3):
        theta = TAU * i / 3 + .3
        end = (.37 * math.cos(theta), .37 * math.sin(theta), .03)
        m.beam((0, 0, .23), end, .10, "Oak", 4, .036)
    if species == "pine":
        for i, (z, r) in enumerate(((.66, .83), (1.15, .67), (1.64, .49))):
            m.lathe((.025 * i, .025, z), [(0, r * .85), (.18, r), (.94, .025)],
                    "Pine" if i == 0 else "PineLight", 7, phase=.18 * i)
        return
    dark, light = ("OakLeaf", "OakLight") if species == "oak" else ("Cherry", "CherryLight")
    masses = [(-.46, -.11, 1.55, .89), (.46, -.03, 1.63, 1.01),
              (.17, .53, 1.72, .95), (.04, -.34, 1.92, .98), (-.24, .19, 2.16, 1.08)]
    if species == "cherry":
        masses = [(x * 1.28, y * 1.12, z * .84, size * 1.11) for x, y, z, size in masses]
    for i, (x, y, z, size) in enumerate(masses):
        m.beam((.02, 0, .88 + i * .085), (x, y, z), .09, "Oak", 5, .05)
        m.gem((x, y, z), (size * 1.24, size, size * .99), light if i > 1 else dark, 2, i * .68)


def ore(m, gold):
    m.loft((0, 0, 0), [(0, 1.82, 1.42), (.17, 1.95, 1.45),
                       (.42, 1.39, 1.02)], "Basalt", .23)
    color, glint = ("Bronze", "Gold") if gold else ("Iron", "Steel")
    for i, (x, y, h, w) in enumerate([(-.44, -.2, .73, .63), (.28, -.34, .49, .54),
                                       (.15, .18, .94, .72), (.64, .12, .47, .45),
                                       (-.6, .37, .39, .44), (-.79, -.42, .24, .37)]):
        m.gem((x, y, .13 + h / 2), (w, w * .88, h), color, 2, i * .57)
        m.gem((x + .11, y - .08, .09 + h * .78), (w * .6, w * .57, h * .54),
              glint, 1, i * .39)


def wheat_farm(m):
    rng = random.Random(812)
    m.loft((0, 0, 0), [(0, 3.08, 2.76), (.17, 3.16, 2.83), (.24, 2.97, 2.63)], "Earth")
    for row in range(5):
        x = (row - 2) * .56
        m.box((x, 0, .24), (.39, 2.42, .063), "Sand")
        for k in range(6):
            y = (k - 2.5) * .39 + rng.uniform(-.04, .04)
            dx = x + rng.uniform(-.08, .08)
            h = rng.uniform(.28, .47)
            m.beam((dx, y, .21), (dx + .07, y + .04, h + .08), .043,
                   "Wheat" if k % 2 else "WheatLight", 4, .071)
            m.beam((dx + .07, y + .04, h + .035), (dx + .12, y + .055, h + .22),
                   .086, "WheatLight", 4, .014)
    for x in (-1.5, 1.5):
        for y in (-1.34, 1.34):
            m.box((x, y, .3), (.13, .13, .6), "Timber")
    for x in (-1.5, 1.5):
        m.box((x, 0, .31), (.10, 2.70, .10), "CutWood")
    m.faction_sign(1.22, -1.35, .47, .34, .30)


def buildings(m, kind):
    if kind == "shipyard":
        shipyard(m)
        return
    specs = {
        "house": (1.87, 1.53, 1.05, .86, "Terracotta", "TileLight"),
        "barracks": (2.50, 1.85, 1.30, .95, "Slate", "SlateLight"),
        "shooting_range": (2.6, 1.24, .99, .70, "Slate", "SlateLight"),
        "stable": (2.88, 1.93, 1.07, .9, "Terracotta", "TileLight"),
        "siege_workshop": (2.53, 2.08, 1.49, .66, "Slate", "SlateLight"),
        "market": (2.56, 1.66, .98, .61, "Terracotta", "TileLight"),
        "storage": (2.1, 1.88, .91, .72, "Slate", "SlateLight"),
    }
    w, d, h, rise, cover, trim = specs[kind]
    front = -d / 2
    stone_foundation(m, 0, 0, 0, w + .14, d + .14, .23)
    half_timber(m, 0, 0, .20, w, d, h)
    if kind == "storage":
        z = .17 + h
        m.along_y(front - .18, -front + .17,
                  [(-1.21, z), (1.21, z), (1.21, z + .18), (-1.21, z + .57)], "Slate")
        m.beam((-1.25, front - .21, z + .56), (1.25, front - .21, z + .17),
               .059, "SlateLight", 4)
        m.box((1.22, 0, z + .15), (.11, d + .39, .11), "SlateLight")
    else:
        roof(m, 0, 0, .17 + h, w + .34, d + .34, rise, cover, trim)
    if kind == "house":
        door(m, -.40, front - .02, .22, .47, .73)
        window(m, .49, front - .04, .81, .37, .37)
        m.loft((.57, .34, 1.48), [(0, .27, .30), (1.08, .27, .30), (1.14, .37, .39)], "Terracotta")
        m.box((.57, .34, 2.64), (.39, .41, .09), "Ashlar")
        m.faction_sign(-.1, front - .19, 1.45, .26, .34)
    if kind == "barracks":
        door(m, 0, front - .02, .21, .73, .92)
        for side in (-1, 1):
            window(m, side * .86, front - .035, 1.00, .29, .46)
            m.beam((side * .86, front - .14, .28), (side * .98, front - .14, 1.7),
                   .045, "Oak", 4, .026)
            m.faction_sign(side * .87, front - .15, 1.23, .36, .56, "cross")
        m.box((0, front - .22, .12), (1.0, .45, .24), "StoneLight")
        for sign in (-1, 1):
            m.box((sign * .56, front - .52, .70), (.145, .15, 1.4), "Timber")
            m.box((sign * .56, front - .52, .18), (.23, .24, .26), "StoneLight")
        roof(m, 0, front - .38, 1.4, 1.43, .91, .63, "Slate", "SlateLight")
    if kind == "shooting_range":
        door(m, -.9, front - .02, .21, .48, .73)
        m.faction_sign(-.92, front - .18, 1.31, .30, .36)
        for x, y in ((.08, -1.04), (.89, -1.23)):
            for side in (-1, 1):
                m.beam((x + side * .25, y + .07, 0), (x + side * .12, y, .86), .055, "Oak", 4)
            target(m, x, y, .79, .34)
    if kind == "stable":
        for x in (-.64, .64):
            door(m, x, front - .015, .19, .82, .78)
            for z in (.39, .60):
                m.box((x, front - .13, z), (.84, .11, .09), "CutWood")
            m.box((x + .42, front - .14, .38), (.09, .12, .72), "Timber")
        m.faction_sign(0, front - .18, 1.32, .41, .43)
        m.box((-1.31, -1.13, .13), (.41, .56, .26), "Wheat")
        for x in (1.42, 2.13):
            for y in (-.87, .42):
                m.box((x, y, .27), (.13, .13, .54), "Oak")
        for z in (.19, .42):
            m.box((2.13, -.225, z), (.085, 1.29, .087), "Timber")
            for y in (-.87, .42):
                m.box((1.77, y, z), (.73, .089, .084), "Timber")
        m.box((1.73, -.41, .16), (.44, .38, .32), "Wheat")
        m.box((1.73, -.41, .23), (.46, .40, .051), "Oak")
    if kind == "siege_workshop":
        door(m, 0, front - .03, .20, 1.34, 1.16)
        m.box((0, -1.39, .10), (1.48, .65, .20), "CutWood")
        m.box((.85, .52, 1.96), (.48, .51, 1.34), "Ashlar")
        m.box((.85, .52, 2.54), (.53, .56, .09), "Granite")
        m.box((.85, .52, 2.67), (.58, .60, .18), "Mortar")
        m.box((.85, .52, 2.767), (.37, .39, .03), "Shadow")
        wheel(m, (1.44, -.82, .43), .39, axis="y")
        m.faction_sign(-.99, front - .09, 1.21, .30, .55)
    if kind == "market":
        # Bright canopy and goods stay visible at camera height.
        for x in (-1.27, 1.27):
            m.box((x, -1.66, .65), (.09, .09, 1.30), "Oak")
        for i in range(8):
            x = (i - 3.5) * .324
            points = [(x - .162, -.83, 1.16), (x + .162, -.83, 1.16),
                      (x + .162, -1.72, 1.30), (x - .162, -1.72, 1.30)]
            m.add(points, [(3, 2, 1, 0)], FACTION if i % 2 else "Linen")
            m.box((x, -1.715, 1.23), (.32, .06, .14), FACTION if i % 2 else "Linen")
        for x in (-.84, 0, .84):
            m.box((x, -1.2, .31), (.58, .48, .40), "CutWood")
            m.box((x, -1.2, .53), (.64, .50, .11), "Oak")
        m.gem((-.82, -1.18, .62), (.48, .34, .18), "Vermilion")
        m.gem((.02, -1.22, .64), (.51, .36, .22), "OakLeaf")
        barrel(m, 1.02, -1.85, 0, .17)
    if kind == "storage":
        door(m, -.37, front - .02, .21, .60, .63)
        m.faction_sign(.64, front - .06, .79, .34, .38)
        for x, y, radius in ((.68, -1.19, .24), (1.04, -1.12, .17), (.35, -1.43, .16),
                             (1.30, -.25, .21)):
            barrel(m, x, y, 0, radius)
        for y in (.37, .8):
            m.box((1.27, y, .25), (.48, .42, .50), "CutWood")
            m.box((1.27, y, .47), (.52, .46, .09), "Oak")
        m.box((1.37, .69, .68), (.44, .43, .36), "CutWood")
        m.box((1.37, .69, .83), (.48, .47, .07), "Oak")


def shipyard(m):
    for i in range(13):
        y = (i - 6) * .252
        width = 2.46 if i > 7 else 1.85
        m.box((0, y, .25), (width, .247, .16), "CutWood" if i % 3 else "Oak")
    for x in (-.81, .81):
        for y in (-1.48, -.50, .60, 1.46):
            m.box((x, y, .20), (.19, .19, .66), "Timber")
            m.box((x, y, .475), (.21, .21, .065), "Linen")
    for x in (-.88, .88):
        m.box((x, .97, .80), (.12, .12, 1.13), "Timber")
    roof(m, 0, 1.0, 1.32, 2.22, 1.23, .57, "Slate", "SlateLight")
    m.beam((.74, -.45, .38), (.74, -.45, 2.13), .095, "Oak", 4)
    m.beam((.74, -.45, 2.13), (-.73, -.50, 1.95), .086, "Oak", 4)
    m.beam((.74, -.45, 1.49), (.06, -.48, 2.05), .064, "CutWood", 4)
    m.beam((-.67, -.51, 1.96), (-.67, -.51, .86), .027, "Linen", 4)
    m.box((-.67, -.51, .84), (.25, .3, .14), "CutWood")
    m.faction_sign(.19, .34, 1.43, .49, .52)
    barrel(m, 1.05, 1.10, .33, .17)


def target(m, x, y, z, radius):
    for i, (ratio, name) in enumerate(((1, "Timber"), (.86, "Linen"), (.59, FACTION),
                                        (.34, "Linen"), (.17, "Terracotta"))):
        m.beam((x, y - i * .016, z), (x, y - .028 - i * .016, z), radius * ratio, name, 10)


def stair_body(m, stone):
    solid, tread = ("Granite", "StoneLight") if stone else ("Timber", "CutWood")
    # Continuous stepped outline. The high end meets the adjoining rampart.
    step_count, depth, top = 7, 2.10, 1.12
    for i in range(step_count):
        y = -depth / 2 + depth * (i + .5) / step_count
        h = top * (i + 1) / step_count
        if stone:
            m.box((0, y, h / 2), (.86, depth / step_count, h), solid)
        else:
            if i in (0, 3, 6):
                for side in (-1, 1):
                    m.box((side * .34, y, h / 2), (.12, .14, h), "Timber")
        m.box((0, y, h), (.93, depth / step_count, .09), tread)
    for side in (-1, 1):
        x = side * .45
        m.beam((x, -1.02, .14), (x, 1.01, 1.22), .084, solid, 4)
        if not stone:
            m.beam((x, -1.0, .67), (x, 1.0, 1.73), .044, "Oak", 4)
            for y, h in ((-.88, .65), (0, 1.20), (.92, 1.68)):
                m.box((x, y, h - .24), (.075, .075, .51), "Timber")
    m.faction_sign(.29, .69, 1.06, .27, .32)


def stone_wall_span(m, x, y, span, turn=0):
    def block(local_x, local_y, z, size, color):
        dx = local_x * math.cos(turn) - local_y * math.sin(turn)
        dy = local_x * math.sin(turn) + local_y * math.cos(turn)
        m.box((x + dx, y + dy, z), size, color, turn)

    block(0, 0, .54, (span, .60, 1.08), "Ashlar")
    block(0, 0, .11, (span, .71, .22), "Granite")
    block(0, 0, 1.10, (span, .70, .14), "StoneLight")
    for dz in (.34, .69):
        for side in (-1, 1):
            block(0, side * .302, dz, (span, .014, .032), "Mortar")
    for side in (-1, 1):
        for idx in (-1, 0, 1):
            if idx == 0 and side == 1:
                continue
            block(idx * span * .34, side * .261, 1.31, (.23, .17, .29), "Ashlar")


def wooden_wall_span(m, x, y, span, turn=0):
    for i in range(5):
        t = span * ((i + .5) / 5 - .5)
        xx, yy = x + t * math.cos(turn), y + t * math.sin(turn)
        h = 1.51 + (.065 if i % 2 else 0)
        m.beam((xx, yy, 0), (xx, yy, h - .20), span * .119,
               "CutWood" if i % 2 else "Oak", 5, caps=False)
        m.beam((xx, yy, h - .20), (xx + .005, yy, h), span * .119, "CutWood", 5, .013)
    for height in (.39, 1.00):
        for side in (-1, 1):
            dx, dy = -math.sin(turn) * side * .102, math.cos(turn) * side * .102
            m.box((x + dx, y + dy, height), (span, .10, .13), "Timber", turn)
    dx, dy = -math.sin(turn) * .24, math.cos(turn) * .24
    m.box((x + dx, y + dy, 1.05), (span, .36, .12), "CutWood", turn)


def wall(m, kind, stone):
    span = stone_wall_span if stone else wooden_wall_span
    if kind == "segment":
        span(m, 0, 0, 1)
        m.faction_sign(0, -.32 if stone else -.17, .85, .28, .38)
    if kind == "corner":
        span(m, -.32, 0, .64)
        span(m, 0, .32, .64, math.pi / 2)
        if stone:
            m.loft((0, 0, 0), [(0, .63, .63), (1.48, .53, .53)], "Granite")
            m.box((0, 0, 1.48), (.62, .62, .12), "StoneLight")
        else:
            m.lathe((0, 0, 0), [(0, .24), (1.44, .20), (1.72, .026)], "Timber", 7)
        m.faction_sign(0, -.329 if stone else -.25, 1.05, .29, .40)
    if kind == "gate":
        gate(m, stone)
    if kind == "tower":
        tower(m, stone)
    if kind == "stairs":
        stair_body(m, stone)


def gate(m, stone):
    for sx in (-1, 1):
        x = sx * 1.01
        if stone:
            stone_foundation(m, x, 0, 0, .83, .82, .26)
            m.loft((x, 0, .22), [(0, .80, .79), (1.53, .72, .74)], "Ashlar")
            for z in (.58, .97, 1.36):
                m.box((x, 0, z), (.81, .80, .054), "Granite")
            m.box((x, 0, 1.82), (.86, .89, .13), "StoneLight")
            for dx in (-.29, .29):
                for y in (-.30, .30):
                    m.box((x + dx, y, 1.99), (.23, .23, .26), "Ashlar")
        else:
            m.box((x, 0, .82), (.29, .48, 1.64), "Timber")
            m.box((x, 0, .11), (.37, .53, .22), "Granite")
            for y in (-.25, .25):
                m.beam((x + sx * .34, y, 0), (x, y, 1.42), .07, "Oak", 4)
            m.lathe((x, 0, 1.62), [(0, .28), (.33, .046)], "CutWood", 6)
        leaf = Model()
        for idx in range(4):
            xx = sx * (.09 + .169 * idx)
            height = 1.36 + (.08 * (3 - idx) if stone else 0)
            leaf.box((xx, 0, height / 2), (.164, .14, height), "Oak" if idx % 2 else "CutWood")
        for z in (.31, 1.16):
            leaf.box((sx * .35, -.079, z), (.65, .061, .087), "Iron")
        leaf.beam((sx * .11, -.093, .35), (sx * .60, -.093, 1.15), .046, "Timber", 4)
        leaf.faction_sign(sx * .37, -.106, .77, .31, .40)
        m.children.append(("GateLeafLeft" if sx < 0 else "GateLeafRight", leaf, (sx * .69, 0, 0)))
    if stone:
        arc(m, (0, -.07, 1.08), .83, .64, 0, math.pi, 9, "StoneLight", .72)
        m.box((0, 0, 1.91), (1.77, .66, .18), "Ashlar")
        m.faction_sign(0, -.44, 1.80, .34, .43)
    else:
        m.box((0, 0, 1.53), (2.28, .24, .19), "CutWood")
        roof(m, 0, 0, 1.68, 2.74, .86, .51, "Terracotta", "TileLight")


def tower(m, stone):
    if stone:
        stone_foundation(m, 0, 0, 0, 1.50, 1.50, .23)
        m.loft((0, 0, .2), [(0, 1.26, 1.26), (1.95, 1.13, 1.13)], "Ashlar")
        for z in (.49, .88, 1.26, 1.64):
            m.loft((0, 0, z), [(0, 1.26, 1.26), (.04, 1.26, 1.26)], "Granite", .10)
        m.loft((0, 0, 2.02), [(0, 1.23, 1.23), (.22, 1.58, 1.58),
                               (.33, 1.58, 1.58)], "StoneLight")
        for sx in (-1, 0, 1):
            for y in (-.66, .66):
                m.box((sx * .57, y, 2.48), (.31, .24, .28), "Ashlar")
        for x in (-.66, .66):
            m.box((x, 0, 2.48), (.24, .30, .28), "Ashlar")
        window(m, 0, -.60, 1.69, .16, .39)
        m.faction_sign(.5, -.80, 2.08, .34, .61)
    else:
        for sx in (-1, 1):
            for sy in (-1, 1):
                m.beam((sx * .56, sy * .49, .08), (sx * .43, sy * .39, 2.62), .10, "Timber", 4)
                m.box((sx * .56, sy * .49, .10), (.28, .29, .20), "Granite")
        for side in (-1, 1):
            m.beam((side * .53, -.49, .27), (side * .44, .38, 1.77), .059, "Oak", 4)
            m.beam((-.52, side * .45, .24), (.43, side * .40, 1.76), .058, "CutWood", 4)
        for i in range(6):
            m.box(((i - 2.5) * .21, 0, 1.81), (.208, 1.21, .16), "Oak" if i % 2 else "CutWood")
        for y in (-.57, .57):
            m.box((0, y, 2.05), (1.28, .08, .35), "Oak")
        roof(m, 0, 0, 2.59, 1.56, 1.47, .60, "Slate")
        m.faction_sign(.35, -.64, 1.97, .38, .60)


def teuton_keep(m):
    stone_foundation(m, 0, 0, 0, 3.65, 3.38, .36)
    m.loft((0, .22, .34), [(0, 2.83, 2.68), (2.42, 2.62, 2.50)], "Ashlar", .08, caps=False)
    m.loft((0, .22, 2.77), [(0, 2.71, 2.60), (.19, 2.90, 2.78)], "Granite", caps=False)
    m.box((0, .22, 2.953), (2.88, 2.76, .025), "Granite")
    roof(m, 0, .23, 2.93, 2.20, 2.25, 1.52, "Slate")
    for y in (-.98, 1.47):
        for x in (-.96, -.31, .31, .96):
            m.box((x, y, 3.05), (.31, .22, .31), "StoneLight")
    for sx, sy, z in ((-1, -1, 2.68), (1, -1, 2.68), (1, 1, 3.03)):
        x, y = sx * 1.32, sy * 1.17
        m.loft((x, y, .18), [(0, 1.02, 1.03), (.37, .93, .91),
                             (z - .37, .79, .79)], "Ashlar", .14, caps=False)
        for h in (.66, 1.10, 1.54):
            m.loft((x, y, h), [(0, .94, .95), (.046, .94, .95)], "Granite", .13, caps=False)
        m.loft((x, y, z - .43), [(0, .83, .83), (.17, 1.12, 1.12),
                               (.28, 1.12, 1.12)], "StoneLight", .10, caps=False)
        m.add([(x + dx, y + dy, z - .15) for dx, dy in
               ((-.45, -.56), (.45, -.56), (.56, -.45), (.56, .45),
                (.45, .56), (-.45, .56), (-.56, .45), (-.56, -.45))],
              [tuple(range(8))], "StoneLight")
        for dx in (-.39, .39):
            for dy in (-.39, .39):
                m.box((x + dx, y + dy, z - .03), (.25, .25, .31), "Ashlar")
        m.box((x, y - .425, z - .84), (.14, .04, .34), "Shadow")
    for i in range(4):
        z = .57 + i * .42
        for j in (-1, 1):
            x = j * .53 + (.07 if i % 2 else -.07)
            # These ashlar blocks are inset into the wall behind them.
            m.rings([[(x + dx, y, z + dz) for dx, dz in
                      ((-.21, -.062), (.21, -.062), (.21, .062), (-.21, .062))]
                     for y in (-1.10 + z * .035, -1.185 + z * .035)],
                    "StoneLight" if (i + j) % 3 else "Granite", caps=False)
            m.add([(x + dx, -1.187 + z * .035, z + dz) for dx, dz in
                   ((-.21, -.062), (.21, -.062), (.21, .062), (-.21, .062))],
                  [(0, 1, 2, 3)], "StoneLight" if (i + j) % 3 else "Granite")
    door(m, 0, -1.19, .36, .70, 1.04, "Granite")
    arc(m, (0, -1.226, 1.39), .49, .34, 0, math.pi, 7, "Limestone", .10)
    m.box((0, -1.24, 1.48), (.63, .13, .18), "Shadow")
    m.box((0, -1.45, .16), (1.03, .58, .32), "Granite")
    m.faction_sign(0, -1.20, 2.27, .62, .76, "cross")
    m.faction_sign(1.31, -1.64, 1.72, .42, .71, "cross")
    m.sockets["DamageFX"] = (.4, .1, 3.30)


def dragon(m, x, y, z, facing, scale, body="CutWood"):
    def point(a, b, c):
        return (x + a * scale, y + b * facing * scale, z + c * scale)

    m.beam(point(0, 0, 0), point(0, .23, .34), .19 * scale, body, 5, .105 * scale)
    m.beam(point(0, .23, .31), point(0, .10, .59), .118 * scale, body, 5, .145 * scale)
    m.beam(point(0, .08, .56), point(0, .46, .59), .149 * scale, body, 5, .10 * scale)
    m.beam(point(0, .15, .45), point(0, .43, .43), .087 * scale, "Timber", 4, .042 * scale)
    for side in (-1, 1):
        m.beam(point(side * .088, .12, .60), point(side * .22, -.038, .78),
               .056 * scale, "Bronze", 4, .013 * scale)
        m.box(point(side * .125, .21, .606), (.045 * scale, .083 * scale, .045 * scale), "Gold")


def round_shield(m, center, radius, color=FACTION, axis="y", sides=8):
    x, y, z = center

    def disk(start, end, span, name, sides):
        if axis == "y":
            a, b = (x, y + start, z), (x, y + end, z)
        else:
            a, b = (x - start, y, z), (x - end, y, z)
        m.beam(a, b, span, name, sides)

    disk(.018, -.040, radius, "Timber", sides)
    disk(-.041, -.054, radius * .91, color, sides)
    disk(-.053, -.104, radius * .25, "Bronze", 5)


def viking_keep(m):
    stone_foundation(m, 0, 0, 0, 3.28, 3.96, .35)
    m.box((0, 0, .98), (2.89, 3.60, 1.32), "Timber")
    for i in range(6):
        x = (i - 2.5) * .449
        m.box((x, -1.805, .99), (.353, .082, 1.33), "Oak" if i % 2 else "CutWood")
        y = (i - 2.5) * .578
        m.box((1.46, y, .96), (.075, .438, 1.28), "Oak" if i % 2 else "CutWood")
    roof(m, 0, 0, 1.54, 3.7, 4.09, 2.27, "Timber", "CutWood")
    for side in (-1, 1):
        for t in (.28, .51, .73, .94):
            rise = 2.27 * (1 - .69 * t - .28 * t * t)
            m.beam((side * 1.85 * t, -1.97, 1.55 + rise),
                   (side * 1.85 * t, 1.97, 1.55 + rise), .036, "Oak", 3, caps=False)
    for sx in (-1, 1):
        for y in (-1.98, -.71, .70, 1.98):
            m.beam((sx * 1.58, y, .42), (sx * 1.32, y, 1.87), .094, "Oak", 4)
    for y, facing in ((-2.04, -1), (2.04, 1)):
        dragon(m, 0, y, 3.65, facing, .68)
    door(m, 0, -1.86, .31, .85, .99)
    roof(m, 0, -1.91, 1.46, 1.44, 1.04, .52, "Slate", "CutWood")
    m.box((0, -2.24, .13), (1.39, .73, .26), "Granite")
    m.faction_sign(0, -2.10, 2.69, .61, .83)
    for x, color in ((-1.0, FACTION), (1.04, "Vermilion")):
        round_shield(m, (x, -1.88, 1.19), .26, color)
    for y, color in ((-.52, FACTION), (.48, "Linen")):
        round_shield(m, (1.54, y, 1.19), .24, color, axis="x+")
    m.sockets["DamageFX"] = (.12, .2, 3.62)


def ottoman_keep(m):
    stone_foundation(m, 0, 0, 0, 4.07, 3.64, .32)
    m.loft((0, .11, .3), [(0, 2.81, 2.78), (1.74, 2.81, 2.78)], "Limestone", .11)
    for h in (.69, 1.19, 1.91):
        m.loft((0, .11, h), [(0, 2.84, 2.82), (.083, 2.84, 2.82)], "Plaster", .11, caps=False)
    m.loft((0, .11, 2.03), [(0, 3.01, 2.96), (.14, 2.81, 2.78)], "Limestone")
    m.lathe((0, .18, 2.16), [(0, 1.13), (.20, 1.13)], "Bronze", 12, caps=False)
    m.lathe((0, .18, 2.27), [(0, 1.14), (.27, 1.19), (.56, 1.10), (.83, .87),
                             (1.06, .56), (1.20, .14), (1.22, .073)], "Patina", 12)
    for i in range(8):
        a = TAU * i / 8
        m.beam((1.194 * math.cos(a), .18 + 1.194 * math.sin(a), 2.5),
               (1.075 * math.cos(a), .18 + 1.075 * math.sin(a), 2.85), .026, "PatinaLight", 3, caps=False)
    m.lathe((0, .18, 3.47), [(0, .118), (.17, .089), (.32, .019)], "Gold", 7)
    arc(m, (.02, .16, 3.92), .165, .105, math.pi * .33, math.pi * 1.67, 7, "Gold", .038)
    for x, y, stature in ((-1.66, .98, 3.62), (1.66, -.84, 3.42)):
        m.lathe((x, y, .19), [(0, .38), (.56, .31), (.73, .23),
                             (stature - .83, .17)], "Limestone", 7, caps=False)
        m.lathe((x, y, stature - .67), [(0, .18), (.14, .31), (.28, .31),
                                      (.30, .19), (.59, .19)], "Plaster", 7, caps=False)
        m.lathe((x, y, stature - .10), [(0, .235), (.15, .245), (.59, .025)], "Patina", 7, caps=False)
        m.beam((x, y, stature + .46), (x, y, stature + .63), .035, "Gold", 4, .013)
    door(m, 0, -1.31, .31, .72, 1.05, "Bronze")
    arc(m, (0, -1.35, 1.34), .54, .36, 0, math.pi, 9, "Plaster", .126)
    m.along_y(-1.424, -1.39,
              [(.37 * math.cos(i * math.pi / 7), 1.32 + .37 * math.sin(i * math.pi / 7))
               for i in range(8)], "Shadow")
    m.box((0, -1.64, .20), (1.16, .69, .25), "Sand")
    for x in (-.90, .91):
        m.faction_sign(x, -1.31, 1.38, .48, .70, "crescent")
    for y in (-.45, .27, .98):
        m.box((1.406, y, 1.28), (.048, .22, .48), "Shadow")
        m.box((1.44, y, 1.02), (.16, .30, .08), "Plaster")
    m.sockets["DamageFX"] = (.30, .06, 2.44)


def japanese_roof(m, z, w, d, rise):
    # Alternate corners and midpoints so the corner tips curl upward.
    base = [(-1, -.90), (0, -1), (1, -.90), (1, 0), (1, .90),
            (0, 1), (-1, .90), (-1, 0)]

    def ring(scale, h, curl):
        return [(x * w * scale / 2, y * d * scale / 2, z + h + (curl if i % 2 == 0 else 0))
                for i, (x, y) in enumerate(base)]

    eave = ring(1, .10, .225)
    m.rings([ring(1.01, 0, .22), eave], "SlateLight", caps=False)
    m.rings([eave, ring(.68, rise * .26, .08), ring(.48, rise * .73, .026),
             ring(.41, rise, 0)], "Slate", caps=False)
    for i in (0, 2, 4, 6):
        x, y, h = eave[i]
        m.beam((x * .79, y * .79, h - .02), (x * 1.05, y * 1.06, h + .12),
               .059, "SlateLight", 4, .027)


def japanese_keep(m):
    m.loft((0, 0, 0), [(0, 3.73, 3.46), (.23, 3.55, 3.25), (.86, 2.79, 2.54)],
           "Granite", .16)
    for h, w in ((.22, 3.39), (.53, 3.01)):
        for j in (-1, 0, 1):
            x = w * .24 * j + (.16 if h > .3 else -.15)
            m.box((x, -(w - .27) * .5, h + .08), (.48, .115, .14), "Ashlar")
            m.box((w / 2 - .014, x, h + .08), (.115, .44, .14), "Ashlar")
    for z, w, d, h in ((.81, 2.67, 2.43, .69), (2.02, 1.96, 1.87, .56),
                        (3.02, 1.36, 1.23, .50)):
        m.box((0, 0, z + h / 2), (w, d, h), "Plaster")
        for x in (-w * .47, w * .47):
            m.box((x, -d / 2, z + h / 2), (.09, .11, h), "Timber")
        for x in (-w * .22, w * .22):
            m.box((x, -d / 2 - .017, z + h * .59), (.19, .05, .22), "Shadow")
        m.box((w / 2, .15, z + h * .58), (.07, .30, .22), "Shadow")
        japanese_roof(m, z + h - .04, w + .70, d + .71, .62 if w > 1.9 else .52)
    roof(m, 0, 0, 3.97, .91, .79, .23, "Slate", "SlateLight")
    for y in (-.42, .42):
        m.beam((0, y, 4.13), (0, y * 1.23, 4.31), .059, "Gold", 4, .025)
    for x in (-.50, .50):
        m.beam((x * 1.11, -1.70, .05), (x, -1.70, 1.40), .067, "Vermilion", 6)
    m.box((0, -1.7, 1.20), (1.40, .105, .10), "Vermilion")
    m.along_y(-1.79, -1.60, [(-.81, 1.47), (0, 1.39), (.81, 1.47),
                              (.81, 1.58), (0, 1.49), (-.81, 1.58)], "Lacquer")
    m.box((0, -1.28, .33), (.84, .96, .66), "Granite")
    for i in range(4):
        m.box((0, -1.84 - i * .13, .29 - i * .075), (.87, .20, .15), "Ashlar")
    m.faction_sign(1.03, -1.30, 1.27, .38, .62)
    m.faction_sign(-.55, -.981, 2.34, .31, .42)
    m.sockets["DamageFX"] = (.25, .18, 3.78)


def shield(m, x, y, z, width=.51, height=.71, tower_shape=False):
    lo, hi = z - height / 2, z + height / 2
    if tower_shape:
        points = [(-.48, .10), (-.40, 0), (.42, 0), (.50, .09), (.50, .94),
                  (.34, 1), (-.36, 1), (-.50, .93)]
    else:
        points = [(-.39, .27), (0, 0), (.39, .27), (.5, .84), (0, 1), (-.5, .84)]
    outline = [(x + px * width, lo + pz * height) for px, pz in points]
    inset = [(x + px * width * .86, (lo + hi) / 2 + (pz - .5) * height * .88)
             for px, pz in points]
    m.along_y(y - .043, y + .065, outline, "Steel" if tower_shape else "Timber")
    m.along_y(y - .067, y - .039, inset, FACTION)
    if tower_shape:
        m.box((x, y - .078, z), (.075, .036, height * .68), "Linen")
        m.box((x, y - .08, z + .053), (width * .55, .033, .075), "Linen")
    else:
        m.beam((x, y - .067, z + .065), (x, y - .11, z + .065), .087, "Bronze", 6)


def teuton_tower(m):
    stone_foundation(m, 0, 0, 0, 2.63, 2.55, .31)
    m.loft((0, 0, .29), [(0, 2.26, 2.22), (2.27, 2.13, 2.10)], "Ashlar", .13)
    for side in (-1, 1):
        for i in range(3):
            z = .53 + i * .69
            edge = 1.117 - .035 * i
            for j in range(3):
                x = (j - 1) * .55 + .09 * (-1) ** i
                shade = ["Granite", "Ashlar", "StoneLight"][(i + 2 * j) % 3]
                m.box((x, side * edge, z), (.52, .065, .15), shade)
                m.box((side * edge, x, z), (.065, .52, .15), shade)
    door(m, 0, -1.12, .31, .55, .84, "Granite")
    arc(m, (0, -1.205, 1.15), .37, .27, 0, math.pi, 7, "StoneLight", .09)
    for x in (-.62, .62):
        shield(m, x, -1.12, 1.79, .47, .58, tower_shape=True)
    m.loft((0, 0, 2.44), [(0, 2.15, 2.14), (.18, 2.55, 2.48), (.34, 2.55, 2.48)],
           "Granite", .09)
    for side in (-1, 1):
        for offset in (-.92, 0, .92):
            m.box((offset, side * 1.10, 2.85), (.33, .27, .37), "StoneLight")
            m.box((side * 1.14, offset, 2.85), (.27, .33, .37), "Ashlar")
    m.loft((0, 0, 2.74), [(0, 1.29, 1.20), (.57, 1.19, 1.10)], "Mortar", .14)
    m.lathe((0, 0, 3.28), [(0, .89), (.38, .65), (.85, .36), (1.44, .037)],
            "Slate", 8, math.pi / 8)
    m.lathe((0, 0, 3.27), [(0, .90), (.075, .90), (.106, .86)], "SlateLight", 8, math.pi / 8)
    m.beam((0, 0, 4.61), (0, 0, 5.25), .032, "Bronze", 5)
    m.along_y(-.028, .028, [(0, 4.83), (.77, 5.06), (0, 5.20)], FACTION)
    m.sockets.update(DamageFX=(.68, -.73, 2.94), ProjectileFX=(0, 0, 3.09))


def viking_tower(m):
    for x in (-.88, .88):
        for y in (-.79, .79):
            m.box((x, y, .135), (.52, .51, .27), "Granite", .14)
            m.beam((x * 1.11, y * 1.14, .18), (x, y, 2.39), .20, "Timber", 6, .13)
    for side in (-1, 1):
        m.beam((-.90, side * .82, .67), (.90, side * .82, 1.96), .085, "Oak", 5)
        m.beam((.90, side * .82, .67), (-.90, side * .82, 1.96), .085, "Oak", 5)
        m.beam((side * .91, -.79, .65), (side * .91, .79, 1.96), .085, "Oak", 5)
    for i in range(6):
        m.box((-.58, -.78 - .069 * i, 1.90 - .29 * i), (.38, .075, .084), "CutWood")
    for x in (-.81, -.35):
        m.beam((x, -1.20, .26), (x, -.71, 2.16), .060, "Timber", 5)
    m.loft((0, 0, 2.09), [(0, 1.89, 1.69), (.18, 2.41, 2.18), (.32, 2.41, 2.18)],
           "Timber", .05)
    for y in (-1.05, 1.05):
        m.box((0, y, 2.57), (2.35, .11, .48), "Oak")
        m.box((0, y, 2.82), (2.42, .17, .09), "CutWood")
    for x in (-1.14, 1.14):
        m.box((x, 0, 2.57), (.12, 2.18, .48), "Oak")
    for x in (-.68, 0, .68):
        round_shield(m, (x, -1.125, 2.58), .25, sides=6)
    round_shield(m, (1.22, -.28, 2.58), .28, axis="x", sides=6)
    for x in (-.84, .84):
        for y in (-.26, .96):
            m.beam((x, y, 2.42), (x, y, 3.62), .095, "Timber", 5)
    roof(m, 0, .37, 3.50, 2.58, 1.61, 1.02, "Timber", "CutWood")
    for y, facing in ((-.46, -1), (1.20, 1)):
        dragon(m, 0, y, 4.36, facing, .74)
    m.lathe((.42, -.66, 2.38), [(0, .13), (.31, .12), (.37, .18)], "Timber", 7)
    m.lathe((.42, -.66, 2.73), [(0, .18), (.17, .31), (.22, .32)], "Bronze", 8)
    m.lathe((.42, -.66, 2.942), [(0, .24), (.034, .24)], "Vermilion", 7)
    m.sockets.update(DamageFX=(-.81, -.29, 3.35), ProjectileFX=(0, 0, 3.12),
                     BeaconFX=(.42, -.66, 2.98))


def ottoman_tower(m):
    phase = math.pi / 8
    m.lathe((0, 0, 0), [(0, 1.31), (.21, 1.31), (.37, 1.16)], "Sand", 8, phase)
    m.lathe((0, 0, .32), [(0, 1.17), (2.20, 1.11)], "Limestone", 8, phase)
    for level in (.56, .99, 1.43, 1.86):
        m.lathe((0, 0, level), [(0, 1.18), (.048, 1.18)], "Plaster", 8, phase, caps=False)
    m.lathe((0, 0, 2.48), [(0, 1.14), (.16, 1.31), (.28, 1.31)], "Limestone", 8, phase)
    door(m, 0, -1.055, .35, .57, .88, "Bronze")
    arc(m, (0, -1.13, 1.22), .42, .32, 0, math.pi, 8, "Plaster", .11)
    m.faction_sign(0, -1.103, 1.90, .66, .89, "crescent")
    for side in (-1, 1):
        m.box((side * 1.05, 0, 1.70), (.095, .19, .42), "Shadow")
    for i in range(8):
        a = phase + TAU * i / 8
        x, y = math.cos(a), math.sin(a)
        m.lathe((x, y, 2.74), [(0, .135), (.93, .105)],
                "Limestone", 6)
    m.lathe((0, 0, 3.66), [(0, 1.21), (.15, 1.34), (.26, 1.31), (.34, 1.19)],
            "Bronze", 12)
    m.lathe((0, 0, 3.96), [(0, 1.19), (.18, 1.19), (.43, 1.07), (.67, .87),
                           (.88, .63), (1.02, .36), (1.13, .11)], "Patina", 12)
    for i in range(6):
        a = i * TAU / 6
        for lo, hi in (((.14, 1.201), (.48, 1.045)), ((.48, 1.045), (.88, .645))):
            m.beam((lo[1] * math.cos(a), lo[1] * math.sin(a), 3.96 + lo[0]),
                   (hi[1] * math.cos(a), hi[1] * math.sin(a), 3.96 + hi[0]),
                   .022, "PatinaLight", 3)
    m.beam((0, 0, 5.07), (0, 0, 5.37), .066, "Gold", 7, .027)
    arc(m, (0, 0, 5.47), .20, .139, math.pi * .32, math.pi * 1.68, 8, "Gold", .046)
    turret = Model()
    turret.lathe((0, 0, 2.75), [(0, .41), (.19, .37), (.32, .31)], "Granite", 8)
    turret.beam((0, .28, 3.17), (0, -1.45, 3.27), .215, "Bronze", 9, .153)
    turret.beam((0, -1.34, 3.265), (0, -1.48, 3.27), .207, "Bronze", 9)
    turret.beam((0, -1.48, 3.27), (0, -1.49, 3.27), .13, "Shadow", 9)
    turret.sockets["MuzzleFX"] = (0, -1.52, .52)
    m.children.append(("Turret", turret, (0, 0, 2.75)))
    m.sockets["DamageFX"] = (.71, -.62, 3.52)


def japanese_tower(m):
    m.loft((0, 0, 0), [(0, 2.81, 2.72), (.24, 2.72, 2.61), (1.11, 1.97, 1.90)],
           "Granite", .13)
    for i in range(3):
        edge = 1.32 - .095 * i
        for j in range(3):
            shade = ["StoneLight", "Ashlar", "Basalt"][(2 * i + j) % 3]
            at = (j - 1) * .54 + .12 * (-1) ** i
            m.box((at, -edge, .23 + .216 * i), (.49, .09, .16), shade)
            m.box((edge, at, .23 + .216 * i), (.09, .49, .16), shade)
    for level, w, d, h in ((1.09, 1.94, 1.87, 1.31), (2.92, 1.55, 1.53, 1.05)):
        m.box((0, 0, level + h * .5), (w, d, h), "Plaster")
        for side in (-1, 1):
            m.box((side * w / 2, 0, level + .11), (.10, d, .20), "Timber")
            m.box((0, side * d / 2, level + .11), (w, .10, .20), "Timber")
            for y in (-d / 2, d / 2):
                m.box((side * w / 2, y, level + h / 2), (.125, .125, h), "Timber")
            window(m, side * w * .23, -d / 2, level + h * .68, .18, .24)
        m.box((w / 2, 0, level + h * .65), (.052, .38, .22), "Shadow")
        japanese_roof(m, level + h - .08, w + .69, d + .62, .60)
    roof(m, 0, 0, 4.47, 1.20, 1.14, .34, "Slate", "SlateLight")
    for y in (-.63, .63):
        m.beam((0, y, 4.77), (0, y * 1.25, 4.99), .071, "Gold", 5, .025)
    door(m, 0, -.948, 1.14, .46, .66)
    for step in range(5):
        m.box((0, -1.12 - .17 * step, 1.01 - .205 * step), (.64, .26, .22), "Ashlar")
    m.faction_sign(-.63, -.985, 1.66, .40, .72)
    m.faction_sign(.56, -.81, 3.27, .34, .61)
    m.sockets.update(DamageFX=(.72, -.45, 3.91), ProjectileFX=(0, 0, 3.63))


def sword(m, hand, tip, broad=False, katana=False):
    a, b = Vector(hand), Vector(tip)
    direction = (b - a).normalized()
    root = a + direction * .11
    m.beam(a - direction * .12, root, .041, "Timber", 5)
    width = .099 if broad else .073
    if katana:
        mid = root.lerp(b, .69) + Vector((0, -.093, .019))
        m.beam(root, mid, .064, "Steel", 4, .056)
        m.beam(mid, b, .056, "Steel", 4, .01)
        m.beam(root - direction * .02, root + direction * .025, .087, "Bronze", 6)
    else:
        side = direction.cross(Vector((0, 1, 0))).normalized()
        m.beam(root - side * width * 1.75, root + side * width * 1.75, .031, "Bronze", 4)
        end = root.lerp(b, .78)
        m.beam(root, end, width, "Steel", 4, width * .83)
        m.beam(end, b, width * .83, "Steel", 4, .009)


def bow(m, x, y, z, longbow):
    span = 1.93 if longbow else 1.26
    low, high = z - span * (.37 if longbow else .50), z + span * (.63 if longbow else .50)
    reach = .46 if longbow else .39
    lateral = .21 if longbow else .17
    points = [(x + lateral * .76, y + reach * .71, low),
              (x + lateral * .32, y + reach * .26, low + span * .17),
              (x, y, z),
              (x + lateral * .55, y + reach * .25, high - span * .19),
              (x + lateral * 1.38, y + reach * .75, high)]
    for i, (a, b) in enumerate(zip(points, points[1:])):
        m.beam(a, b, .045 if i else .032, "Lacquer" if longbow else "CutWood",
               4, .033 if i == 3 else .044)
    m.beam(points[0], points[-1], .009, "Linen", 3)
    m.beam((x, y, z - .084), (x, y, z + .084), .052, "Linen" if longbow else "Leather", 4)
    m.beam((x - .02, y + reach * .28, z + .021),
           (x - .02, y - .43, z + .056), .013, "CutWood", 3)
    m.beam((x - .02, y - .36, z + .052), (x - .02, y - .55, z + .065), .036, "Steel", 4, .006)
    m.sockets["ProjectileFX"] = (x, y - .50, z + .06)


def infantry(m, kind):
    archer = kind in ("archer", "yumi_archer")
    heavy = kind in ("teutonic_knight", "samurai", "swordsman")
    skirmisher = kind in ("huskarl", "janissary")
    wide = 1.29 if kind == "teutonic_knight" else 1.13 if heavy or skirmisher else 1
    linen = "Linen" if kind in ("peasant", "janissary", "yumi_archer") else "Leather"
    chest = {"teutonic_knight": "Iron", "samurai": "Lacquer",
             "swordsman": "Iron", "huskarl": "Fur"}.get(kind, linen)
    for side, y in ((-1, .11), (1, -.13)):
        x = side * .135 * wide
        m.box((x, y - .08, .11), (.198, .355, .22), "Timber")
        m.beam((x, y, .16), (x * .85, y * .6, .57), .098, "Iron" if heavy else "Cloth", 5, .106)
        m.box((x * .92, y * .81 - .041, .38), (.168, .075, .17), "Steel" if heavy else "Leather")
    m.loft((0, 0, .51), [(0, .47 * wide, .32), (.54, .55 * wide, .31), (.62, .41 * wide, .29)], chest, .19)
    m.loft((0, 0, .67), [(0, .463 * wide, .336), (.09, .463 * wide, .336)], "Timber", .18)
    m.box((0, -.174, .717), (.11, .04, .077), "Bronze")
    m.along_y(-.172, -.156, [(-.14 * wide, .78), (.137 * wide, .81),
                               (.191 * wide, 1.07), (-.19 * wide, 1.08)], FACTION)
    m.beam((0, .014, 1.13), (0, .008, 1.39), .135, "Skin", 6, .115)
    m.box((0, -.114, 1.265), (.147, .079, .073), "Skin")

    if kind == "teutonic_knight":
        m.lathe((0, 0, 1.235), [(0, .212), (.29, .226), (.36, .156)], "Iron", 8, phase=math.pi / 8)
        m.box((0, -.206, 1.403), (.30, .05, .051), "Shadow")
        m.box((0, -.235, 1.383), (.035, .041, .127), "Steel")
        for side in (-1, 1):
            m.beam((side * .16, .022, 1.49), (side * .30, .025, 1.61), .076, "Bronze", 5, .048)
            m.beam((side * .30, .025, 1.60), (side * .43, .015, 1.80), .049, "Linen", 4, .01)
        m.rings([[(-.43, .24, .38), (-.24, .16, .38), (.22, .15, .38), (.43, .26, .39)],
                 [(-.32, .120, 1.08), (-.18, .222, 1.12), (.17, .227, 1.12), (.33, .119, 1.08)]],
                FACTION, caps=False)
        m.box((0, .212, .60), (.36, .035, .10), "Linen")
    elif kind == "samurai":
        m.lathe((0, 0, 1.25), [(0, .23), (.09, .183), (.23, .184),
                             (.30, .12), (.32, .03)], "Lacquer", 8)
        m.box((0, -.201, 1.333), (.39, .11, .071), "Iron")
        arc(m, (0, -.20, 1.54), .188, .119, math.radians(31), math.radians(149),
            6, "Gold", .047)
        for x in (-.335, .335):
            for i in range(2):
                m.box((x, .013, .94 + i * .079), (.233, .269, .055), "Lacquer")
        m.beam((.15, .17, .75), (.26, .195, 2.10), .029, "Timber", 4)
        m.faction_sign(.29, .215, 1.79, .394, .64)
    elif kind == "janissary":
        m.lathe((0, .025, 1.35), [(0, .187), (.15, .207), (.35, .144),
                                 (.37, .105)], "Linen", 8, stretch=1.15)
        m.box((0, .178, 1.38), (.23, .099, .35), "Linen")
        m.box((0, -.163, 1.455), (.183, .055, .057), FACTION)
        m.gem((.10, -.10, 1.72), (.15, .11, .22), "Gold")
    elif kind == "huskarl":
        m.lathe((0, 0, 1.32), [(0, .193), (.09, .196), (.26, .074), (.27, .025)], "Steel", 7)
        m.box((0, -.164, 1.327), (.057, .066, .159), "Iron")
        m.beam((0, -.092, 1.292), (0, -.151, 1.17), .112, "Bronze", 5, .055)
    elif kind == "yumi_archer":
        m.lathe((0, 0, 1.34), [(0, .235), (.055, .249), (.14, .157),
                              (.165, .086)], "Lacquer", 8)
        m.box((0, -.191, 1.358), (.143, .13, .055), "Gold")
    elif kind == "peasant":
        m.lathe((0, 0, 1.34), [(0, .248), (.062, .248), (.10, .16),
                             (.19, .116)], "Wheat", 8)
        m.box((0, .21, .86), (.34, .22, .41), "CutWood")
        m.box((0, .32, .91), (.36, .07, .13), "Leather")
    elif kind == "archer":
        m.loft((0, .032, 1.24), [(0, .34, .30), (.19, .35, .32), (.31, .24, .26)], "Cloth", .23)
        m.box((0, -.122, 1.287), (.208, .043, .122), "Skin")
    else:
        m.lathe((0, 0, 1.32), [(0, .188), (.08, .195), (.205, .121)], "Steel", 7)
        m.box((0, -.164, 1.339), (.051, .055, .119), "Iron")

    left = (-.40 * wide, -.32, .91)
    right = (.41 * wide, -.29, .90)
    if kind in ("archer", "yumi_archer"):
        left, right = (-.38, -.19, .93), (.37, -.50, .99)
    elif kind in ("crossbowman", "janissary"):
        left, right = (-.17, -.27, .98), (.28, -.49, .98)
    for side, hand in ((-1, left), (1, right)):
        shoulder = (side * .241 * wide, .01, 1.065)
        elbow = (side * .335 * wide, -.084, .86)
        m.beam(shoulder, elbow, .103 if heavy else .085, chest, 5)
        m.beam(elbow, hand, .073, "Iron" if heavy else linen, 5, .066)
        m.beam((hand[0], hand[1] + .022, hand[2]), hand, .071, "Skin", 4)
    if archer:
        bow(m, *right, longbow=kind == "yumi_archer")
        m.beam((-.21, .23, .71), (.10, .232, 1.31), .100, "Leather", 6)
        for i in range(3):
            x = .053 + .067 * i
            m.beam((x, .238, 1.22), (x + .078, .238, 1.44 + i * .045), .017, "CutWood", 3)
            m.box((x + .067, .24, 1.417 + i * .045), (.042, .031, .10), "Linen")
    if kind == "spearman":
        m.beam((.36, -.34, .08), (.54, -.228, 2.17), .039, "CutWood", 5)
        m.beam((.52, -.235, 2.07), (.57, -.209, 2.48), .077, "Steel", 4, .008)
        shield(m, -.38, -.33, .94, .42, .60)
    if kind == "swordsman":
        sword(m, right, (.85, -.16, 1.73))
        shield(m, -.39, -.34, .97)
    if kind == "teutonic_knight":
        sword(m, right, (1.03, -.13, 1.99), broad=True)
        shield(m, -.46, -.34, .94, .58, .92, True)
    if kind == "samurai":
        sword(m, right, (1.03, -.18, 1.80), katana=True)
        m.beam((-.43, -.11, .70), (.03, .20, 1.02), .061, "Lacquer", 4)
    if kind == "huskarl":
        round_shield(m, (-.40, -.34, .99), .345)
        m.beam((.40, -.32, .61), (.54, -.325, 1.58), .049, "Oak", 5)
        m.along_y(-.386, -.286, [(.49, 1.40), (.72, 1.27), (.80, 1.39),
                                    (.77, 1.61), (.51, 1.54)], "Steel")
    if kind == "peasant":
        m.beam((.32, -.29, .70), (.53, -.29, 1.58), .039, "Oak", 4)
        m.along_y(-.36, -.25, [(.13, 1.44), (.28, 1.55), (.69, 1.58), (.88, 1.43),
                                (.56, 1.49), (.28, 1.47)], "Iron")
    if kind == "crossbowman":
        m.box((.12, -.43, 1.011), (.13, .73, .11), "Oak")
        for side in (-1, 1):
            m.beam((.12, -.61, 1.063), (.12 + side * .38, -.48, 1.078), .050, "Steel", 5, .025)
            m.beam((.12 + side * .38, -.48, 1.078), (.12, -.31, 1.076), .012, "Linen", 3)
        m.beam((.12, -.49, 1.092), (.12, -.90, 1.11), .017, "CutWood", 4, .011)
        m.sockets["ProjectileFX"] = (.12, -.90, 1.11)
    if kind == "janissary":
        m.beam((-.285, -.16, .88), (.49, -.466, 1.045), .070, "CutWood", 5, .056)
        m.beam((.044, -.293, 1.034), (.77, -.57, 1.12), .048, "Iron", 6, .036)
        m.beam((.717, -.55, 1.113), (.78, -.574, 1.123), .059, "Bronze", 6)
        m.sockets["MuzzleFX"] = (.785, -.576, 1.123)


def cavalry(m, heavy):
    horse = "Shadow" if heavy else "Oak"
    barding = "Iron" if heavy else "Leather"
    flank = [(-.51, .61), (.39, .55), (.72, .84), (.63, 1.14),
             (.28, 1.22), (-.49, 1.23), (-.69, .98)]
    # The profile uses Y/Z coordinates. Orient the loops toward +X.
    m.rings([[(side * .26, y, z) for y, z in flank] for side in (-1, 1)], horse)
    for side in (-1, 1):
        for i, y in enumerate((-.48, .49)):
            x = side * .198
            knee = (x, y + (.16 if i else -.12) + side * .085, .34)
            hoof = (x * 1.04, y + side * (.13 if i else -.18), .09)
            m.beam((x, y, .84), knee, .108, horse, 5, .075)
            m.beam(knee, hoof, .076, horse, 4, .057)
            m.box((hoof[0], hoof[1] - .025, .057), (.129, .175, .114), "Timber")
    m.beam((0, -.51, .94), (0, -.89, 1.55), .238, horse, 6, .153)
    m.beam((0, -.85, 1.53), (0, -1.14, 1.32), .167, horse, 6, .106)
    for side in (-1, 1):
        m.beam((side * .084, -.819, 1.59), (side * .118, -.81, 1.76), .050, horse, 4, .013)
    m.beam((0, .62, 1.08), (0, .97, .58), .105, "Timber", 5, .048)
    m.beam((0, -.637, 1.26), (0, -.782, 1.63), .097, "Timber", 5, .073)
    m.box((0, -.023, 1.215), (.588, .74, .113), FACTION)
    for side in (-1, 1):
        m.box((side * .287, -.024, 1.064), (.067, .68, .29), FACTION)
        m.beam((side * .206, 0, 1.31), (side * .305, -.056, 1.0), .082, barding, 5, .062)
    m.loft((0, -.04, 1.24), [(0, .34, .31), (.40, .46, .29),
                            (.50, .34, .26)], barding if heavy else "Cloth", .17)
    m.beam((0, -.04, 1.70), (0, -.05, 1.98), .125, "Skin", 6, .106)
    m.lathe((0, -.05, 1.85), [(0, .16), (.15, .17), (.20, .10)],
            "Steel" if heavy else "Leather", 7)
    m.beam((.17, -.04, 1.61), (.34, -.22, 1.46), .086, barding, 5, .053)
    m.beam((-.17, -.04, 1.61), (-.32, -.24, 1.47), .078, barding, 5, .052)
    if heavy:
        shield(m, -.33, -.29, 1.42, .41, .54)
        m.beam((.34, .62, 1.51), (.34, -1.48, 1.39), .041, "CutWood", 5, .024)
        m.beam((.34, -1.18, 1.41), (.34, -1.61, 1.383), .077, "Steel", 4, .009)
        m.beam((0, -.11, 2.003), (0, .078, 2.105), .068, FACTION, 4, .044)
        m.beam((0, -1.08, 1.41), (0, -.92, 1.53), .157, "Iron", 5, .17)
    else:
        sword(m, (.34, -.22, 1.46), (.59, -.62, 1.89))
        m.faction_sign(-.22, -.226, 1.48, .25, .34)


def wheel(m, position, radius, axis="x", solid=False, rim="Iron"):
    # Octagonal rim, a central boss, and four diametrical spokes on the cannon.
    x, y, z = position
    sides = 8

    def point(depth, a, b):
        return (x + depth, y + a, z + b) if axis == "x" else (x + a, y - depth, z + b)

    width = .13 if solid else .098
    if solid:
        m.beam(point(-width / 2, 0, 0), point(width / 2, 0, 0), radius, rim, sides)
        m.beam(point(-width * .56, 0, 0), point(width * .58, 0, 0), radius * .83, "Oak", sides)
    else:
        loops = []
        for depth, r in ((-width / 2, radius * .74), (-width / 2, radius),
                         (width / 2, radius), (width / 2, radius * .74),
                         (-width / 2, radius * .74)):
            loops.append([point(depth, r * math.cos(i * TAU / sides), r * math.sin(i * TAU / sides))
                          for i in range(sides)])
        m.rings(loops, rim, caps=False)
        for i in range(3):
            a = i * math.pi / 3
            m.beam(point(0, -radius * .77 * math.cos(a), -radius * .77 * math.sin(a)),
                   point(0, radius * .77 * math.cos(a), radius * .77 * math.sin(a)),
                   radius * .11, "CutWood", 4, caps=False)
    m.beam(point(-width, 0, 0), point(width, 0, 0), radius * .23, "Bronze", 6)


def ram(m, ironclad):
    shell, bands = (("Iron", "Steel") if ironclad else ("Oak", "Timber"))
    w, half, h = (.78, 1.10, 1.14) if ironclad else (.69, .97, 1.03)
    for x in (-w + .08, w - .08):
        for y in (-.66, .66):
            wheel(m, (x, y, .32), .32, solid=True, rim=bands)
    m.box((0, 0, .47), (w * 1.65, half * 1.8, .22), "Timber")
    for x in (-w * .78, w * .78):
        m.box((x, 0, .75), (.10, half * 1.9, .53), shell)
    footprint = [(-w, h - .22), (w, h - .22), (w, h),
                 (.49 * w, h + .30), (0, h + .55),
                 (-.49 * w, h + .30), (-w, h)]
    m.along_y(-half, half, footprint, shell)
    for y in (-half * .82, 0, half * .82):
        for a, b in zip(footprint[2:], footprint[3:]):
            m.beam((a[0], y, a[1] + .022), (b[0], y, b[1] + .022), .052, bands, 4, caps=False)
    m.beam((0, half * .68, .63), (0, -half - .72, .63), .17, "CutWood", 6)
    m.beam((0, -half - .38, .63), (0, -half - .73, .63), .206, bands, 7)
    if ironclad:
        m.beam((0, -half - .68, .63), (0, -half - .89, .63), .209, "Steel", 7, .12)
        m.faction_sign(0, -half - .011, h + .07, .51, .34, "cross")
        m.box((w * .80, .01, h + .09), (.095, .80, .14), FACTION)
    else:
        m.faction_sign(0, -half - .012, h + .065, .39, .28)
        m.box((w * .80, .01, h + .065), (.085, .54, .11), FACTION)


def catapult(m):
    for x in (-.66, .66):
        for y in (-.69, .74):
            wheel(m, (x, y, .32), .32, solid=True)
        m.box((x * .84, 0, .46), (.19, 1.88, .21), "Timber")
        m.beam((x * .79, -.56, .43), (x * .78, -.11, 1.31), .094, "Oak", 4)
        m.beam((x * .79, .51, .43), (x * .78, -.11, 1.31), .096, "CutWood", 4)
    m.box((0, -.11, 1.32), (1.22, .17, .18), FACTION)
    m.beam((-.53, -.18, 1.05), (.53, -.18, 1.05), .156, "Linen", 8)
    m.beam((0, -.53, .79), (0, .55, 1.83), .11, "Oak", 4, .078)
    m.lathe((0, .55, 1.75), [(0, .137), (.14, .28), (.18, .273)], "Timber", 8)
    m.gem((0, .55, 1.95), (.34, .36, .32), "Ashlar")
    m.faction_sign(.24, -.21, 1.03, .235, .39)
    m.sockets["ProjectileFX"] = (0, .55, 2.02)


def bombard(m):
    for x in (-.86, .86):
        wheel(m, (x, -.44, .53), .53, rim="Iron")
        m.box((x * .72, -.22, .53), (.18, 1.69, .31), "Oak")
        m.beam((x * .67, .38, .68), (x * .94, 1.32, .13), .084, "Iron", 4, caps=False)
        m.box((x * .94, 1.33, .10), (.24, .36, .17), "Timber")
    m.box((0, -.31, .49), (1.38, .44, .22), "Timber")
    m.beam((0, .91, .89), (0, .53, .99), .261, "Bronze", 8, .38)
    m.beam((0, .65, .97), (0, -1.48, 1.21), .349, "Bronze", 10, .317, caps=False)
    for y, r in ((.56, .405), (.15, .371), (-.34, .36), (-.82, .357), (-1.33, .37)):
        z = 1.044 - .114 * y
        m.beam((0, y + .035, z - .004), (0, y - .035, z + .004),
               r, "Gold", 10, caps=False)
    muzzle = (0, -1.705, 1.239)
    m.rings([[(r * math.cos(TAU * i / 10), y, z + r * math.sin(TAU * i / 10))
              for i in range(10)] for y, z, r in ((-1.48, 1.21, .317),
                 (-1.61, 1.23, .415), (-1.71, 1.24, .415), (-1.71, 1.24, .257))],
            "Bronze", caps=False)
    m.rings([[(r * math.cos(TAU * i / 10), y, z + r * math.sin(TAU * i / 10))
              for i in range(10)] for y, z, r in ((-1.71, 1.24, .257),
                 (-1.512, 1.215, .248))], "Shadow", caps=False)
    m.beam((0, -1.501, 1.215), (0, -1.512, 1.215), .248, "Shadow", 10)
    m.faction_sign(.37, -.68, .79, .28, .44)
    m.box((.60, .43, .745), (.16, .57, .090), FACTION)
    m.sockets["MuzzleFX"] = muzzle


def hull(m, width, length, height, front_lift, back_lift, color):
    layout = [(-.15, -1), (.15, -1), (.70, -.72), (1, -.30), (1, .34),
              (.82, .70), (.47, .95), (-.47, .95), (-.82, .70),
              (-1, .34), (-1, -.30), (-.70, -.72)]

    def loop(w, l, z, lift):
        return [(x * width * w / 2, y * length * l / 2,
                 z + lift * (max(0, -y) ** 3 * front_lift + max(0, y) ** 3 * back_lift))
                for x, y in layout]

    gunwale = loop(1, 1, height, 1)
    outer = loop(.96, .988, height - .11, 1)
    inner = loop(.86, .933, height - .009, 1)
    keel = loop(.43, .80, -.22, .16)
    m.rings([keel, loop(.87, .98, .014, .60), outer], color, caps=False)
    m.add(keel, [tuple(reversed(range(len(layout))))], color)
    m.rings([outer, gunwale, inner], "CutWood", caps=False)
    m.rings([inner, loop(.74, .85, .12, 0), loop(.74, .85, .095, 0)], "Timber", caps=False)
    m.add(loop(.743, .85, .126, 0), [tuple(range(len(layout)))], "Oak")


def sail(m, w, z, h, stripes=5, slant=0):
    for i in range(stripes):
        # Individual cloth panels share the bow in the canvas. Their shared
        # edges have identical coordinates.
        panel = []
        for v in (0, .45, 1):
            for u in (i / stripes, (i + 1) / stripes):
                flare = .82 + .18 * v
                x = (u - .5) * w * flare + v * slant
                y = -.215 - .27 * math.sin(math.pi * v) * (1 - .22 * abs(2 * u - 1))
                panel.append((x, y, z + v * h + .12 * (u - .5) ** 2))
        m.add(panel, [(0, 1, 3, 2), (2, 3, 5, 4)], FACTION if i % 2 == 0 else "Linen")
    m.beam((-w * .54 + slant, -.205, z + h + .029),
           (w * .54 + slant, -.205, z + h + .029), .046, "Timber", 5)


def boat(m, kind):
    is_viking = kind == "viking_longboat"
    width, length, side, front, back = {
        "fishing_boat": (1.22, 2.48, .37, .19, .09),
        "war_galley": (1.54, 3.93, .57, .29, .18),
        "transport_ship": (2.02, 3.51, .60, .07, .16),
        "viking_longboat": (1.41, 4.34, .39, .46, .39),
    }[kind]
    hull(m, width, length, side, front, back, "Timber" if is_viking else "Oak")
    m.sockets["WakeFX"] = (0, length * .43, .02)
    if is_viking:
        dragon(m, 0, -2.14, .71, -1, 1.29)
        m.beam((0, 2.03, .64), (0, 2.32, 1.02), .093, "CutWood", 5, .046)
        m.beam((0, 2.32, 1.02), (0, 2.22, 1.24), .052, "CutWood", 5, .018)
        m.beam((0, 0, .17), (0, -.04, 2.68), .07, "Oak", 5, .045)
        sail(m, 1.76, 1.21, 1.25, stripes=7)
        for y, span in ((-.75, 1.06), (.54, 1.16), (1.11, .93)):
            m.box((0, y, .28), (span, .18, .09), "CutWood")
        for sx in (-1, 1):
            for k in range(4):
                y = -.90 + k * .62
                x = width * .41 if k in (0, 3) else width * .48
                tip = (sx * (x + .52), y + .21, .11)
                m.beam((sx * .25, y - .12, .56), tip, .032, "CutWood", 3, caps=False)
                m.add([tip, (tip[0] + sx * .18, tip[1] + .17, .05),
                       (tip[0] + sx * .29, tip[1] + .11, .05)], [(0, 1, 2)], "Linen")
        for y in (-.67, -.13, .44, .94):
            m.beam((.683, y, .40), (.77, y, .40), .19, "Timber", 6, caps=False)
            m.beam((.766, y, .40), (.797, y, .40), .165,
                   FACTION if y in (-.67, .44) else "Linen", 6)
    if kind == "fishing_boat":
        m.beam((-.07, -.15, .16), (-.07, -.15, 1.64), .045, "Timber", 5)
        m.add([(-.05, -.18, 1.61), (-.05, -.21, .72), (.76, -.15, .68),
               (.43, -.255, 1.18)], [(0, 1, 3), (1, 2, 3)], "Linen")
        m.add([(-.052, -.188, 1.61), (.29, -.231, 1.31), (-.052, -.201, 1.04)], [(0, 1, 2)], FACTION)
        barrel(m, .21, .50, .126, .16)
        m.box((-.24, .44, .28), (.25, .56, .31), "CutWood")
        m.beam((-.29, .57, .42), (-.91, .94, .11), .042, "Oak", 4, .061)
    if kind == "war_galley":
        m.box((0, -.97, .39), (1.12, .91, .49), "Timber")
        m.box((0, -.97, .66), (1.29, .98, .14), "CutWood")
        m.beam((0, -1.52, .25), (0, -2.11, .20), .15, "Bronze", 4, .035)
        m.beam((0, 0, .18), (0, 0, 2.73), .061, "Timber", 5)
        sail(m, 1.45, 1.32, 1.09, stripes=3, slant=.27)
        for sx in (-1, 1):
            for k in range(3):
                y = -.59 + k * .64
                m.beam((sx * .37, y, .57), (sx * 1.17, y + .31, .09),
                       .043, "CutWood", 4, .067, caps=False)
                m.box((sx * .71, y, .59), (.13, .25, .15), "Steel")
        m.faction_sign(0, -1.47, .59, .39, .35)
    if kind == "transport_ship":
        for x in (-.83, .83):
            m.box((x, .17, .59), (.18, 1.73, .57), "Oak")
            m.box((x, .17, .89), (.24, 1.78, .087), FACTION)
            for y in (-.58, .16, .89):
                m.box((x, y, .68), (.23, .122, .42), "Timber")
        m.box((0, -1.36, .43), (.91, .93, .14), "CutWood")
        for x in (-.45, .45):
            m.beam((x, -.97, .39), (x * .85, -1.83, .30), .049, "Timber", 4)
        for y in (-.85, -.67, -.45, -.24, -.02, .19):
            m.box((0, y, .244), (1.37, .18, .16), "CutWood")
        m.box((0, 1.13, .60), (1.24, .83, .75), "Timber")
        roof(m, 0, 1.13, .95, 1.41, .92, .50, "Terracotta", "TileLight")
        m.faction_sign(0, .66, .78, .48, .34)


def roster():
    def spec(key, title, category, builder, *args, civ="shared"):
        return key, title, category, builder, args, civ

    yield spec("terraced_cliff", "Terraced Cliff", "environment", cliff)
    for key, title in (("pine", "Pine"), ("oak", "Oak"), ("cherry", "Cherry")):
        yield spec(f"{key}_tree", f"{title} Tree", "environment", tree, key)
    yield spec("gold_ore", "Gold Ore", "environment", ore, True)
    yield spec("metal_ore", "Metal Ore", "environment", ore, False)
    yield spec("wheat_farm", "Wheat Farm", "environment", wheat_farm)
    for key, title in (("house", "House"), ("barracks", "Barracks"),
                       ("shooting_range", "Shooting Range"), ("stable", "Stable"),
                       ("siege_workshop", "Siege Workshop"), ("market", "Market"),
                       ("storage", "Storage"), ("shipyard", "Shipyard / Dock")):
        yield spec(key, title, "buildings", buildings, key)
    for stone in (False, True):
        prefix = "stone" if stone else "wooden"
        for part in ("segment", "corner", "gate", "tower", "stairs"):
            yield spec(f"{prefix}_wall_{part}", f"{prefix.title()} {part.title()}",
                       "walls", wall, part, stone)
    for key in ("peasant", "spearman", "swordsman", "archer", "crossbowman"):
        yield spec(key, key.title(), "units", infantry, key)
    yield spec("light_cavalry", "Light Cavalry", "units", cavalry, False)
    yield spec("heavy_knight", "Heavy Knight", "units", cavalry, True)
    yield spec("battering_ram", "Battering Ram", "siege", ram, False)
    yield spec("catapult", "Catapult", "siege", catapult)
    for key in ("fishing_boat", "war_galley", "transport_ship"):
        yield spec(key, key.replace("_", " ").title(), "ships", boat, key)
    yield spec("teuton_keep", "Ashlar Keep", "buildings", teuton_keep, civ="teutons")
    yield spec("teuton_tower", "Bastion Tower", "buildings", teuton_tower, civ="teutons")
    yield spec("teutonic_knight", "Teutonic Knight", "units", infantry, "teutonic_knight", civ="teutons")
    yield spec("ironclad_ram", "Ironclad Ram", "siege", ram, True, civ="teutons")
    yield spec("viking_keep", "Longhouse Keep", "buildings", viking_keep, civ="vikings")
    yield spec("viking_tower", "Timber Watchtower", "buildings", viking_tower, civ="vikings")
    yield spec("viking_longboat", "Viking Longboat", "ships", boat, "viking_longboat", civ="vikings")
    yield spec("huskarl", "Huskarl", "units", infantry, "huskarl", civ="vikings")
    yield spec("ottoman_keep", "Domed Keep", "buildings", ottoman_keep, civ="ottomans")
    yield spec("ottoman_tower", "Bombard Tower", "buildings", ottoman_tower, civ="ottomans")
    yield spec("great_turkish_bombard", "Great Turkish Bombard", "siege", bombard, civ="ottomans")
    yield spec("janissary", "Janissary", "units", infantry, "janissary", civ="ottomans")
    yield spec("japanese_keep", "Tenshu Castle", "buildings", japanese_keep, civ="japanese")
    yield spec("japanese_tower", "Yagura Tower", "buildings", japanese_tower, civ="japanese")
    yield spec("samurai", "Samurai", "units", infantry, "samurai", civ="japanese")
    yield spec("yumi_archer", "Yumi Archer", "units", infantry, "yumi_archer", civ="japanese")


def model_points(model):
    yield from model.vertices
    for _, child, _ in model.children:
        yield from model_points(child)


def clear_scene():
    for obj in list(bpy.context.scene.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for mesh in list(bpy.data.meshes):
        if not mesh.users:
            bpy.data.meshes.remove(mesh)


def mesh_stats(path):
    data = path.read_bytes()
    json_length, tag = struct.unpack_from("<I4s", data, 12)
    assert data[:4] == b"glTF" and tag == b"JSON"
    gltf = json.loads(data[20:20 + json_length])
    triangles, surfaces = 0, 0
    materials = [m["name"] for m in gltf["materials"]]
    for mesh in gltf["meshes"]:
        for primitive in mesh["primitives"]:
            assert primitive.get("mode", 4) == 4
            if materials[primitive["material"]] == SURFACE:
                pbr = gltf["materials"][primitive["material"]]["pbrMetallicRoughness"]
                if "TEXCOORD_0" not in primitive["attributes"] or "baseColorTexture" not in pbr:
                    raise ValueError(f"{path.name} is missing its embedded color palette")
            triangles += gltf["accessors"][primitive["indices"]]["count"] // 3
            surfaces += 1
    return triangles, len(data), materials, surfaces


def export_models(models, output):
    manifest = {
        "schema_version": 1,
        "generator": "tools/gen_assets.py",
        "coordinates": {
            "engine_up": "+Y", "engine_forward": "+Z",
            "origin": "Ground contact at Y=0, waterline at Y=0 for ships and shipyard",
            "units": "meters",
        },
        "team_material": FACTION,
        "static_material": SURFACE,
        "static_palette": "Embedded procedural 8x8 sRGB color swatch",
        "team_colors_srgb": TEAM_COLORS,
        "vfx_script": "client/rendering/vfx/combat_vfx.gd",
        "integration": [
            "Match surface material resource_name to FactionColor on every MeshInstance3D.",
            "Duplicate that material and use set_surface_override_material so other teams retain their tint.",
            "Environment props are untinted except the owned Wheat Farm.",
            "A straight wall spans one grid cell along X. Orient its front (+Z) toward the attacker.",
            "GateLeafLeft and GateLeafRight can rotate independently about their vertical hinge axes.",
        ],
        "models": [],
    }
    for entry, geometry in models:
        key, title, category, _, _, civ = entry
        clear_scene()
        root = geometry.spawn(key)
        if category == "buildings" or (category == "walls" and not key.endswith(("segment", "corner", "stairs"))):
            if "DamageFX" not in geometry.sockets:
                apex = max(p[2] for p in model_points(geometry))
                marker = bpy.data.objects.new("DamageFX", None)
                bpy.context.scene.collection.objects.link(marker)
                marker.parent = root
                marker.location = (.14, .07, apex * .85)
        folder = output / (category if civ == "shared" else civ)
        folder.mkdir(parents=True, exist_ok=True)
        path = folder / f"{key}.glb"
        result = bpy.ops.export_scene.gltf(filepath=str(path), export_format="GLB",
                                          export_animations=False, export_cameras=False,
                                          export_lights=False, export_texcoords=True,
                                          export_yup=True)
        if "FINISHED" not in result:
            raise RuntimeError(f"Could not export {key}")
        triangles, size, materials, surfaces = mesh_stats(path)
        if (category != "environment" or key == "wheat_farm") and FACTION not in materials:
            raise ValueError(f"{key} is missing {FACTION}")
        budget = 600 if category in ("units", "siege", "ships") else 1200
        if triangles > budget:
            raise ValueError(f"{key} has {triangles} triangles (budget {budget})")
        bounds = list(zip(*(model_points(geometry))))
        record = {
            "id": key, "name": title, "civilization": civ, "category": category,
            "path": path.relative_to(output).as_posix(), "triangles": triangles,
            "bytes": size, "surfaces": surfaces,
            "faction_material": FACTION if FACTION in materials else None,
            "size_xyz": [round(max(bounds[i]) - min(bounds[i]), 3) for i in (0, 2, 1)],
            "nodes": sorted(obj.name for obj in root.children_recursive),
        }
        manifest["models"].append(record)
        print(f"MODEL {key:26s} {triangles:4d} tris {size:6d} bytes", flush=True)
    (output / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")


def studio(width, height):
    clear_scene()
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 40
    scene.cycles.use_denoising = False
    scene.cycles.adaptive_threshold = .045
    scene.cycles.adaptive_min_samples = 8
    scene.cycles.seed = 17
    scene.cycles.max_bounces = 4
    scene.render.resolution_x = width
    scene.render.resolution_y = height
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.film_transparent = True
    scene.view_settings.view_transform = "AgX"

    world = bpy.data.worlds.new("Cool sky")
    world.use_nodes = True
    background = world.node_tree.nodes.get("Background")
    background.inputs["Color"].default_value = (.64, .77, 1.0, 1.0)
    background.inputs["Strength"].default_value = .56
    scene.world = world
    light_data = bpy.data.lights.new("Afternoon sun", "SUN")
    light_data.energy = 2.65
    light_data.color = (1.0, .85, .66)
    light_data.angle = math.radians(9)
    light = bpy.data.objects.new("Afternoon sun", light_data)
    scene.collection.objects.link(light)
    light.rotation_euler = Vector((.52, .49, -1)).to_track_quat("-Z", "Y").to_euler()

    yaw = math.radians(32)
    eye = Vector((math.sin(yaw), -math.cos(yaw), 1)).normalized()
    right = Vector((math.cos(yaw), math.sin(yaw), 0))
    up = right.cross(-eye)
    camera_data = bpy.data.cameras.new("45 degree orthographic")
    camera_data.type = "ORTHO"
    camera_data.sensor_fit = "HORIZONTAL"
    camera_data.ortho_scale = width / 190
    camera = bpy.data.objects.new("45 degree orthographic", camera_data)
    scene.collection.objects.link(camera)
    camera.location = eye * 26
    camera.rotation_euler = (-eye).to_track_quat("-Z", "Y").to_euler()
    scene.camera = camera
    return scene, right, up


def tile_geometry(geometry, category, key):
    """A tabletop base for the preview, outside the exported model."""
    points = list(model_points(geometry))
    xs, ys, zs = zip(*points)
    cx = (min(xs) + max(xs)) * .5
    cy = (min(ys) + max(ys)) * .5
    w, d = max(xs) - min(xs), max(ys) - min(ys)
    display = Model()
    water = category == "ships" or key == "shipyard"
    if water:
        w += .55
        d += .59
        display.loft((cx, cy, 0), [(-.26, w * .94, d * .95), (-.14, w, d)], "Patina", .26)
        display.loft((cx, cy, 0), [(-.14, w, d), (-.025, w * .98, d * .98)], "Water", .24)
        for dx, y, span in ((-.81, -.31, .28), (.81, .13, .47), (-.74, .41, .21)):
            xi, yi = cx + dx * w / 2, cy + y * d
            display.beam((xi, yi - span / 2, -.022), (xi + .045, yi + span / 2, -.021),
                         .016, "WaterLight", 4, .010)
        return display
    # Give narrow ramparts and trees footing without widening their meshes.
    w = max(w + .44, 1.22)
    d = max(d + .44, 1.12)
    z = min(0, min(zs)) + .006
    display.loft((cx, cy, z), [(-.27, w * .96, d * .94), (-.07, w, d), (0, w, d)], "Earth", .24)
    grass = "Grass" if category != "siege" else "Sand"
    display.loft((cx, cy, z), [(-.073, w * 1.005, d * 1.005), (.006, w, d)], grass, .24)
    if category != "units" and (w > 1.62 or d > 1.62):
        for i, (dx, dy) in enumerate(((.78, -.31), (.68, -.64), (-.83, .29))):
            x, y = cx + dx * w / 2, cy + dy * d / 2
            display.gem((x, y, z + .026), (.10 + i * .021, .11, .063), "Limestone", phase=i)
    return display


def preview_model(entry, geometry, tile, right, up, size):
    from mathutils import Matrix

    key, _, category, _, _, _ = entry
    tint = tile["tint"]
    p = geometry.spawn(key)
    base_mesh = tile_geometry(geometry, category, key)
    base = base_mesh.mesh_object(f"{key}_base")
    base.parent = p
    tint_name = f"Preview {tint}"
    preview_material = bpy.data.materials.get(tint_name)
    if preview_material is None:
        preview_material = material(FACTION).copy()
        preview_material.name = tint_name
        color = linear_color(TEAM_COLORS[tint])
        preview_material.diffuse_color = color
        preview_material.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value = color
    for obj in [p, *p.children]:
        if obj.type == "MESH":
            for index, mat in enumerate(obj.data.materials):
                if mat.name == FACTION:
                    obj.data.materials[index] = preview_material

    angle = -16 if category == "ships" else 0
    if key == "great_turkish_bombard":
        angle = -8
    elif key.endswith("_wall_corner"):
        angle = 180
    rotation = math.radians(angle)
    turn = Matrix.Rotation(rotation, 3, "Z")
    points = [turn @ Vector(point) for point in [*model_points(geometry), *base_mesh.vertices]]
    h = [v.dot(right) for v in points]
    v = [pt.dot(up) for pt in points]
    cx, cy, w, ht = tile["art"]
    width, height = size
    unit_px = 190
    scale = min(w / (max(h) - min(h)), ht / (max(v) - min(v))) / unit_px
    px = (cx - width / 2) / unit_px - (max(h) + min(h)) / 2 * scale
    py = (height / 2 - cy) / unit_px - (max(v) + min(v)) / 2 * scale
    p.location = right * px + Vector((up.x, up.y, 0)) * (py / (up.x ** 2 + up.y ** 2))
    p.scale = (scale,) * 3
    p.rotation_euler.z = rotation


def sheet_layout(models, civilization):
    if civilization:
        width, height = 2380, 1760
        tile_width = 546
        tiles = []
        for i, (civ, (title, tint, description)) in enumerate(CIVS.items()):
            x = 65 + i * 568
            for row, (entry, geometry) in enumerate(item for item in models if item[0][-1] == civ):
                y, h = ((254, 610), (884, 390), (1294, 390))[row]
                tiles.append({
                    "entry": entry, "model": geometry, "box": (x, y, x + tile_width, y + h),
                    "art": (x + tile_width / 2, y + (h - 49) / 2, tile_width * .94,
                            (h - 55) * (.94 if row == 0 else .92)),
                    "tint": tint,
                })
        headers = [(65 + i * 568, 186, title, description, tint) for i, (title, tint, description) in
                   enumerate(CIVS.values())]
        return (width, height), tiles, headers

    width, height = 2420, 2200
    lookup = {entry[0]: (entry, geometry) for entry, geometry in models if entry[-1] == "shared"}
    collections = [
        ("Terrain & Resources", 183, 296, ["terraced_cliff", "pine_tree", "oak_tree", "cherry_tree",
                                         "gold_ore", "metal_ore", "wheat_farm"]),
        ("Village & Production", 505, 296, ["house", "barracks", "shooting_range", "stable",
                                           "siege_workshop", "market", "storage", "shipyard"]),
        ("Wooden Fortifications", 827, 281, [f"wooden_wall_{p}" for p in ("segment", "corner", "gate", "tower", "stairs")]),
        ("Stone Fortifications", 1134, 281, [f"stone_wall_{p}" for p in ("segment", "corner", "gate", "tower", "stairs")]),
        ("Infantry", 1441, 285, ["peasant", "spearman", "swordsman", "archer", "crossbowman",
                                  "light_cavalry", "heavy_knight"]),
        ("Siege & Fleet", 1752, 372, ["battering_ram", "catapult", "fishing_boat", "war_galley", "transport_ship"]),
    ]
    tiles = []
    headers = []
    margin, gap = 62, 12
    for title, y, total_h, keys in collections:
        title = "Infantry & Cavalry" if title == "Infantry" else title
        headers.append((margin, y, title, None, None))
        w = (width - 2 * margin - (len(keys) - 1) * gap) / len(keys)
        row_y, h = y + 45, total_h - 45
        for i, key in enumerate(keys):
            x = margin + i * (w + gap)
            entry, geometry = lookup[key]
            tiles.append({
                "entry": entry, "model": geometry, "box": (x, row_y, x + w, row_y + h),
                "art": (x + w / 2, row_y + (h - 37) / 2, w * .93, (h - 46) * .94),
                "tint": "Blue",
            })
    return (width, height), tiles, headers


def sheet_labels(size, tiles, headers, civilization):
    from PIL import Image, ImageDraw, ImageFont

    image = Image.new("RGBA", size, "#ede9df")
    draw = ImageDraw.Draw(image)
    width, height = size
    colors = {"Red": "#f1e2dc", "Blue": "#e2e8ed", "Gold": "#f2e9d5", "Emerald": "#deebe1"}

    def font(sz, typeface="body"):
        files = {
            "body": "/usr/share/fonts/truetype/lato/Lato-Bold.ttf",
            "title": "/usr/share/fonts/opentype/urw-base35/NimbusRoman-Bold.otf",
            "copy": "/usr/share/fonts/truetype/lato/Lato-Regular.ttf",
        }
        try:
            return ImageFont.truetype(files[typeface], sz)
        except OSError:
            return ImageFont.load_default(size=sz)

    ink, muted = "#233638", "#4b605c"
    draw.rectangle((0, 0, width, 151), fill="#203538")
    draw.text((64, 33), "WARGAME", fill="#e9ca89", font=font(27), stroke_width=0)
    label = "Civilizations" if civilization else "Shared roster"
    draw.text((62, 62), label, fill="#fff3d6", font=font(74, "title"))
    draw.text((width - 65, 73), "ASSET ATLAS  /  45° RTS VIEW", anchor="rm",
              fill="#ead7b5", font=font(25))
    for x, y, title, description, tint in headers:
        if tint:
            draw.rounded_rectangle((x, y + 3, x + 26, y + 30), radius=6, fill=TEAM_COLORS[tint])
            draw.text((x + 37, y - 3), title, font=font(38, "title"), fill=ink)
            draw.text((x + 38, y + 39), description, font=font(20, "copy"), fill=muted)
        else:
            draw.text((x, y), title, font=font(29), fill=ink)
    for tile in tiles:
        x0, y0, x1, y1 = tile["box"]
        title = tile["entry"][1]
        tint = tile["tint"]
        fill = colors[tint] if civilization else "#e2e9e5" if tile["entry"][2] == "ships" else "#f5f0e3"
        draw.rounded_rectangle((x0, y0, x1, y1), radius=15, fill=fill, outline="#c9c9bd", width=2)
        strip_h = 55 if civilization else 42
        draw.line((x0 + 14, y1 - strip_h, x1 - 14, y1 - strip_h), fill="#b9c3b8", width=1)
        draw.text(((x0 + x1) / 2, y1 - strip_h / 2 + 1), title, font=font(30 if civilization else 23),
                  fill=ink, anchor="mm")
    draw.line((64, height - 56, width - 64, height - 56), fill="#bbc0b3", width=2)
    footer = ("Neutral armor and roof colors pair with interchangeable faction accents"
              if civilization else "Blue faction accents shown on owned buildings, units and ships")
    draw.text((65, height - 26), footer, font=font(22, "copy"), fill=muted, anchor="lm")
    return image


def render_previews(models, output):
    from PIL import Image

    output.mkdir(parents=True, exist_ok=True)
    for civilization, filename in ((True, "assets-civs-showcase.png"), (False, "assets-shared-roster.png")):
        size, tiles, headers = sheet_layout(models, civilization)
        scene, right, up = studio(*size)
        for tile in tiles:
            preview_model(tile["entry"], tile["model"], tile, right, up, size)
        temp = output / (".render-" + filename)
        scene.render.filepath = str(temp)
        bpy.ops.render.render(write_still=True)
        labels = sheet_labels(size, tiles, headers, civilization)
        with Image.open(temp) as render:
            result = Image.alpha_composite(labels, render.convert("RGBA"))
            result.convert("RGB").save(output / filename, compress_level=8)
        temp.unlink()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path,
                        default=Path(__file__).resolve().parents[1] / "client/assets/models")
    parser.add_argument("--preview-dir", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    models = []
    for entry in roster():
        geometry = Model()
        entry[3](geometry, *entry[4])
        models.append((entry, geometry))
    export_models(models, args.output_dir.resolve())
    if args.preview_dir:
        render_previews(models, args.preview_dir.resolve())


if __name__ == "__main__":
    main()
