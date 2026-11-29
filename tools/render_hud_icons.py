"""Render HUD thumbnails from the shipped models.

Run from any directory with:
    blender -b -t 4 --python tools/render_hud_icons.py
"""
import json
from pathlib import Path

import bpy
from mathutils import Vector

ASSETS = Path(__file__).resolve().parents[1] / "client/assets"
OUTPUT = ASSETS / "ui/icons/models"
VIEW = Vector((1, -1, 1)).normalized()


def aim(obj, point):
    obj.rotation_euler = (point - obj.location).to_track_quat("-Z", "Y").to_euler()


def add_light(name, location, power, color):
    light = bpy.data.lights.new(name, "AREA")
    light.energy = power
    light.color = color
    light.shape = "DISK"
    light.size = 5
    obj = bpy.data.objects.new(name, light)
    bpy.context.collection.objects.link(obj)
    obj.location = location
    aim(obj, Vector((0, 0, 0.4)))


def strip_render_metadata(path):
    # Blender embeds the local date and render timing in these PNG chunks.
    raw = path.read_bytes()
    unsigned = bytearray(raw[:8])
    offset = 8
    while offset < len(raw):
        length = int.from_bytes(raw[offset:offset + 4], "big")
        end = offset + length + 12
        if raw[offset + 4:offset + 8] not in (b"tEXt", b"iTXt", b"zTXt", b"eXIf"):
            unsigned.extend(raw[offset:end])
        offset = end
    path.write_bytes(unsigned)


def render(model):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=str(ASSETS / "models" / model["path"]))
    scene = bpy.context.scene
    mesh = [obj for obj in scene.objects if obj.type == "MESH"]
    corners = [obj.matrix_world @ Vector(p) for obj in mesh for p in obj.bound_box]
    low = Vector([min(p[i] for p in corners) for i in range(3)])
    high = Vector([max(p[i] for p in corners) for i in range(3)])
    center = (low + high) * 0.5
    scale = 2.7 / max(high - low)
    for obj in list(scene.objects):
        if obj.parent is None:
            obj.location = (obj.location - center) * scale
            obj.scale *= scale
    for mat in bpy.data.materials:
        if mat.name == "FactionColor":
            shader = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
            colors = {
                "teutons": (0.46, 0.034, 0.027, 1), "vikings": (0.025, 0.16, 0.39, 1),
                "ottomans": (0.015, 0.32, 0.30, 1), "japanese": (0.09, 0.24, 0.12, 1),
            }
            shader.inputs["Base Color"].default_value = colors.get(model["civilization"], (0.05, 0.16, 0.32, 1))

    camera = bpy.data.objects.new("Isometric", bpy.data.cameras.new("Isometric"))
    bpy.context.collection.objects.link(camera)
    camera.location = VIEW * 9
    aim(camera, Vector())
    camera.data.type = "ORTHO"
    inverse = camera.rotation_euler.to_matrix().transposed()
    framed = [inverse @ ((p - center) * scale) for p in corners]
    # Center on the projected extents because many pieces are asymmetric.
    left, right = min(p.x for p in framed), max(p.x for p in framed)
    bottom, top = min(p.y for p in framed), max(p.y for p in framed)
    camera.location += camera.rotation_euler.to_matrix() @ Vector(((left + right) / 2, (bottom + top) / 2, 0))
    camera.data.ortho_scale = max(right - left, top - bottom) * 1.19
    scene.camera = camera
    add_light("Key", (0, -5, 7), 670, (1.0, 0.83, 0.61))
    add_light("Fill", (4, 1, 3), 310, (0.66, 0.81, 1.0))
    add_light("Rim", (-3, 3, 5), 430, (1.0, 0.92, 0.77))
    scene.world = bpy.data.worlds.new("Ambient")
    scene.world.use_nodes = True
    scene.world.node_tree.nodes["Background"].inputs[0].default_value = (0.52, 0.60, 0.75, 1)
    scene.world.node_tree.nodes["Background"].inputs[1].default_value = 0.4
    scene.view_settings.view_transform = "AgX"
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 12
    scene.cycles.seed = 813
    scene.cycles.use_adaptive_sampling = False
    scene.cycles.use_denoising = False
    scene.render.resolution_x = 144
    scene.render.resolution_y = 144
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.color_mode = "RGBA"
    target = OUTPUT / (model["id"] + ".png")
    scene.render.filepath = str(target)
    bpy.ops.render.render(write_still=True)
    strip_render_metadata(target)


OUTPUT.mkdir(parents=True, exist_ok=True)
for entry in json.loads((ASSETS / "models/manifest.json").read_text())["models"]:
    if entry["category"] != "environment" or entry["id"] == "wheat_farm":
        render(entry)
