"""
GodBox - generador de sprites pixel-art con Blender.

Construye con primitivas un aldeano, un soldado, una oveja, un lobo, una casa
de madera, un castillo (64x64) y un árbol low-poly,
y los renderiza en vista cenital (3/4 desde arriba), 32x32 px, fondo transparente,
sin antialiasing y con contorno oscuro -> aspecto pixel-art.

También genera "máscaras" en blanco que el juego tiñe con el color del reino:
  villager_tunic.png  (túnica del aldeano)
  soldier_tunic.png   (túnica del soldado)
  house_roof.png      (tejado de la casa)
  castle_roof.png     (tejados de las torres y estandarte del castillo)

Todos los modelos miran hacia +X (derecha). El juego los voltea según la dirección.

Uso (desde la carpeta del proyecto):
  blender --background --factory-startup --python tools/blender/render_sprites.py
  blender -b --factory-startup --python tools/blender/render_sprites.py -- --out assets/sprites --size 32
"""

import math
import os
import sys

import bpy

# ---------------------------------------------------------------------------
# Parámetros
# ---------------------------------------------------------------------------

SIZE = 32                 # píxeles por lado
CAMERA_TILT_DEG = 35.0    # 0 = cenital puro; 35 = vista 3/4 desde arriba
ORTHO_SCALE = 2.3         # zona visible (unidades de Blender) para criaturas
HOUSE_ORTHO_SCALE = 2.6   # la casa necesita un poco más de margen
OUTLINE = (0.07, 0.06, 0.06)
OUTLINE_THICKNESS = 0.045  # grosor del contorno (unidades de Blender)

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DEFAULT_OUT = os.path.normpath(os.path.join(SCRIPT_DIR, "..", "..", "assets", "sprites"))


def parse_args():
    out, size = DEFAULT_OUT, SIZE
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    i = 0
    while i < len(argv):
        if argv[i] == "--out" and i + 1 < len(argv):
            out = os.path.abspath(argv[i + 1])
            i += 1
        elif argv[i] == "--size" and i + 1 < len(argv):
            size = int(argv[i + 1])
            i += 1
        i += 1
    return out, size


# ---------------------------------------------------------------------------
# Escena
# ---------------------------------------------------------------------------

def reset_scene():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.cameras):
        for item in list(block):
            block.remove(item)


def setup_render(size):
    scene = bpy.context.scene
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = size
    scene.render.resolution_y = size
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = True
    scene.render.image_settings.file_format = "PNG"
    scene.render.image_settings.color_mode = "RGBA"
    scene.view_settings.view_transform = "Standard"
    scene.display.render_aa = "OFF"            # bordes nítidos (pixel-art)

    shading = scene.display.shading
    shading.light = "STUDIO"
    shading.color_type = "MATERIAL"
    shading.show_object_outline = False
    shading.show_backface_culling = True   # necesario para el contorno "inverted hull"
    shading.show_cavity = False
    shading.show_shadows = False
    shading.show_specular_highlight = False


def setup_camera(ortho_scale):
    cam_data = bpy.data.cameras.new("SpriteCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = ortho_scale
    cam = bpy.data.objects.new("SpriteCam", cam_data)
    bpy.context.scene.collection.objects.link(cam)
    tilt = math.radians(CAMERA_TILT_DEG)
    dist = 10.0
    # La cámara mira al origen desde arriba, inclinada hacia -Y.
    cam.location = (0.0, -math.sin(tilt) * dist, math.cos(tilt) * dist + 0.35)
    cam.rotation_euler = (tilt, 0.0, 0.0)
    bpy.context.scene.camera = cam
    return cam


_materials = {}
_SMOOTH = True   # False = sombreado plano (look low-poly, usado en el árbol)


def mat(name, rgb):
    if name in _materials:
        return _materials[name]
    m = bpy.data.materials.new(name)
    m.diffuse_color = (rgb[0], rgb[1], rgb[2], 1.0)
    _materials[name] = m
    return m


def _finish(obj, material, name):
    obj.name = name
    obj.data.materials.clear()
    obj.data.materials.append(material)
    if _SMOOTH:
        bpy.ops.object.shade_smooth()
    else:
        bpy.ops.object.shade_flat()
    return obj


def add_outlines():
    """Contorno oscuro estilo pixel-art: técnica "inverted hull".
    Un Solidify con normales invertidas crea una cáscara un poco mayor; con
    backface culling solo se ve su borde, que queda como silueta oscura."""
    dark = mat("__outline", OUTLINE)
    for o in bpy.context.scene.objects:
        if o.type != "MESH":
            continue
        o.data.materials.append(dark)
        mod = o.modifiers.new("Outline", "SOLIDIFY")
        mod.thickness = OUTLINE_THICKNESS
        mod.offset = 1.0
        mod.use_flip_normals = True
        mod.use_rim = False
        mod.material_offset = len(o.data.materials) - 1


def sphere(name, loc, scale, material, segments=16):
    bpy.ops.mesh.primitive_uv_sphere_add(segments=segments, ring_count=max(segments // 2, 6),
                                         location=loc)
    o = bpy.context.active_object
    o.scale = scale
    return _finish(o, material, name)


def cylinder(name, loc, radius, depth, material, rot=(0, 0, 0), verts=12):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth,
                                        location=loc, rotation=rot)
    return _finish(bpy.context.active_object, material, name)


def cone(name, loc, r1, r2, depth, material, rot=(0, 0, 0), verts=12):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth,
                                    location=loc, rotation=rot)
    return _finish(bpy.context.active_object, material, name)


