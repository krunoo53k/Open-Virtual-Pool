"""Author the Open Virtual Pool table and ball assets in Blender.

Run from the repo root, either headless:

    blender -b --python tools/blender/build_pool_assets.py

or through the live Blender MCP bridge. Everything is generated from the same
numbers the Rust core publishes in TableLayout, so the visual pockets and rails
land exactly where the physics expects them.

Coordinate convention: Blender is Z-up, Godot is Y-up. Meshes are authored in
Blender at (gx, -gz, gy) and exported OBJ with forward=-Z, up=Y, which maps
them straight back to Godot's frame without any extra in-game rotation. World-
space parts are declared in Godot coordinates (x along length, y up, z across)
and converted by `g2b` before they reach Blender.
"""

import math
import os
import random
import struct
import zlib

import bpy

SCRIPT_FILE = globals().get("__file__", os.path.join(os.getcwd(), "tools/blender/build_pool_assets.py"))
ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(SCRIPT_FILE)), "..", ".."))
ASSETS = os.path.join(ROOT, "assets")
MODELS = os.path.join(ASSETS, "models")
TEXTURES = os.path.join(ASSETS, "textures")
BLEND = os.path.join(ROOT, "tools", "blender", "pool_assets.blend")

for directory in (MODELS, TEXTURES, os.path.dirname(BLEND)):
    os.makedirs(directory, exist_ok=True)

# ---------------------------------------------------------------------------
# Geometry numbers from TableLayout / the generated table scenes.
# ---------------------------------------------------------------------------
LENGTH = 2.54
WIDTH = 1.27  # Godot z runs from -WIDTH to 0
CLOTH_THICKNESS = 0.02
SLATE_SIZE = (2.66, 0.14, 1.39)      # Godot (length, thickness, width)
SLATE_CENTRE = (1.27, -0.09, -0.635)

# The six pockets, in Godot's floor plane (x, z) with their exact physics radii.
# The drop condition in the core is: the ball's CENTRE crosses the drop line,
# one shelf_depth behind the mouth line (the chord between the two jaw tips).
#   corner: centred on the drop point (mouth + centreline*shelf_depth) with
#           radius = shelf_depth (44.45 mm). The near edge of the circle is the
#           mouth line and its centre is the drop line, so a ball sits over the
#           hole exactly when it is inside the core's pocket region, and it is
#           removed exactly when its centre reaches the hole's centre.
#   side:   shelf is only 6.35 mm, so the jaw-tip half-width (width / 2) at the
#           mouth centre is the honest opening and the drop line sits inside it.
# The outward unit vector is used to shape the chrome iron around each hole.
POCKETS = [
    (0.00951907, -0.00951907, 0.04445, (-0.70710678, 0.70710678)),   # bottom-left corner
    (2.53048093, -0.00951907, 0.04445, (0.70710678, 0.70710678)),    # bottom-right corner
    (0.00951907, -1.26048093, 0.04445, (-0.70710678, -0.70710678)),  # top-left corner
    (2.53048093, -1.26048093, 0.04445, (0.70710678, -0.70710678)),   # top-right corner
    (1.27000000, 0.00000000, 0.064262, (0.0, 1.0)),                   # bottom side
    (1.27000000, -1.27000000, 0.064262, (0.0, -1.0)),                 # top side
]

BCA = {
    0: "f2efe6",
    1: "e8c112", 2: "1648a8", 3: "c33027", 4: "5b2a86",
    5: "e05f1e", 6: "1d7a3c", 7: "7e2024", 8: "17171a",
}

# ---------------------------------------------------------------------------
# Tiny PNG writer and 5x7 digit font, so this needs no extra Python packages.
# ---------------------------------------------------------------------------
def write_png(path, width, height, pixels):
    def chunk(kind, data):
        return (struct.pack(">I", len(data)) + kind + data
                + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))

    stride = width * 4
    raw = bytearray()
    for y in range(height):
        raw.append(0)
        raw.extend(pixels[y * stride:(y + 1) * stride])
    blob = (b"\x89PNG\r\n\x1a\n"
            + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(bytes(raw), 9))
            + chunk(b"IEND", b""))
    with open(path, "wb") as handle:
        handle.write(blob)


