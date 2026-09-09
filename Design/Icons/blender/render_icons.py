"""Render Mosaic feature-form icons. Same camera, lights, materials.

  blender --background --python Design/Icons/blender/render_icons.py

Outputs 2048 PNG with alpha + shadow catcher into png/.
"""

from __future__ import annotations

import math
import os
import sys
from pathlib import Path

import bpy
from mathutils import Euler, Vector

ROOT = Path(__file__).resolve().parent
OUT = ROOT / "png"
BLEND = ROOT / "MosaicIcons.blend"

RES = 2048
SAMPLES = 96

# Mosaic palette
SLATE950 = (0.008, 0.010, 0.014, 1.0)
SLATE900 = (0.012, 0.018, 0.025, 1.0)
SLATE50 = (0.886, 0.910, 0.957, 1.0)
WHITE = (0.97, 0.97, 0.98, 1.0)
ACCENT = (0.067, 0.290, 0.867, 1.0)
AMBER = (0.91, 0.48, 0.055, 1.0)
GREEN = (0.078, 0.445, 0.184, 1.0)
NAVY = (0.012, 0.048, 0.165, 1.0)
STICKY = (0.90, 0.72, 0.18, 1.0)
LINE = (0.62, 0.66, 0.72, 1.0)


def srgb(c):
    return tuple(pow(max(x, 0.0), 2.2) if i < 3 else x for i, x in enumerate(c))


def clear_scene():
    if bpy.context.object and bpy.context.object.mode != "OBJECT":
        bpy.ops.object.mode_set(mode="OBJECT")
    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)
    for coll in (bpy.data.meshes, bpy.data.materials, bpy.data.cameras, bpy.data.lights, bpy.data.worlds):
        for block in list(coll):
            coll.remove(block)


def principled(name, color, roughness=0.18, metallic=0.0, transmission=0.0, ior=1.45, emission=None):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = srgb(color)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Transmission Weight" in bsdf.inputs:
        bsdf.inputs["Transmission Weight"].default_value = transmission
    elif "Transmission" in bsdf.inputs:
        bsdf.inputs["Transmission"].default_value = transmission
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = ior
    if "Coat Weight" in bsdf.inputs:
        bsdf.inputs["Coat Weight"].default_value = 0.35
        bsdf.inputs["Coat Roughness"].default_value = 0.08
    if emission:
        key = "Emission Color" if "Emission Color" in bsdf.inputs else "Emission"
        if key in bsdf.inputs:
            bsdf.inputs[key].default_value = srgb(emission)
        if "Emission Strength" in bsdf.inputs:
            bsdf.inputs["Emission Strength"].default_value = 4.0
    return mat


def assign(obj, mat):
    if obj.data.materials:
        obj.data.materials[0] = mat
    else:
        obj.data.materials.append(mat)


def bevel(obj, width=0.06, segments=6):
    m = obj.modifiers.new("Bevel", "BEVEL")
    m.width = width
    m.segments = segments
    m.limit_method = "ANGLE"
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.modifier_apply(modifier=m.name)


def shade_smooth(obj):
    mesh = obj.data
    mesh.polygons.foreach_set("use_smooth", [True] * len(mesh.polygons))
    if hasattr(mesh, "use_auto_smooth"):
        mesh.use_auto_smooth = True
        mesh.auto_smooth_angle = math.radians(60)


def cube(size, loc=(0, 0, 0), name="Cube"):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    obj.scale = size if isinstance(size, Vector) else Vector(size)
    bpy.ops.object.transform_apply(scale=True)
    return obj


def cylinder(r, depth, loc=(0, 0, 0), verts=64, name="Cyl"):
    bpy.ops.mesh.primitive_cylinder_add(radius=r, depth=depth, vertices=verts, location=loc)
    obj = bpy.context.active_object
    obj.name = name
    return obj


def uv_sphere(r, loc=(0, 0, 0), segs=32, name="Sphere"):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=r, location=loc, segments=segs, ring_count=16)
    obj = bpy.context.active_object
    obj.name = name
    shade_smooth(obj)
    return obj