def box(name, loc, size, material, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1.0, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.scale = size
    o.name = name
    o.data.materials.clear()
    o.data.materials.append(material)
    return o


# ---------------------------------------------------------------------------
# Modelos (todos miran hacia +X)
# ---------------------------------------------------------------------------

def build_villager():
    skin = mat("skin", (0.86, 0.66, 0.50))
    tunic = mat("tunic", (0.62, 0.62, 0.66))
    pants = mat("pants", (0.30, 0.22, 0.16))
    hair = mat("hair", (0.30, 0.18, 0.08))
    parts = {}
    parts["leg_l"] = cylinder("leg_l", (0.0, 0.13, 0.22), 0.09, 0.44, pants)
    parts["leg_r"] = cylinder("leg_r", (0.0, -0.13, 0.22), 0.09, 0.44, pants)
    parts["tunic"] = cone("tunic", (0.0, 0.0, 0.70), 0.36, 0.24, 0.62, tunic)
    parts["arm_l"] = cylinder("arm_l", (0.05, 0.30, 0.72), 0.07, 0.50, skin, rot=(0.25, 0, 0))
    parts["arm_r"] = cylinder("arm_r", (0.05, -0.30, 0.72), 0.07, 0.50, skin, rot=(-0.25, 0, 0))
    parts["head"] = sphere("head", (0.03, 0.0, 1.20), (0.25, 0.25, 0.26), skin)
    parts["hair"] = sphere("hair", (-0.03, 0.0, 1.30), (0.24, 0.25, 0.17), hair)
    parts["nose"] = sphere("nose", (0.27, 0.0, 1.18), (0.05, 0.05, 0.05), skin, segments=8)
    return parts, ["tunic"]


def build_sheep():
    wool = mat("wool", (0.95, 0.94, 0.90))
    face = mat("face", (0.18, 0.17, 0.18))
    for i, (x, y) in enumerate([(0.30, 0.18), (0.30, -0.18), (-0.30, 0.18), (-0.30, -0.18)]):
        cylinder("leg%d" % i, (x, y, 0.16), 0.07, 0.32, face)
    sphere("body", (0.0, 0.0, 0.55), (0.62, 0.42, 0.36), wool)
    sphere("wool_top", (-0.05, 0.0, 0.78), (0.45, 0.32, 0.18), wool)
    sphere("head", (0.62, 0.0, 0.70), (0.20, 0.17, 0.19), face)
    sphere("ear_l", (0.55, 0.18, 0.80), (0.10, 0.05, 0.04), face, segments=8)
    sphere("ear_r", (0.55, -0.18, 0.80), (0.10, 0.05, 0.04), face, segments=8)
    return {}, []


def build_wolf():
    fur = mat("fur", (0.48, 0.48, 0.52))
    dark = mat("fur_dark", (0.28, 0.28, 0.31))
    belly = mat("belly", (0.72, 0.70, 0.68))
    for i, (x, y) in enumerate([(0.38, 0.15), (0.38, -0.15), (-0.35, 0.15), (-0.35, -0.15)]):
        cylinder("leg%d" % i, (x, y, 0.20), 0.065, 0.40, dark)
    sphere("body", (0.0, 0.0, 0.55), (0.66, 0.30, 0.28), fur)
    sphere("belly", (0.05, 0.0, 0.42), (0.50, 0.22, 0.14), belly)
    sphere("head", (0.70, 0.0, 0.78), (0.24, 0.21, 0.21), fur)
    cone("snout", (0.95, 0.0, 0.74), 0.11, 0.04, 0.28, dark, rot=(0, math.radians(90), 0), verts=10)
    cone("ear_l", (0.66, 0.12, 1.00), 0.07, 0.0, 0.20, dark, verts=6)
    cone("ear_r", (0.66, -0.12, 1.00), 0.07, 0.0, 0.20, dark, verts=6)
    cone("tail", (-0.82, 0.0, 0.66), 0.09, 0.02, 0.48, dark, rot=(0, math.radians(-65), 0), verts=10)
    return {}, []


def build_house():
    wall = mat("planks", (0.62, 0.42, 0.24))
    beam = mat("beams", (0.36, 0.22, 0.12))
    roof = mat("roof", (0.80, 0.78, 0.74))   # claro: el juego lo tiñe con el color de la aldea
    door = mat("door", (0.26, 0.15, 0.08))
    stone = mat("stone", (0.52, 0.50, 0.48))
    box("walls", (0.0, 0.0, 0.40), (1.30, 1.00, 0.80), wall)
    for i, x in enumerate([-0.66, 0.66]):
        for j, y in enumerate([-0.51, 0.51]):
            box("beam%d%d" % (i, j), (x, y, 0.40), (0.08, 0.08, 0.82), beam)
    box("door", (0.0, -0.51, 0.28), (0.26, 0.04, 0.50), door)
    box("window", (0.42, -0.51, 0.48), (0.18, 0.04, 0.16), beam)
    # Tejado a dos aguas: dos placas inclinadas que se juntan en la cumbrera (eje X).
    slope = math.radians(34)
    box("roof_a", (0.0, 0.29, 1.02), (1.60, 0.74, 0.07), roof, rot=(slope, 0, 0))
    box("roof_b", (0.0, -0.29, 1.02), (1.60, 0.74, 0.07), roof, rot=(-slope, 0, 0))
    box("ridge", (0.0, 0.0, 1.23), (1.64, 0.10, 0.08), beam)
    box("chimney", (-0.38, 0.22, 1.30), (0.16, 0.16, 0.50), stone)
    return {}, ["roof_a", "roof_b"]


def build_soldier():
    parts, _ = build_villager()
    metal = mat("metal", (0.62, 0.64, 0.68))
    wood = mat("spear_wood", (0.42, 0.28, 0.14))
    tunic = mat("tunic", (0.62, 0.62, 0.66))
    sphere("helmet", (0.0, 0.0, 1.33), (0.27, 0.27, 0.17), metal)
    box("helmet_rim", (0.0, 0.0, 1.24), (0.58, 0.58, 0.05), metal)
    cylinder("spear", (0.18, -0.36, 0.95), 0.03, 1.55, wood, rot=(math.radians(-8), 0, 0), verts=6)
    cone("spear_tip", (0.18, -0.47, 1.78), 0.06, 0.0, 0.20, metal, verts=6)
    cylinder("shield", (0.05, 0.40, 0.72), 0.26, 0.06, tunic, rot=(math.radians(90), 0, 0), verts=14)
    return parts, ["tunic", "shield"]


def build_tree():
    global _SMOOTH
    _SMOOTH = False   # low-poly: caras planas
    trunk = mat("trunk", (0.40, 0.26, 0.14))
    leaf_dark = mat("leaf_dark", (0.16, 0.40, 0.15))
    leaf_mid = mat("leaf_mid", (0.24, 0.52, 0.20))
    leaf_top = mat("leaf_top", (0.36, 0.64, 0.26))
    cylinder("trunk", (0.0, 0.0, 0.22), 0.10, 0.44, trunk, verts=6)
    cone("leaves_0", (0.0, 0.0, 0.62), 0.62, 0.0, 0.85, leaf_dark, verts=7)
    cone("leaves_1", (0.0, 0.0, 0.98), 0.48, 0.0, 0.72, leaf_mid, verts=7)
    cone("leaves_2", (0.0, 0.0, 1.30), 0.32, 0.0, 0.56, leaf_top, verts=7)
    _SMOOTH = True
    return {}, []


def build_castle():
    stone = mat("castle_stone", (0.66, 0.62, 0.56))
    stone_dark = mat("castle_stone_dark", (0.48, 0.45, 0.42))
    roof = mat("castle_roof", (0.82, 0.80, 0.76))   # el juego lo tiñe con el color del reino
    gate = mat("gate", (0.24, 0.15, 0.08))
    pole = mat("pole", (0.30, 0.22, 0.14))
    # Muralla exterior y patio.
    box("wall_front", (0.0, -0.78, 0.32), (1.70, 0.16, 0.64), stone)
    box("wall_back", (0.0, 0.78, 0.32), (1.70, 0.16, 0.64), stone)
    box("wall_left", (-0.78, 0.0, 0.32), (0.16, 1.70, 0.64), stone)
    box("wall_right", (0.78, 0.0, 0.32), (0.16, 1.70, 0.64), stone)
    box("yard", (0.0, 0.0, 0.05), (1.45, 1.45, 0.10), stone_dark)
    # Almenas.
    for k in range(-3, 4):
        x = k * 0.24
        box("cren_f%d" % k, (x, -0.78, 0.70), (0.12, 0.18, 0.12), stone)
        box("cren_b%d" % k, (x, 0.78, 0.70), (0.12, 0.18, 0.12), stone)
        box("cren_l%d" % k, (-0.78, x, 0.70), (0.18, 0.12, 0.12), stone)
        box("cren_r%d" % k, (0.78, x, 0.70), (0.18, 0.12, 0.12), stone)
    # Torreón central.
    box("keep", (0.0, 0.10, 0.70), (0.72, 0.72, 1.40), stone)
    cone("keep_roof", (0.0, 0.10, 1.66), 0.58, 0.0, 0.55, roof, rot=(0, 0, math.radians(45)), verts=4)
    # Torres en las esquinas con tejado cónico.
    roofs = ["keep_roof"]
    for i, (x, y) in enumerate([(-0.80, -0.80), (0.80, -0.80), (-0.80, 0.80), (0.80, 0.80)]):
        cylinder("tower%d" % i, (x, y, 0.55), 0.26, 1.10, stone, verts=10)
        cone("tower_roof%d" % i, (x, y, 1.32), 0.33, 0.0, 0.46, roof, verts=10)
        roofs.append("tower_roof%d" % i)
    # Puerta y estandarte.
    box("gate", (0.0, -0.87, 0.24), (0.36, 0.04, 0.46), gate)
    cylinder("pole", (0.0, 0.10, 2.10), 0.025, 0.55, pole, verts=6)
    box("banner", (0.16, 0.10, 2.22), (0.30, 0.03, 0.20), roof)
    roofs.append("banner")
    return {}, roofs


# (nombre, constructor, escala ortográfica, tamaño en píxeles o None = SIZE)
SPRITES = [
    ("villager", build_villager, ORTHO_SCALE, None),
    ("soldier", build_soldier, ORTHO_SCALE, None),
    ("sheep", build_sheep, ORTHO_SCALE, None),
    ("wolf", build_wolf, ORTHO_SCALE, None),
    ("house", build_house, HOUSE_ORTHO_SCALE, None),
    ("tree", build_tree, 1.9, None),
    ("castle", build_castle, 3.5, 64),
]

# Máscara a generar: (sprite, nombre de salida, objetos que forman la máscara)
MASKS = {
    "villager": ("villager_tunic", ["tunic"]),
    "house": ("house_roof", ["roof_a", "roof_b"]),
    "soldier": ("soldier_tunic", ["tunic", "shield"]),
    "castle": ("castle_roof", ["keep_roof", "tower_roof0", "tower_roof1", "tower_roof2",
                               "tower_roof3", "banner"]),
}


# ---------------------------------------------------------------------------
# Render
# ---------------------------------------------------------------------------

def render_to(path):
    bpy.context.scene.render.filepath = path
    bpy.ops.render.render(write_still=True)
    print("[GodBox] sprite ->", path)


def render_mask(path, mask_names):
    """Solo los objetos de la máscara, en blanco y sin contorno de los demás."""
    white = mat("__mask_white", (1.0, 1.0, 1.0))
    saved = {}
    for o in bpy.context.scene.objects:
        if o.type != "MESH":
            continue
        for m in o.modifiers:
            m.show_render = False
        if o.name in mask_names:
            saved[o.name] = list(o.data.materials)
            o.data.materials.clear()
            o.data.materials.append(white)
        else:
            o.hide_render = True
    render_to(path)
    for o in bpy.context.scene.objects:
        if o.type != "MESH":
            continue
        o.hide_render = False
        for m in o.modifiers:
            m.show_render = True
        if o.name in saved:
            o.data.materials.clear()
            for m in saved[o.name]:
                o.data.materials.append(m)


def main():
    out_dir, size = parse_args()
    os.makedirs(out_dir, exist_ok=True)
    for name, builder, ortho, own_size in SPRITES:
        reset_scene()
        _materials.clear()
        # El castillo se renderiza al doble de resolución (64 px si SIZE = 32).
        setup_render(own_size * size // SIZE if own_size else size)
        setup_camera(ortho)
        builder()
        add_outlines()
        render_to(os.path.join(out_dir, name + ".png"))
        if name in MASKS:
            mask_file, objs = MASKS[name]
            render_mask(os.path.join(out_dir, mask_file + ".png"), objs)
    print("[GodBox] listo:", out_dir)


if __name__ == "__main__":
    main()