FONT = {
    "0": ["01110", "10001", "10011", "10101", "11001", "10001", "01110"],
    "1": ["00100", "01100", "00100", "00100", "00100", "00100", "01110"],
    "2": ["01110", "10001", "00001", "00010", "00100", "01000", "11111"],
    "3": ["11110", "00001", "00001", "01110", "00001", "00001", "11110"],
    "4": ["00010", "00110", "01010", "10010", "11111", "00010", "00010"],
    "5": ["11111", "10000", "10000", "11110", "00001", "00001", "11110"],
    "6": ["00110", "01000", "10000", "11110", "10001", "10001", "01110"],
    "7": ["11111", "00001", "00010", "00100", "01000", "01000", "01000"],
    "8": ["01110", "10001", "10001", "01110", "10001", "10001", "01110"],
    "9": ["01110", "10001", "10001", "01111", "00001", "00010", "01100"],
}


def hex_rgb(value):
    return tuple(int(value[i:i + 2], 16) for i in (0, 2, 4))


def put(pixels, width, x, y, rgb):
    i = (y * width + x) * 4
    pixels[i:i + 4] = bytes((rgb[0], rgb[1], rgb[2], 255))


def draw_ellipse(pixels, width, height, cx, cy, rx, ry, rgb):
    for y in range(max(0, cy - ry), min(height, cy + ry + 1)):
        for x in range(max(0, cx - rx), min(width, cx + rx + 1)):
            if ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1.0:
                put(pixels, width, x, y, rgb)


def draw_text(pixels, width, text, cx, cy, scale, rgb):
    glyph_w, glyph_h, gap = 5 * scale, 7 * scale, 2 * scale
    total = len(text) * glyph_w + (len(text) - 1) * gap
    start_x = cx - total // 2
    start_y = cy - glyph_h // 2
    for index, char in enumerate(text):
        origin = start_x + index * (glyph_w + gap)
        for row, line in enumerate(FONT[char]):
            for col, bit in enumerate(line):
                if bit == "1":
                    for dy in range(scale):
                        for dx in range(scale):
                            x, y = origin + col * scale + dx, start_y + row * scale + dy
                            if 0 <= x < width and 0 <= y < 1024:
                                put(pixels, width, x, y, rgb)


def paint_ball(number, path):
    width, height = 512, 256
    pixels = bytearray(width * height * 4)
    rng = random.Random(1000 + number)
    body = hex_rgb(BCA.get(number, "f2efe6"))
    band = hex_rgb(BCA.get(number - 8, "f2efe6")) if number >= 9 else body
    striped = 9 <= number <= 15

    for y in range(height):
        v = y / (height - 1)
        for x in range(width):
            rgb = band if striped and abs(v - 0.5) < 0.155 else body
            speckle = int(rng.gauss(0, 2.2))
            put(pixels, width, x, y, tuple(max(0, min(255, c + speckle)) for c in rgb))

    if number != 0:
        label = str(number)
        scale = 4 if len(label) == 1 else 3
        for centre_u in (0.25, 0.75):
            cx, cy = int(centre_u * width), height // 2
            draw_ellipse(pixels, width, height, cx, cy, 46, 46, (18, 18, 18))
            draw_ellipse(pixels, width, height, cx, cy, 43, 43, (246, 244, 234))
            draw_text(pixels, width, label, cx, cy, scale, (20, 20, 22))

    write_png(path, width, height, pixels)


def paint_surface(path, seed, base, grain, mottle=0.0):
    width = height = 512
    pixels = bytearray(width * height * 4)
    rng = random.Random(seed)
    for y in range(height):
        for x in range(width):
            wave = grain * math.sin(y * 0.11 + 3.0 * math.sin(x * 0.017 + seed))
            large = mottle * math.sin(x * 0.021 + seed) * math.sin(y * 0.026 - seed)
            noise = rng.gauss(0, 3.0)
            put(pixels, width, x, y,
                tuple(max(0, min(255, int(c + wave + large + noise))) for c in base))
    write_png(path, width, height, pixels)