def setup_studio():
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = RES
    scene.render.resolution_y = RES
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.render.image_settings.color_depth = "16"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "None"
    eevee = scene.eevee
    if hasattr(eevee, "taa_render_samples"):
        eevee.taa_render_samples = 64
    if hasattr(eevee, "use_raytracing"):
        eevee.use_raytracing = True
    if hasattr(eevee, "use_shadows"):
        eevee.use_shadows = True

    world = bpy.data.worlds.new("Studio")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes["Background"]
    bg.inputs["Color"].default_value = (0.86, 0.89, 0.93, 1)
    bg.inputs["Strength"].default_value = 0.35

    cam_data = bpy.data.cameras.new("Cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 2.35
    cam_data.clip_start = 0.01
    cam = bpy.data.objects.new("Cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    cam.location = (2.4, -2.4, 2.7)
    cam.rotation_euler = Euler((math.radians(52), 0, math.radians(45)), "XYZ")

    def lamp(name, t, loc, energy, size, color=(1, 1, 1)):
        data = bpy.data.lights.new(name, t)
        data.energy = energy
        if hasattr(data, "size"):
            data.size = size
        data.color = color
        obj = bpy.data.objects.new(name, data)
        scene.collection.objects.link(obj)
        obj.location = loc
        return obj

    key = lamp("Key", "AREA", (1.6, -1.2, 2.4), 250, 1.4, (1.0, 0.98, 0.95))
    key.rotation_euler = Euler((math.radians(50), 0, math.radians(40)), "XYZ")
    fill = lamp("Fill", "AREA", (-1.8, -0.6, 1.2), 80, 2.2, (0.85, 0.90, 1.0))
    fill.rotation_euler = Euler((math.radians(70), 0, math.radians(-50)), "XYZ")
    rim = lamp("Rim", "AREA", (-0.4, 2.0, 1.8), 120, 0.8, (0.75, 0.85, 1.0))
    rim.rotation_euler = Euler((math.radians(-40), 0, math.radians(180)), "XYZ")

    return cam


def tile(mat, w=1.0, d=1.0, h=0.20, bevel_w=0.08):
    obj = cube((w, d, h), loc=(0, 0, h / 2), name="Tile")
    bevel(obj, bevel_w, 8)
    shade_smooth(obj)
    assign(obj, mat)
    return obj


def bar(mat, size, loc):
    obj = cube(size, loc=loc, name="Bar")
    bevel(obj, min(size) * 0.35, 4)
    shade_smooth(obj)
    assign(obj, mat)
    return obj


def build_shell():
    dark = principled("Shell", SLATE900, roughness=0.12)
    glow = principled("Cursor", GREEN, roughness=0.25, emission=GREEN)
    tile(dark)
    bar(glow, (0.07, 0.28, 0.04), (-0.28, 0.28, 0.24))


def build_agent():
    dark = principled("Agent", SLATE900, roughness=0.12)
    amber = principled("Amber", AMBER, roughness=0.2, emission=AMBER)
    gray = principled("Line", LINE, roughness=0.35)
    tile(dark)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.08, location=(-0.28, 0.28, 0.26), segments=24, ring_count=12)
    dot = bpy.context.active_object
    shade_smooth(dot)
    assign(dot, amber)
    bar(gray, (0.42, 0.07, 0.03), (-0.08, -0.06, 0.24))
    bar(gray, (0.28, 0.07, 0.03), (-0.15, -0.22, 0.24))


def build_text():
    body = principled("Text", WHITE, roughness=0.16)
    gray = principled("Line", LINE, roughness=0.4)
    tile(body)
    bar(gray, (0.55, 0.08, 0.03), (0.0, 0.16, 0.24))
    bar(gray, (0.55, 0.08, 0.03), (0.0, 0.0, 0.24))
    bar(gray, (0.34, 0.08, 0.03), (-0.10, -0.16, 0.24))


def build_sticky():
    body = principled("Sticky", STICKY, roughness=0.22)
    tile(body, bevel_w=0.08)


def build_note():
    body = principled("Note", WHITE, roughness=0.18)
    gray = principled("Line", LINE, roughness=0.4)
    tile(body, w=0.92, d=1.12, h=0.12)
    for i, y in enumerate((0.28, 0.12, -0.04, -0.20)):
        bar(gray, (0.62 if i < 3 else 0.38, 0.05, 0.025), (0.0, y, 0.14))


def build_git():
    dark = principled("Git", SLATE900, roughness=0.12)
    metal = principled("Node", (0.15, 0.22, 0.32, 1), roughness=0.18, metallic=0.65)
    tile(dark)
    pts = [(-0.18, 0.22, 0.26), (0.18, 0.22, 0.26), (0.0, -0.02, 0.26), (0.0, -0.28, 0.26)]
    for p in pts:
        s = uv_sphere(0.075, p)
        assign(s, metal)
    for a, b in ((0, 2), (1, 2), (2, 3)):
        pa, pb = Vector(pts[a]), Vector(pts[b])
        mid = (pa + pb) / 2
        bpy.ops.mesh.primitive_cylinder_add(radius=0.018, depth=(pa - pb).length, location=mid)
        rod = bpy.context.active_object
        direction = pb - pa
        rod.rotation_mode = "QUATERNION"
        rod.rotation_quaternion = Vector((0, 0, 1)).rotation_difference(direction)
        assign(rod, metal)


def build_files():
    glass = principled("Folder", (0.55, 0.72, 0.92, 1), roughness=0.14)
    back = cube((1.02, 0.80, 0.10), loc=(0.0, 0.06, 0.16), name="Back")
    bevel(back, 0.05, 5)
    shade_smooth(back)
    assign(back, glass)
    tab = cube((0.44, 0.20, 0.10), loc=(-0.22, 0.52, 0.16), name="Tab")
    bevel(tab, 0.04, 4)
    shade_smooth(tab)
    assign(tab, glass)
    front = cube((1.02, 0.74, 0.10), loc=(0.0, -0.04, 0.06), name="Front")
    bevel(front, 0.05, 5)
    shade_smooth(front)
    assign(front, glass)


def build_code():
    dark = principled("Code", SLATE900, roughness=0.12)
    gray = principled("Brace", LINE, roughness=0.3)
    tile(dark)
    # two vertical slabs as a geometric brace stand-in
    bar(gray, (0.07, 0.55, 0.04), (-0.22, 0.0, 0.24))
    bar(gray, (0.07, 0.55, 0.04), (0.22, 0.0, 0.24))
    bar(gray, (0.16, 0.07, 0.04), (-0.16, 0.24, 0.24))
    bar(gray, (0.16, 0.07, 0.04), (0.16, 0.24, 0.24))
    bar(gray, (0.16, 0.07, 0.04), (-0.16, -0.24, 0.24))
    bar(gray, (0.16, 0.07, 0.04), (0.16, -0.24, 0.24))


def build_web():
    body = principled("Web", WHITE, roughness=0.16)
    accent = principled("Globe", ACCENT, roughness=0.22, metallic=0.15)
    tile(body)
    bpy.ops.mesh.primitive_uv_sphere_add(radius=0.28, location=(0, 0, 0.28), segments=32, ring_count=16)
    globe = bpy.context.active_object
    shade_smooth(globe)
    assign(globe, accent)
    ring = cylinder(0.30, 0.03, loc=(0, 0, 0.28), verts=48)
    ring.rotation_euler = Euler((math.radians(70), 0, math.radians(20)), "XYZ")
    assign(ring, principled("Ring", SLATE50, roughness=0.2))


def build_hub():
    blue = principled("Hub", ACCENT, roughness=0.14)
    white = principled("Cell", WHITE, roughness=0.18)
    disc = cylinder(0.58, 0.16, loc=(0, 0, 0.08), verts=80, name="Hub")
    shade_smooth(disc)
    assign(disc, blue)
    gap = 0.08
    s = 0.18
    for x, y in ((-1, 1), (1, 1), (-1, -1), (1, -1)):
        c = cube((s, s, 0.05), loc=(x * (s / 2 + gap / 2), y * (s / 2 + gap / 2), 0.18), name="Cell")
        bevel(c, 0.03, 4)
        shade_smooth(c)
        assign(c, white)


def build_waiting():
    dark = principled("Pill", SLATE900, roughness=0.12)
    amber = principled("Dot", AMBER, roughness=0.2, emission=AMBER)
    body = cube((1.20, 0.44, 0.16), loc=(0, 0, 0.08), name="Pill")
    bevel(body, 0.21, 8)
    shade_smooth(body)
    assign(body, dark)
    dot = uv_sphere(0.09, loc=(-0.34, 0.0, 0.20), segs=24)
    assign(dot, amber)


def build_rain():
    navy = principled("Rain", NAVY, roughness=0.14)
    drop = principled("Drop", (0.35, 0.65, 1.0, 1), roughness=0.08, transmission=0.55, emission=(0.25, 0.55, 1, 1))
    tile(navy)
    for i, (x, y, z, sc) in enumerate(((-0.18, 0.16, 0.28, 1.0), (0.05, 0.05, 0.34, 1.15), (0.22, -0.12, 0.26, 0.85))):
        s = uv_sphere(0.07 * sc, loc=(x, y, z), segs=20)
        s.scale = (0.7, 0.7, 1.6)
        bpy.ops.object.transform_apply(scale=True)
        shade_smooth(s)
        assign(s, drop)


def build_window():
    dark = principled("Win", SLATE900, roughness=0.14)
    red = principled("R", (0.86, 0.22, 0.20, 1), roughness=0.3)
    yel = principled("Y", (0.95, 0.72, 0.15, 1), roughness=0.3)
    gre = principled("G", (0.22, 0.72, 0.28, 1), roughness=0.3)
    tile(dark, w=1.15, d=0.85, h=0.12)
    bar(principled("Bar", (0.12, 0.14, 0.18, 1), roughness=0.3), (1.15, 0.14, 0.04), (0, 0.355, 0.14))
    for i, mat in enumerate((red, yel, gre)):
        d = uv_sphere(0.035, loc=(-0.42 + i * 0.10, 0.355, 0.18), segs=16)
        assign(d, mat)


def build_image():
    body = principled("Img", WHITE, roughness=0.16)
    accent = principled("Pic", ACCENT, roughness=0.25)
    tile(body)
    mountain = cube((0.55, 0.12, 0.22), loc=(0.0, -0.08, 0.22), name="Mt")
    mountain.rotation_euler = Euler((0, 0, math.radians(28)), "XYZ")
    bevel(mountain, 0.04, 3)
    assign(mountain, accent)
    sun = uv_sphere(0.09, loc=(0.22, 0.22, 0.24), segs=20)
    assign(sun, principled("Sun", AMBER, roughness=0.25, emission=AMBER))


def build_noise():
    dark = principled("Noise", SLATE900, roughness=0.12)
    line = principled("Wave", ACCENT, roughness=0.25)
    tile(dark)
    for i in range(5):
        h = 0.18 + (0.22 if i % 2 == 0 else 0.08)
        bar(line, (0.08, 0.08, h), (-0.32 + i * 0.16, 0.0, 0.10 + h / 2))


def build_mark():
    """App mark: three tiles on a grid plate, matching Design/AppIcon.png."""
    plate = principled("Plate", (0.72, 0.80, 0.90, 1), roughness=0.28)
    white = principled("T1", WHITE, roughness=0.14)
    blue = principled("T2", ACCENT, roughness=0.14)
    base = cube((1.28, 1.28, 0.10), loc=(0, 0, 0.05), name="Plate")
    bevel(base, 0.16, 8)
    shade_smooth(base)
    assign(base, plate)
    # grid ticks as thin bars
    grid = principled("Grid", (0.62, 0.72, 0.84, 1), roughness=0.4)
    for i in range(-3, 4):
        bar(grid, (1.18, 0.012, 0.004), (0, i * 0.16, 0.105))
        bar(grid, (0.012, 1.18, 0.004), (i * 0.16, 0, 0.105))
    a = cube((0.46, 0.42, 0.12), loc=(-0.24, 0.22, 0.16), name="A")
    bevel(a, 0.06, 6)
    shade_smooth(a)
    assign(a, white)
    b = cube((0.46, 0.72, 0.12), loc=(0.24, 0.08, 0.16), name="B")
    bevel(b, 0.06, 6)
    shade_smooth(b)
    assign(b, white)
    c = cube((0.86, 0.36, 0.14), loc=(0.0, -0.32, 0.18), name="C")
    bevel(c, 0.07, 6)
    shade_smooth(c)
    assign(c, blue)


ICONS = [
    ("mark", build_mark),
    ("shell", build_shell),
    ("agent", build_agent),
    ("text", build_text),
    ("sticky", build_sticky),
    ("note", build_note),
    ("git", build_git),
    ("files", build_files),
    ("code", build_code),
    ("web", build_web),
    ("hub", build_hub),
    ("waiting", build_waiting),
    ("rain", build_rain),
    ("window", build_window),
    ("image", build_image),
    ("noise", build_noise),
]


def render_one(name, builder):
    clear_scene()
    setup_studio()
    builder()
    OUT.mkdir(parents=True, exist_ok=True)
    path = OUT / f"{name}.png"
    bpy.context.scene.render.filepath = str(path)
    bpy.ops.render.render(write_still=True)
    print("wrote", path)


def main(only=None):
    names = [only] if only else [n for n, _ in ICONS]
    builders = dict(ICONS)
    for name in names:
        if name not in builders:
            raise SystemExit(f"unknown icon {name}")
        render_one(name, builders[name])
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND))
    print("blend", BLEND)


if __name__ == "__main__":
    argv = sys.argv
    only = None
    if "--" in argv:
        extra = argv[argv.index("--") + 1 :]
        if extra:
            only = extra[0]
    main(only)