def paint_tray_atlas(path):
    """Six ball faces side by side, one cell per decorative ball in the tray."""
    cell, height = 96, 128
    width = cell * 6
    pixels = bytearray(width * height * 4)
    for slot in range(6):
        number = slot + 1
        body = hex_rgb(BCA[number])
        cx = slot * cell + cell // 2
        cy = height // 2
        for y in range(height):
            for x in range(slot * cell, (slot + 1) * cell):
                speckle = random.Random(500 + slot * 1000 + y * 97 + x).gauss(0, 2.0)
                put(pixels, width, x, y,
                    tuple(max(0, min(255, int(c + speckle))) for c in body))
        draw_ellipse(pixels, width, height, cx, cy, 24, 24, (20, 20, 22))
        draw_ellipse(pixels, width, height, cx, cy, 22, 22, (246, 244, 234))
        draw_text(pixels, width, str(number), cx, cy, 2, (20, 20, 22))
    write_png(path, width, height, pixels)


def paint_walnut(path):
    """Figured walnut: flowing longitudinal grain, dark pores, warm lacquer base."""
    width = height = 512
    pixels = bytearray(width * height * 4)
    rng = random.Random(11)
    for y in range(height):
        for x in range(width):
            warp = 14.0 * math.sin(y * 0.013 + 0.8 * math.sin(x * 0.009))
            rings = math.sin((x + warp) * 0.085 + 1.7 * math.sin(y * 0.021))
            fine = math.sin((x + warp * 0.4) * 0.55) * 0.35
            cathedral = 6.0 * math.sin(x * 0.012) * math.cos(y * 0.018)
            shade = 13.0 * rings + 5.0 * fine + cathedral + rng.gauss(0, 1.6)
            pore = -7.0 if rng.random() < 0.012 else 0.0
            c = shade + pore
            put(pixels, width, x, y,
                (max(0, min(255, int(66 + c * 1.20))),
                 max(0, min(255, int(38 + c * 0.72))),
                 max(0, min(255, int(22 + c * 0.42)))))
    write_png(path, width, height, pixels)


def paint_felt(path):
    """Worsted billiard cloth: tight weave and a directional nap."""
    width = height = 512
    pixels = bytearray(width * height * 4)
    rng = random.Random(7)
    for y in range(height):
        for x in range(width):
            weave = 1.6 * math.sin(x * 1.57) + 1.6 * math.sin(y * 1.57)
            nap = 2.4 * math.sin(y * 0.045 + 2.0 * math.sin(x * 0.011))
            mottle = 3.0 * math.sin(x * 0.019 + 1.1) * math.sin(y * 0.022 - 0.7)
            noise = rng.gauss(0, 2.2)
            c = weave + nap + mottle + noise
            put(pixels, width, x, y,
                (max(0, min(255, int(19 + c * 0.45))),
                 max(0, min(255, int(96 + c))),
                 max(0, min(255, int(74 + c * 0.8)))))
    write_png(path, width, height, pixels)


print("Painting textures ...")
paint_felt(os.path.join(TEXTURES, "felt.png"))
paint_walnut(os.path.join(TEXTURES, "wood.png"))
paint_surface(os.path.join(TEXTURES, "rubber.png"), 13, (18, 56, 44), 3.0, 3.0)
paint_surface(os.path.join(TEXTURES, "leather.png"), 17, (26, 23, 21), 4.0, 2.0)
paint_surface(os.path.join(TEXTURES, "pocket_dark.png"), 19, (7, 7, 8), 1.5, 0.5)
paint_surface(os.path.join(TEXTURES, "chrome.png"), 23, (224, 230, 236), 1.0, 0.5)
paint_tray_atlas(os.path.join(TEXTURES, "tray_balls.png"))
for number in range(16):
    paint_ball(number, os.path.join(TEXTURES, "ball_%02d.png" % number))

# ---------------------------------------------------------------------------
# Blender helpers. World-space parts are authored in Godot's frame.
# ---------------------------------------------------------------------------
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)


def g2b(point):
    """Godot (x, y up, z) -> Blender (x, -z, y up)."""
    return (point[0], -point[2], point[1])


def material(name, texture, roughness=0.55, metallic=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    bsdf = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    image = mat.node_tree.nodes.new("ShaderNodeTexImage")
    image.image = bpy.data.images.load(os.path.join(TEXTURES, texture))
    mat.node_tree.links.new(image.outputs["Color"], bsdf.inputs["Base Color"])
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    return mat


felt = material("Felt", "felt.png", 0.94)
wood = material("Walnut", "wood.png", 0.28)
rubber = material("Cushion rubber", "rubber.png", 0.78)
leather = material("Pocket leather", "leather.png", 0.85)
pocket_dark = material("Pocket interior", "pocket_dark.png", 0.98)
chrome = material("Polished chrome", "chrome.png", 0.16, 0.95)
ivory = material("Mother of pearl", "ball_00.png", 0.32)


def activate(objects):
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]


def unwrap(obj):
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    try:
        bpy.ops.uv.smart_project(island_margin=0.01)
    except TypeError:
        bpy.ops.uv.smart_project()
    bpy.ops.object.mode_set(mode="OBJECT")


def bevel(obj, width=0.006, segments=2):
    if not width:
        return obj
    activate([obj])
    modifier = obj.modifiers.new("Soft edges", "BEVEL")
    modifier.width = width
    modifier.segments = segments
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    return obj


def bevel_box(name, mat, bevel_width=0.04, segments=3):
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj = bpy.context.object
    obj.name = name
    if bevel_width:
        modifier = obj.modifiers.new("Soft edges", "BEVEL")
        modifier.width = bevel_width
        modifier.segments = segments
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    unwrap(obj)
    obj.data.materials.append(mat)
    return obj


def box_g(name, centre, size, mat, bevel_width=0.005, segments=2):
    """A beveled box declared in Godot coordinates."""
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj = bpy.context.object
    obj.name = name
    obj.location = g2b(centre)
    obj.dimensions = (size[0], size[2], size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    bevel(obj, bevel_width, segments)
    unwrap(obj)
    obj.data.materials.append(mat)
    return obj


def mesh_g(name, vertices, faces, mat, uvs=None, smooth=False, bevel_width=0.0):
    """Build a mesh directly from Godot-space vertices and face index tuples."""
    verts = [g2b(v) for v in vertices]
    mesh = bpy.data.meshes.new(name)
    mesh.from_pydata(verts, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    if smooth:
        for polygon in mesh.polygons:
            polygon.use_smooth = True
    uv = mesh.uv_layers.new(name="UVMap")
    if uvs is not None:
        for loop_index, coord in enumerate(uvs):
            uv.data[loop_index].uv = coord
    else:
        for polygon in mesh.polygons:
            for loop_index in polygon.loop_indices:
                v = mesh.vertices[mesh.loops[loop_index].vertex_index].co
                uv.data[loop_index].uv = (v.x * 1.5, v.y * 1.5)
    mesh.materials.append(mat)
    bevel(obj, bevel_width)
    return obj


def boolean_diff(target, cutter):
    modifier = target.modifiers.new("Cut", "BOOLEAN")
    modifier.operation = "DIFFERENCE"
    modifier.object = cutter
    activate([target])
    bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.data.objects.remove(cutter, do_unlink=True)


def cut_pockets(obj, pad=0.018, centre_y=-0.20, depth=0.85):
    """Open every pocket through a decorative part so no wood shows in the throat."""
    for gx, gz, radius, _ in POCKETS:
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=48, radius=radius + pad, depth=depth, location=g2b((gx, centre_y, gz)))
        boolean_diff(obj, bpy.context.object)
    activate([obj])


def holed_slab(name, size, centre, mat):
    """A horizontal slab with the six exact physics holes cut through it."""
    bpy.ops.mesh.primitive_cube_add(size=1)
    slab = bpy.context.object
    slab.name = name
    slab.location = g2b(centre)
    slab.dimensions = (size[0], size[2], size[1])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    for gx, gz, radius, _ in POCKETS:
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=64, radius=radius, depth=size[1] + 0.4,
            location=g2b((gx, centre[1], gz)))
        boolean_diff(slab, bpy.context.object)

    activate([slab])
    unwrap(slab)
    slab.data.materials.append(mat)
    return slab


def join_group(objects, name):
    activate(objects)
    bpy.ops.object.join()
    obj = bpy.context.object
    obj.name = name
    return obj


def triangulate(obj):
    """Break boolean-produced ngons into triangles so Godot's OBJ import cannot
    bridge a hole across the bed."""
    activate([obj])
    modifier = obj.modifiers.new("Triangulate", "TRIANGULATE")
    bpy.ops.object.modifier_apply(modifier=modifier.name)


def export(obj, filename):
    triangulate(obj)
    activate([obj])
    path = os.path.join(MODELS, filename)
    bpy.ops.wm.obj_export(
        filepath=path,
        export_selected_objects=True,
        forward_axis="NEGATIVE_Z",
        up_axis="Y",
        export_uv=True,
        export_normals=True,
        export_materials=False,
        apply_modifiers=True,
    )
    print("wrote", path)


print("Modelling table ...")
cloth = holed_slab("Cloth with six pockets", (LENGTH, CLOTH_THICKNESS, WIDTH),
                   (LENGTH / 2, -CLOTH_THICKNESS / 2, -WIDTH / 2), felt)
slate = holed_slab("Slate with six pockets", SLATE_SIZE, SLATE_CENTRE, felt)

# The rail meshes are unit boxes scaled by the pinned transforms in
# scenes/table/set_rails/. A refined bevel and a stepped outer profile give
# them a moulded edge without moving a single physics-pinned transform.
rail = bevel_box("Rail frame", wood, 0.03)

rail_halves = []
for side in (-1, 1):
    half = bevel_box("Rail half", wood, 0.03)
    half.dimensions = (0.475, 1.0, 1.0)
    half.location = (side * 0.2625, 0.0, 0.0)
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=True)
    rail_halves.append(half)
rail_split = join_group(rail_halves, "Rail frame split for side pocket")

cushion = bevel_box("Cushion segment", rubber, 0.06)
jaw = bevel_box("Jaw face", rubber, 0.05)

# The pocket throat starts at the exact hole radius at bed level and recedes
# below the cabinet so no ball can ever be seen through the far side. The
# leather facing is a flush lip with a chamfer down into the hole.
funnels = []
facings = []
for gx, gz, mouth, _ in POCKETS:
    vertices = []
    faces = []
    rings = [(0.0, mouth), (-0.05, mouth * 0.92),
             (-0.15, mouth * 0.76), (-0.30, mouth * 0.60)]
    for y, radius in rings:
        for i in range(64):
            angle = 2 * math.pi * i / 64
            vertices.append((gx + radius * math.cos(angle),
                             y, gz + radius * math.sin(angle)))
    for ring in range(len(rings) - 1):
        for i in range(64):
            a = ring * 64 + i
            b = ring * 64 + (i + 1) % 64
            faces.append((a, b, b + 64, a + 64))
    vertices.append((gx, -0.30, gz))
    centre_index = len(vertices) - 1
    for i in range(64):
        faces.append((centre_index, (i + 1) % 64, i))
    uvs = []
    for v in vertices:
        uvs.append(((math.atan2(v[2] - gz, v[0] - gx) / (2 * math.pi)) + 0.5,
                    (v[1] + 0.30) / 0.30))
    funnels.append(mesh_g("Pocket throat", vertices, faces, pocket_dark, uvs, smooth=True))

    # Flush leather lip: outer flat ring at bed level, chamfered inner edge
    # descending into the throat so the cloth/funnel join reads as finished.
    vertices = []
    faces = []
    rings = [(0.0015, mouth + 0.011), (0.0015, mouth + 0.002),
             (-0.010, mouth)]
    for y, radius in rings:
        for i in range(64):
            angle = 2 * math.pi * i / 64
            vertices.append((gx + radius * math.cos(angle),
                             y, gz + radius * math.sin(angle)))
    for ring in range(len(rings) - 1):
        for i in range(64):
            a = ring * 64 + i
            b = ring * 64 + (i + 1) % 64
            faces.append((a, b, b + 64, a + 64))
    facings.append(mesh_g("Pocket facing", vertices, faces, leather, smooth=True))

export(join_group(funnels, "Pocket throats"), "pocket_funnels.obj")
export(join_group(facings, "Pocket facings"), "pocket_facings.obj")

# ---------------------------------------------------------------------------
# Chrome rail wrap and pocket irons: a broad polished band along the outer
# rail top that flares into a sculpted collar around every pocket opening.
# The band is cut back to radius + 0.0255 and the collars reach radius + 0.028,
# so iron meets band with a small overlap and no visible seam.
# ---------------------------------------------------------------------------
chrome_parts = []
outer, inner = 0.110, 0.074
mid_out = (outer + inner) / 2
band_width = outer - inner
for centre, size in (
        ((LENGTH / 2, 0.0465, mid_out), (LENGTH + 2 * outer, 0.012, band_width)),
        ((LENGTH / 2, 0.0465, -WIDTH - mid_out), (LENGTH + 2 * outer, 0.012, band_width)),
        ((-mid_out, 0.0465, -WIDTH / 2), (band_width, 0.012, WIDTH + 2 * inner)),
        ((LENGTH + mid_out, 0.0465, -WIDTH / 2), (band_width, 0.012, WIDTH + 2 * inner))):
    strip = box_g("Chrome rail band", centre, size, chrome, 0.0025)
    cut_pockets(strip, pad=0.0255, centre_y=0.0465, depth=0.20)
    chrome_parts.append(strip)

# A stepped lower lip along the outer rail face, like the layered trim in the
# first reference photograph.
for centre, size in (
        ((LENGTH / 2, 0.032, outer - 0.003), (LENGTH + 2 * outer, 0.008, 0.006)),
        ((LENGTH / 2, 0.032, -WIDTH - outer + 0.003), (LENGTH + 2 * outer, 0.008, 0.006)),
        ((-outer + 0.003, 0.032, -WIDTH / 2), (0.006, 0.008, WIDTH + 2 * outer)),
        ((LENGTH + outer - 0.003, 0.032, -WIDTH / 2), (0.006, 0.008, WIDTH + 2 * outer))):
    lip = box_g("Chrome rail lip", centre, size, chrome, 0.0015)
    cut_pockets(lip, pad=0.0255, centre_y=0.032, depth=0.20)
    chrome_parts.append(lip)

# Sculpted pocket irons: a curved vertical collar over the outward arc of each
# opening, topped by a rounded lip flush with the chrome band.
for gx, gz, mouth, outward in POCKETS:
    half_span = math.radians(114 if mouth < 0.05 else 102)
    base_angle = math.atan2(outward[1], outward[0])
    steps = 36
    vertices = []
    faces = []
    for i in range(steps + 1):
        t = -1.0 + 2.0 * i / steps
        angle = base_angle + half_span * t
        # The iron rises to rail height at the outward corner and sweeps down
        # to bed level at the jaw tips, hugging the hole instead of standing
        # as a vertical ear beside it.
        top = 0.004 + 0.0485 * math.cos(math.pi * t / 2) ** 0.75
        for y, radius in ((-0.006, mouth), (top - 0.006, mouth),
                          (top, mouth + 0.004), (top, mouth + 0.028),
                          (top - 0.006, mouth + 0.030), (-0.006, mouth + 0.030)):
            vertices.append((gx + radius * math.cos(angle),
                             y, gz + radius * math.sin(angle)))
    stride = 6  # six profile points per angular step
    for i in range(steps):
        for ring in range(stride):
            nxt = (ring + 1) % stride
            a = i * stride + ring
            b = (i + 1) * stride + ring
            c = (i + 1) * stride + nxt
            d = i * stride + nxt
            faces.append((a, b, c, d))
    # Close the two radial ends of the collar.
    faces.append(tuple(ring for ring in range(stride)))
    faces.append(tuple(steps * stride + ring for ring in reversed(range(stride))))
    chrome_parts.append(mesh_g("Pocket iron", vertices, faces, chrome, smooth=False))

# ---------------------------------------------------------------------------
# Cabinet and legs (walnut), including the recessed aprons and ball return.
# ---------------------------------------------------------------------------
decor = []
apron = box_g("Walnut cabinet",
              (LENGTH / 2, -0.150, -WIDTH / 2),
              (LENGTH + 0.15, 0.250, WIDTH + 0.15), wood, 0.008)
cut_pockets(apron, pad=0.020, centre_y=-0.15, depth=0.40)

# Recessed panels on both long aprons and both ends, cut into the outer faces.
for z_face, direction in ((0.075, -1.0), (-WIDTH - 0.075, 1.0)):
    cutter = box_g("Panel recess", (LENGTH / 2, -0.150, z_face + direction * 0.006),
                   (1.94, 0.125, 0.020), wood, 0.002)
    boolean_diff(apron, cutter)
for x_face, direction in ((-0.075, -1.0), (LENGTH + 0.075, 1.0)):
    cutter = box_g("End recess", (x_face + direction * 0.006, -0.150, -WIDTH / 2),
                   (0.020, 0.125, 0.92), wood, 0.002)
    boolean_diff(apron, cutter)
decor.append(apron)

# Angled, tapered legs splayed outward, echoing the vintage reference.
leg_bottoms = []
for sx, sz in ((-1, 1), (1, 1), (-1, -1), (1, -1)):
    tx = 0.24 if sx < 0 else LENGTH - 0.24
    tz = -0.24 if sz > 0 else -WIDTH + 0.24
    bx = tx + sx * 0.13
    bz = tz + sz * 0.13
    top_y, bot_y = -0.250, -0.775
    top_half, bot_half = 0.075, 0.043
    vertices = []
    for y, cx, cz, half in ((top_y, tx, tz, top_half), (bot_y, bx, bz, bot_half)):
        for dx, dz in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
            vertices.append((cx + dx * half, y, cz + dz * half))
    faces = [(0, 3, 2, 1), (4, 5, 6, 7),
             (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
    decor.append(mesh_g("Angled leg", vertices, faces, wood, bevel_width=0.010))
    leg_bottoms.append((bx, bot_y, bz))

# Ball-return drawer on the near long apron, slightly pulled out.
tray_x0, tray_x1 = 0.86, 1.68
tray_z0, tray_z1 = 0.075, 0.300
tray_top, tray_bottom = -0.105, -0.205
wall = 0.014
for centre, size in (
        ((LENGTH / 2, tray_bottom, (tray_z0 + tray_z1) / 2),
         (tray_x1 - tray_x0, wall, tray_z1 - tray_z0)),
        ((tray_x0 + wall / 2, (tray_top + tray_bottom) / 2, (tray_z0 + tray_z1) / 2),
         (wall, tray_top - tray_bottom, tray_z1 - tray_z0)),
        ((tray_x1 - wall / 2, (tray_top + tray_bottom) / 2, (tray_z0 + tray_z1) / 2),
         (wall, tray_top - tray_bottom, tray_z1 - tray_z0)),
        ((LENGTH / 2, (tray_top + tray_bottom) / 2, tray_z1 - wall / 2),
         (tray_x1 - tray_x0, tray_top - tray_bottom, wall)),
        ((LENGTH / 2, (tray_top + tray_bottom) / 2, tray_z0 + wall / 2),
         (tray_x1 - tray_x0, tray_top - tray_bottom, wall))):
    decor.append(box_g("Ball return tray", centre, size, wood, 0.002))

export(join_group(decor, "Walnut cabinet and legs"), "table_frame.obj")

# ---------------------------------------------------------------------------
# Chrome feet, panel hairlines and drawer pull.
# ---------------------------------------------------------------------------
for bx, by, bz in leg_bottoms:
    bpy.ops.mesh.primitive_cylinder_add(vertices=48, radius=0.088, depth=0.016,
                                        location=g2b((bx, by - 0.008, bz)))
    foot = bpy.context.object
    foot.data.materials.append(chrome)
    unwrap(foot)
    chrome_parts.append(foot)
    bpy.ops.mesh.primitive_cylinder_add(vertices=32, radius=0.044, depth=0.028,
                                        location=g2b((bx, by + 0.014, bz)))
    collar = bpy.context.object
    collar.data.materials.append(chrome)
    unwrap(collar)
    chrome_parts.append(collar)

# Brass-dim hairlines framing the recessed apron panels.
for z_face in (0.064, -WIDTH - 0.064):
    for y in (-0.088, -0.212):
        chrome_parts.append(box_g("Panel hairline", (LENGTH / 2, y, z_face),
                                  (1.94, 0.003, 0.003), chrome, 0.0005))
    for x in (LENGTH / 2 - 0.97, LENGTH / 2 + 0.97):
        chrome_parts.append(box_g("Panel hairline", (x, -0.150, z_face),
                                  (0.003, 0.127, 0.003), chrome, 0.0005))
for x_face in (-0.064, LENGTH + 0.064):
    for y in (-0.088, -0.212):
        chrome_parts.append(box_g("End hairline", (x_face, y, -WIDTH / 2),
                                  (0.003, 0.003, 0.92), chrome, 0.0005))
    for z in (-WIDTH / 2 - 0.46, -WIDTH / 2 + 0.46):
        chrome_parts.append(box_g("End hairline", (x_face, -0.150, z),
                                  (0.003, 0.127, 0.003), chrome, 0.0005))

chrome_parts.append(box_g("Drawer pull", (LENGTH / 2, -0.155, tray_z1 + 0.008),
                          (0.22, 0.010, 0.012), chrome, 0.003))

export(join_group(chrome_parts, "Chrome trim and irons"), "chrome_trim.obj")

# ---------------------------------------------------------------------------
# Mother-of-pearl sight diamonds on the walnut rail strip next to the cushion.
# Standard 1/8-rail spacing between the corner and side pocket mouths.
# ---------------------------------------------------------------------------
sights = []
rail_mid = 0.062  # centre of the walnut strip between cushion back (0.050) and chrome (0.074)
for axis in ("long", "short"):
    span = 1.123838 if axis == "long" else 1.1062001
    base = 0.0819
    for i in (2, 4, 6):
        offset = base + span * i / 8.0
        if axis == "long":
            positions = [(offset, 0.0526, rail_mid),
                         (LENGTH - offset, 0.0526, rail_mid),
                         (offset, 0.0526, -WIDTH - rail_mid),
                         (LENGTH - offset, 0.0526, -WIDTH - rail_mid)]
        else:
            positions = [(-rail_mid, 0.0526, -offset),
                         (LENGTH + rail_mid, 0.0526, -offset)]
        for cx, cy, cz in positions:
            vertices = []
            for y in (0.0513, 0.0526):
                vertices.extend([(cx - 0.009, y, cz), (cx, y, cz - 0.006),
                                 (cx + 0.009, y, cz), (cx, y, cz + 0.006)])
            faces = [(0, 3, 2, 1), (4, 5, 6, 7),
                     (0, 1, 5, 4), (1, 2, 6, 5), (2, 3, 7, 6), (3, 0, 4, 7)]
            sights.append(mesh_g("Sight diamond", vertices, faces, ivory))
export(join_group(sights, "Sight diamonds"), "sight_diamonds.obj")

# Six balls resting in the return drawer, all in one mesh with a six-cell
# atlas so Godot needs a single material for the whole decorative rack.
BALL_RADIUS = 0.028575
tray_ball_mat = material("Tray balls", "tray_balls.png", 0.18)
tray_balls = []
for slot in range(6):
    cx = 0.97 + slot * 0.10
    cy = -0.191 + BALL_RADIUS
    cz = (0.17, 0.20, 0.18, 0.21, 0.18, 0.20)[slot]
    segments, rings = 24, 16
    vertices, faces, uvs = [], [], []
    for r in range(rings + 1):
        phi = math.pi * r / rings
        for s in range(segments):
            theta = 2 * math.pi * s / segments
            vertices.append((cx + BALL_RADIUS * math.sin(phi) * math.cos(theta),
                             cy + BALL_RADIUS * math.cos(phi),
                             cz + BALL_RADIUS * math.sin(phi) * math.sin(theta)))
    for r in range(rings):
        for s in range(segments):
            nxt = (s + 1) % segments
            a = r * segments + s
            b = r * segments + nxt
            c = (r + 1) * segments + nxt
            d = (r + 1) * segments + s
            faces.append((a, b, c, d))
            u0, u1 = (slot + s / segments) / 6, (slot + (s + 1) / segments) / 6
            v0, v1 = 1 - r / rings, 1 - (r + 1) / rings
            uvs.extend([(u0, v0), (u1, v0), (u1, v1), (u0, v1)])
    tray_balls.append(mesh_g("Tray ball", vertices, faces, tray_ball_mat,
                             uvs=uvs, smooth=True))
export(join_group(tray_balls, "Ball return balls"), "tray_balls.obj")

# A UV sphere with Blender's own unwrap; the ball textures are equirectangular.
bpy.ops.mesh.primitive_uv_sphere_add(segments=64, ring_count=32, radius=1.0)
ball = bpy.context.object
ball.name = "Ball unit sphere"
ball.data.materials.append(material("Ball sample", "ball_01.png", 0.18))

# Save an inspectable source file and export every mesh Godot consumes.
# The OBJ exporter writes world coordinates, so slabs keep their scene location.
bpy.ops.wm.save_as_mainfile(filepath=BLEND)

export(cloth, "cloth_with_holes.obj")
export(slate, "slate_with_holes.obj")
export(rail, "rail_frame.obj")
export(rail_split, "rail_frame_split.obj")
export(cushion, "cushion_segment.obj")
export(jaw, "jaw_face.obj")
export(ball, "ball_sphere.obj")

print("Pool assets built in", ASSETS)
