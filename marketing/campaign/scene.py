"""Render the environment of the campaign with Blender's Python module.

    python marketing/campaign/scene.py iphone --out FOLDER [--scale 0.25] [--look]

The scene holds one sheet of silk, a glass ribbon, and the bodies of the
devices. It never sees a raw capture. Three pictures describe it:

    scene.png     the scene with every screen black
    screens.npz   for each pixel, how much light of each screen reaches it, and
                  from which point of that screen

compose.py multiplies the captures into these, so new captures do not need a
new render, even where a screen is seen through the glass.
"""

import argparse
import math
import pathlib
import sys

import bpy
import numpy as np
from mathutils import Vector

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from layout import CARD_DEPTH, UNIT, Campaign


def linear(color: str) -> tuple[float, float, float, float]:
    """Convert a hex color from sRGB to the renderer's linear values."""
    channels = [int(color.lstrip("#")[i : i + 2], 16) / 255 for i in (0, 2, 4)]
    return (
        *(
            ((c + 0.055) / 1.055) ** 2.4 if c > 0.04045 else c / 12.92
            for c in channels
        ),
        1.0,
    )


def smooth_path(points: np.ndarray, steps: int) -> np.ndarray:
    """Return a cubic B-spline near the points, with `steps` samples a span."""
    points = np.concatenate([points[:1], points[:1], points, points[-1:], points[-1:]])
    t = np.linspace(0, 1, steps, endpoint=False)[None, :, None]
    a, b, c, d = (points[i : len(points) - 3 + i, None] for i in range(4))
    path = (
        (1 - t) ** 3 * a
        + (3 * t**3 - 6 * t**2 + 4) * b
        + (-3 * t**3 + 3 * t**2 + 3 * t + 1) * c
        + t**3 * d
    ) / 6
    return path.reshape(-1, points.shape[1])


def blur(field: np.ndarray, sigma: float) -> np.ndarray:
    """Blur a field with a Gaussian of `sigma` cells."""
    reach = int(sigma * 3)
    kernel = np.exp(-((np.arange(-reach, reach + 1) / sigma) ** 2) / 2)
    kernel /= kernel.sum()
    for axis in (0, 1):
        pad = [(reach, reach) if i == axis else (0, 0) for i in (0, 1)]
        field = np.apply_along_axis(
            np.convolve, axis, np.pad(field, pad, "edge"), kernel, "valid"
        )
    return field


def grid_mesh(name: str, points: np.ndarray, closed: bool = False):
    """Make a smooth mesh from a grid of points. `closed` joins its columns."""
    rows, columns = points.shape[:2]
    index = np.arange(rows * columns).reshape(rows, columns)
    if closed:
        index = np.concatenate([index, index[:, :1]], 1)
    faces = np.stack(
        [index[:-1, :-1], index[:-1, 1:], index[1:, 1:], index[1:, :-1]], -1
    ).reshape(-1, 4)
    mesh = bpy.data.meshes.new(name)
    mesh.vertices.add(rows * columns)
    mesh.vertices.foreach_set("co", points.astype("f").ravel())
    mesh.loops.add(faces.size)
    mesh.loops.foreach_set("vertex_index", faces.ravel())
    mesh.polygons.add(len(faces))
    mesh.polygons.foreach_set("loop_start", np.arange(0, faces.size, 4))
    mesh.polygons.foreach_set("use_smooth", np.ones(len(faces), bool))
    mesh.update(calc_edges=True)
    return mesh


class Stage:
    """Builds the scene for a campaign."""

    def __init__(self, campaign: Campaign, samples: int, scale: float):
        self.campaign = campaign
        self.width = campaign.width / UNIT
        self.height = campaign.height / UNIT
        bpy.ops.wm.read_factory_settings(use_empty=True)
        self.scene = bpy.context.scene
        self._configure(samples, scale)
        self.glass = self._glass_material()
        self._add_camera()
        self._add_silk()
        self._add_ribbon()
        self.screens = [self._add_item(item) for item in campaign.items]
        self._add_lights()
        self._add_reflections()

    # --- Renderer

    def _configure(self, samples: int, scale: float) -> None:
        scene = self.scene
        scene.render.engine = "CYCLES"
        preferences = bpy.context.preferences.addons["cycles"].preferences
        for backend in ("METAL", "OPTIX", "CUDA", "HIP"):
            try:
                preferences.compute_device_type = backend
            except TypeError:
                continue
            preferences.get_devices()
            break
        gpus = [d for d in preferences.devices if d.type != "CPU"]
        for device in preferences.devices:
            device.use = device in gpus
        cycles = scene.cycles
        cycles.device = "GPU" if gpus else "CPU"
        cycles.samples = samples
        cycles.use_denoising = True
        cycles.denoising_use_gpu = bool(gpus)
        cycles.max_bounces = 16
        cycles.transmission_bounces = 14
        cycles.transparent_max_bounces = 14
        cycles.caustics_reflective = False
        cycles.caustics_refractive = False
        cycles.sample_clamp_indirect = 6
        cycles.seed = 7
        scene.render.use_persistent_data = True
        scene.render.resolution_x = round(self.campaign.width * scale)
        scene.render.resolution_y = round(self.campaign.height * scale)
        scene.view_settings.view_transform = "Standard"
        scene.view_settings.exposure = -0.13
        scene.render.film_transparent = False

    def _add_camera(self) -> None:
        camera = bpy.data.cameras.new("camera")
        camera.type = "ORTHO"
        camera.ortho_scale = max(self.width, self.height)
        holder = self._link(bpy.data.objects.new("camera", camera))
        holder.location = (self.width / 2, -12, self.height / 2)
        holder.rotation_euler = (math.pi / 2, 0, 0)
        self.scene.camera = holder

    def _link(self, thing, parent=None):
        self.scene.collection.objects.link(thing)
        thing.parent = parent
        return thing

    def _material(self, name: str, color: str, **inputs) -> bpy.types.Material:
        material = bpy.data.materials.new(name)
        material.use_nodes = True
        surface = material.node_tree.nodes["Principled BSDF"]
        surface.inputs["Base Color"].default_value = linear(color)
        for key, value in inputs.items():
            surface.inputs[key.replace("_", " ")].default_value = value
        return material

    # --- Silk

    def _depth_in_silk(self, x: np.ndarray, z: np.ndarray) -> np.ndarray:
        """Return how far each point lies inside the hem, negative outside it.

        The hem is a line across the whole panorama. A blurred distance has no
        crease in the middle of a wide piece of cloth.
        """
        cell = 0.024
        reach = 1.6
        across = np.arange(x.min(), x.max() + cell, cell)
        up = np.arange(z.min() - reach, z.max() + reach, cell)
        hem = smooth_path(np.array(self.campaign.scene["hem"], float) / UNIT, 24)
        height = self.height - np.interp(across, hem[:, 0], hem[:, 1])
        line = np.stack([across, height], 1)
        distance = np.empty((len(up), len(across)), "f")
        for row, level in enumerate(up):
            gap = (across[:, None] - line[None, :, 0]) ** 2
            distance[row] = np.sqrt((gap + (level - line[None, :, 1]) ** 2).min(1))
            distance[row] *= np.where(level < height, 1, -1)
        distance = blur(distance, 0.21 / cell)
        rows = np.array([np.interp(x[0], across, row) for row in distance])
        return np.array([np.interp(z[:, 0], up, column) for column in rows.T]).T

    def _add_silk(self) -> None:
        """Add the cloth. Its folds follow the hem, and so does its color."""
        margin = 0.9
        x = np.linspace(-margin, self.width + margin, 2600)
        z = np.linspace(-margin, self.height + margin, 720)
        x, z = np.meshgrid(x, z)
        depth = self._depth_in_silk(x, z)
        depth += 0.05 * np.sin(x * 1.7 + z * 1.1) + 0.03 * np.sin(x * 3.9 - z * 2.3)
        inside = 1 / (1 + np.exp(-(depth - 0.05) / 0.16))
        turn = depth * 4.6 + 0.9 * np.sin(x * 0.50 + z * 0.55) + x * 0.35
        turn += 0.45 * np.sin(x - z * 0.8 + 1)
        fold = np.sin(turn)
        fold += 0.42 * np.sin(turn * 2.1 + x * 0.8 + 0.5) * (0.5 + 0.5 * np.sin(x * 0.7 + z))
        fold *= 0.65 + 0.35 * np.sin(x * 0.9 + 1.3 + z * 0.5)
        crease = np.sin(turn * 4.3 + x * 1.3) * (0.5 + 0.5 * np.sin(x * 1.4 - z * 1.2))
        relief = 0.150 * fold * (0.09 + 0.91 * inside) + 0.006 * crease * inside
        mesh = grid_mesh("silk", np.stack([x, -relief, z], -1))
        # The crests are paler than the valleys, as dyed silk is.
        depth -= 0.7 * relief
        dye = np.array([stop[0] for stop in self.campaign.scene["dye"]]) / UNIT
        values = mesh.attributes.new("dye", "FLOAT", "POINT").data
        span = np.clip((depth - dye[0]) / (dye[-1] - dye[0]), 0, 1)
        values.foreach_set("value", span.ravel().astype("f"))
        self._link(bpy.data.objects.new("silk", mesh))

        silk = self._material(
            "silk",
            "#FFFFFF",
            Roughness=0.36,
            Specular_IOR_Level=0.28,
            Specular_Tint=linear("#8DB8FF"),
            Sheen_Weight=0.18,
            Sheen_Roughness=0.45,
            Sheen_Tint=linear("#5C97FF"),
            # Part of the light comes from within, which keeps the pale areas
            # luminous and leaves the folds and shadows visible.
            Emission_Strength=0.30,
        )
        nodes, links = silk.node_tree.nodes, silk.node_tree.links
        source = nodes.new("ShaderNodeAttribute")
        source.attribute_name = "dye"
        ramp = nodes.new("ShaderNodeValToRGB")
        ramp.color_ramp.interpolation = "B_SPLINE"
        while len(ramp.color_ramp.elements) < len(dye):
            ramp.color_ramp.elements.new(0.5)
        for element, place, stop in zip(
            ramp.color_ramp.elements, dye, self.campaign.scene["dye"]
        ):
            element.position = (place - dye[0]) / (dye[-1] - dye[0])
            element.color = linear(stop[1])
        links.new(source.outputs["Fac"], ramp.inputs[0])
        for name in ("Base Color", "Emission Color"):
            links.new(ramp.outputs[0], nodes["Principled BSDF"].inputs[name])
        mesh.materials.append(silk)

    # --- Glass

    def _glass_material(self) -> bpy.types.Material:
        glass = self._material(
            "glass",
            "#F2F8FF",
            Transmission_Weight=1.0,
            Roughness=0.012,
            IOR=1.34,
            Coat_Weight=0.35,
            Coat_Roughness=0.0,
        )
        nodes, links = glass.node_tree.nodes, glass.node_tree.links
        # Light passes through on its way to the wall, so the stroke casts a
        # tinted shadow and not a solid one.
        path = nodes.new("ShaderNodeLightPath")
        clear = nodes.new("ShaderNodeBsdfTransparent")
        clear.inputs[0].default_value = linear("#A9C9FF")
        choice = nodes.new("ShaderNodeMixShader")
        links.new(path.outputs["Is Shadow Ray"], choice.inputs[0])
        links.new(nodes["Principled BSDF"].outputs[0], choice.inputs[1])
        links.new(clear.outputs[0], choice.inputs[2])
        output = nodes["Material Output"]
        links.new(choice.outputs[0], output.inputs["Surface"])
        tint = nodes.new("ShaderNodeVolumeAbsorption")
        tint.inputs["Color"].default_value = linear("#66BFFF")
        tint.inputs["Density"].default_value = 1.7
        links.new(tint.outputs[0], output.inputs["Volume"])
        return glass

    def _add_ribbon(self) -> None:
        """Add a flat band of glass that turns as it crosses the panorama."""
        points = self.campaign.scene["ribbon"]
        path = smooth_path(np.array(points, float), 48)
        center = np.stack(
            [path[:, 0] / UNIT, -path[:, 2], self.height - path[:, 1] / UNIT], 1
        )
        ahead = np.gradient(center, axis=0)
        ahead /= np.linalg.norm(ahead, axis=1, keepdims=True)
        # At a turn of 0 degrees the flat side faces the camera.
        toward = np.array([0.0, -1.0, 0.0])
        side = np.cross(ahead, toward)
        side /= np.linalg.norm(side, axis=1, keepdims=True)
        face = np.cross(side, ahead)
        turn = np.radians(path[:, 4])[:, None]
        across = side * np.cos(turn) + face * np.sin(turn)
        normal = face * np.cos(turn) - side * np.sin(turn)
        angle = np.linspace(0, 2 * np.pi, 97)[:-1]
        c, s = np.cos(angle), np.sin(angle)
        flat = np.sign(c) * np.abs(c) ** 0.8
        thick = np.sign(s) * np.abs(s) ** 0.8
        half = path[:, 3][:, None, None] / UNIT / 2
        edge = self.campaign.scene["ribbon_thickness"] / UNIT / 2
        surface = (
            center[:, None]
            + across[:, None] * half * flat[None, :, None]
            + normal[:, None] * edge * thick[None, :, None]
        )
        mesh = grid_mesh("ribbon", surface, closed=True)
        mesh.materials.append(self.glass)
        self.ribbon = self._link(bpy.data.objects.new("ribbon", mesh))

    # --- Devices

    def _shared(self, name: str, color: str, **inputs) -> bpy.types.Material:
        return bpy.data.materials.get(name) or self._material(name, color, **inputs)

    def _place(self, item, points):
        """Turn points of a device and move them to its place in the scene."""
        placed = []
        for x, y, z in points:
            across, away, up, _ = item.turn(x * UNIT, y * UNIT, z * UNIT)
            placed.append(
                (
                    (item.x + across) / UNIT,
                    away / UNIT - item.depth,
                    self.height - (item.y - up) / UNIT,
                )
            )
        return placed

    def _add_item(self, item):
        width, height = item.width / UNIT, item.height / UNIT
        if item.shape:
            self._add_body(item, width, height)
        else:
            edge = CARD_DEPTH / 2
            self._add_slab(
                item,
                (width, height, item.radius / UNIT),
                [
                    (-edge, 0.004),
                    (-edge + 0.004, 0),
                    (edge - 0.004, 0),
                    (edge, 0.004),
                ],
                self._shared("card", "#F4F8FF", Roughness=0.5),
                power=2.0,
            )
        return self._add_screen(item)

    def _add_body(self, item, width: float, height: float) -> None:
        metal = self._shared("metal", "#C9D6EC", Metallic=1.0, Roughness=0.25)
        glass = self._shared(
            "front", "#04060B", Roughness=0.10, Coat_Weight=0.5, Coat_Roughness=0.02
        )
        depth, radius = item.shape.depth * width, item.shape.radius * width
        curve = min(0.022 * width, depth * 0.45)
        turn = [math.pi / 2 * k / 10 for k in range(11)]
        front = [
            (-depth / 2 + curve * (1 - math.cos(a)), curve * (1 - math.sin(a)))
            for a in turn
        ]
        size = (width, height, radius)
        back = [(-y, inset) for y, inset in reversed(front)]
        self._add_slab(item, size, front + back, metal)
        self._add_slab(
            item,
            size,
            [
                (-depth / 2 - 0.0030 * width, 0.0165 * width),
                (-depth / 2, 0.0145 * width),
                (-depth / 2 + 0.006 * width, 0.0145 * width),
            ],
            glass,
        )

    def _add_slab(self, item, size, levels, material, power=2.35) -> None:
        """Add a rounded plate. Each level is a depth and an inset."""
        import bmesh

        width, height, radius = size
        points, faces = [], []
        for y, inset in levels:
            ring = rounded_outline(
                width - 2 * inset, height - 2 * inset, max(radius - inset, 1e-3), power
            )
            points += [(x, y, z) for x, z in ring]
        count = len(ring)
        for level in range(len(levels) - 1):
            for i in range(count):
                j = (i + 1) % count
                a, b = level * count, (level + 1) * count
                faces.append((a + i, a + j, b + j, b + i))
        faces.append(tuple(range(count)))
        faces.append(tuple(reversed(range(len(points) - count, len(points)))))
        mesh = bpy.data.meshes.new("slab")
        mesh.from_pydata(self._place(item, points), [], faces)
        mesh.polygons.foreach_set("use_smooth", [len(f) == 4 for f in faces])
        mesh.materials.append(material)
        shape = bmesh.new()
        shape.from_mesh(mesh)
        bmesh.ops.recalc_face_normals(shape, faces=shape.faces)
        shape.to_mesh(mesh)
        shape.free()
        self._link(bpy.data.objects.new("slab", mesh))

    def _add_screen(self, item):
        width, height = item.screen[0] / UNIT, item.screen[1] / UNIT
        power = 2.35 if item.shape else 2.0
        ring = rounded_outline(width, height, item.radius / UNIT, power)
        lift = 0.0036 * item.width / UNIT if item.shape else 0.0008
        y = -item.front / UNIT - lift
        points = [(x, y, z) for x, z in ring]
        mesh = bpy.data.meshes.new("screen")
        mesh.from_pydata(
            self._place(item, points), [], [tuple(reversed(range(len(ring))))]
        )
        # Dividing by the third value in the shader gives the point of the
        # screen in correct perspective.
        place = mesh.attributes.new("place", "FLOAT_VECTOR", "POINT").data
        for corner, (x, _, z) in zip(place, points):
            factor = 1 / item.turn(x * UNIT, y * UNIT, z * UNIT)[3]
            corner.vector = (
                (x / width + 0.5) / factor,
                (0.5 - z / height) / factor,
                1 / factor,
            )
        off = self._shared("off", "#000000", Roughness=1.0, Specular_IOR_Level=0)
        mesh.materials.append(off)
        return self._link(bpy.data.objects.new("screen", mesh))

    # --- Light

    def _add_lights(self) -> None:
        """Add a key from the upper left and a faint aqua edge from below.

        The key is slightly warm because the even light is blue. Together they
        give white, and shadows stay blue.

        A sun gives every panel the same light. A lamp would fade along the
        width of the panorama.
        """
        for direction, strength, color, angle in (
            ((0.42, 0.56, -0.71), 1.80, "#FFF5E6", 16),
            ((-0.45, 0.42, 0.79), 0.8, "#5CE1E6", 10),
        ):
            light = bpy.data.lights.new("sun", "SUN")
            light.energy = strength
            light.color = linear(color)[:3]
            light.angle = math.radians(angle)
            holder = self._link(bpy.data.objects.new("sun", light))
            holder.rotation_euler = (
                Vector(direction).to_track_quat("-Z", "Y").to_euler()
            )
            # Reflections come from the studio picture below, which has softer
            # edges.
            holder.visible_glossy = False
            holder.visible_transmission = False

    def _add_reflections(self) -> None:
        """Light the scene evenly, and give glass and metal a studio to reflect."""
        width, height = 1024, 512
        turn = -((np.arange(width) + 0.5) / width - 0.5) * 2 * np.pi
        rise = ((np.arange(height) + 0.5) / height - 0.5) * np.pi
        turn, rise = np.meshgrid(np.degrees(turn), np.degrees(rise))

        def glow(at_turn, at_rise, wide, tall):
            # -90 degrees points at the camera, 0 to the right.
            away = (turn - at_turn + 180) % 360 - 180
            return np.exp(-((away / wide) ** 2) - ((rise - at_rise) / tall) ** 2)

        picture = np.zeros((height, width, 4), "f")
        for color, amount in (
            ("#5F8FE8", 0.20 + 0 * rise),
            ("#EAF2FF", 0.55 * np.clip((rise + 20) / 110, 0, 1)),
            ("#FFFFFF", 7.5 * glow(-122, 47, 42, 8.5)),
            ("#FFFFFF", 1.3 * glow(-120, 44, 70, 22)),
            ("#7FE3FF", 3.0 * glow(-60, -38, 46, 4.5)),
        ):
            picture += amount[..., None] * np.array(linear(color), "f")
        # Deep blue at both sides draws the edges of the glass on a pale wall.
        sides = np.clip(glow(0, 0, 24, 200) + glow(180, 0, 24, 200), 0, 1)[..., None]
        picture += sides * (0.45 * np.array(linear("#2C9DF5"), "f") - picture)
        picture[..., 3] = 1
        image = bpy.data.images.new("studio", width, height, float_buffer=True)
        image.colorspace_settings.name = "Linear Rec.709"
        image.pixels.foreach_set(picture.ravel())
        image.pack()

        world = bpy.data.worlds.new("world")
        world.use_nodes = True
        self.scene.world = world
        nodes, links = world.node_tree.nodes, world.node_tree.links
        even = nodes["Background"]
        even.inputs[0].default_value = linear("#B4CEFA")
        even.inputs[1].default_value = 0.43
        studio = nodes.new("ShaderNodeBackground")
        source = nodes.new("ShaderNodeTexEnvironment")
        source.image = image
        links.new(source.outputs[0], studio.inputs[0])
        path = nodes.new("ShaderNodeLightPath")
        choice = nodes.new("ShaderNodeMixShader")
        links.new(path.outputs["Is Diffuse Ray"], choice.inputs[0])
        links.new(studio.outputs[0], choice.inputs[1])
        links.new(even.outputs[0], choice.inputs[2])
        links.new(choice.outputs[0], nodes["World Output"].inputs[0])

    # --- Pictures

    def render(self, path: pathlib.Path) -> None:
        self.scene.render.filepath = str(path)
        bpy.ops.render.render(write_still=True)

    def save_screens(self, path: pathlib.Path) -> None:
        """Trace how each pixel sees the screens, straight or through the glass.

        `tint` holds the light that arrives from any screen. The other layers
        split it by screen: screens next to each other shine in different
        channels, so a pixel that shows two of them stays clear. `share` counts
        every view of a screen, and `direct` only the views past the glass.
        Dividing `across` or `down` by `share` gives the point of the screen.
        """
        self.scene.cycles.use_denoising = False
        self.scene.cycles.samples = 128
        self.scene.view_settings.view_transform = "Raw"
        self.scene.view_settings.exposure = 0
        settings = self.scene.render.image_settings
        settings.file_format = "OPEN_EXR"
        settings.color_depth = "32"
        glass = self.glass.node_tree.nodes["Principled BSDF"].inputs
        glass["Roughness"].default_value = 0
        dark = self._darken()
        layers = {}
        for name in ("tint", "share", "across", "down", "direct"):
            kind = "share" if name == "direct" else name
            for number, screen in enumerate(self.screens):
                screen.data.materials[0] = self._shine(kind, number % 3)
            if name == "direct":
                self.ribbon.data.materials[0] = dark
            picture = path.with_name(f"{name}.exr")
            self.render(picture)
            image = bpy.data.images.load(str(picture))
            values = np.empty(image.size[0] * image.size[1] * 4, "f")
            image.pixels.foreach_get(values)
            values = values.reshape(image.size[1], image.size[0], 4)[::-1, :, :3]
            layers[name] = np.clip(values * 65535, 0, 65535).astype("u2")
            bpy.data.images.remove(image)
            picture.unlink()
        np.savez_compressed(path, **layers)

    def _darken(self) -> bpy.types.Material:
        """Turn everything dark except the screens and the glass over them."""
        dark = bpy.data.materials.new("dark")
        dark.use_nodes = True
        dark.node_tree.nodes.clear()
        for thing in self.scene.objects:
            if thing.type == "LIGHT":
                thing.hide_render = True
            elif thing.type in ("MESH", "CURVE") and thing not in self.screens:
                for slot in thing.material_slots:
                    if slot.material is not self.glass:
                        slot.material = dark
        tree = self.scene.world.node_tree
        for node in tree.nodes:
            if node.type == "BACKGROUND":
                for link in list(node.inputs[0].links):
                    tree.links.remove(link)
                node.inputs[0].default_value = (0, 0, 0, 1)
        return dark

    def _shine(self, name: str, channel: int) -> bpy.types.Material:
        """Return a material that shines white or tells the point of a screen."""
        label = f"shine {name} {channel}"
        if label in bpy.data.materials:
            return bpy.data.materials[label]
        shine = bpy.data.materials.new(label)
        shine.use_nodes = True
        nodes, links = shine.node_tree.nodes, shine.node_tree.links
        nodes.clear()
        glow = nodes.new("ShaderNodeEmission")
        output = nodes.new("ShaderNodeOutputMaterial")
        links.new(glow.outputs[0], output.inputs[0])
        if name == "tint":
            glow.inputs[0].default_value = (1, 1, 1, 1)
            return shine
        join = nodes.new("ShaderNodeCombineXYZ")
        links.new(join.outputs[0], glow.inputs[0])
        if name == "share":
            join.inputs[channel].default_value = 1
            return shine
        place = nodes.new("ShaderNodeAttribute")
        place.attribute_name = "place"
        split = nodes.new("ShaderNodeSeparateXYZ")
        ratio = nodes.new("ShaderNodeMath")
        ratio.operation = "DIVIDE"
        links.new(place.outputs["Vector"], split.inputs[0])
        links.new(split.outputs[0 if name == "across" else 1], ratio.inputs[0])
        links.new(split.outputs[2], ratio.inputs[1])
        links.new(ratio.outputs[0], join.inputs[channel])
        return shine


def rounded_outline(width, height, radius, power, steps=30):
    """Return the corner points of a rounded rectangle, counterclockwise.

    A power of 2 gives a circular corner. A larger one gives the continuous
    corner of a phone.
    """
    points = []
    for x, z, start in (
        (width / 2 - radius, height / 2 - radius, 0),
        (-width / 2 + radius, height / 2 - radius, 90),
        (-width / 2 + radius, -height / 2 + radius, 180),
        (width / 2 - radius, -height / 2 + radius, 270),
    ):
        for step in range(steps + 1):
            angle = math.radians(start + 90 * step / steps)
            c, s = math.cos(angle), math.sin(angle)
            points.append(
                (
                    x + radius * math.copysign(abs(c) ** (2 / power), c),
                    z + radius * math.copysign(abs(s) ** (2 / power), s),
                )
            )
    return points


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("design", help="iphone or ipad")
    parser.add_argument("--scale", type=float, default=1.0)
    parser.add_argument("--samples", type=int, default=128)
    parser.add_argument("--out", type=pathlib.Path, required=True)
    parser.add_argument(
        "--look", action="store_true", help="render only scene.png, for a quick look"
    )
    options = parser.parse_args()
    options.out.mkdir(parents=True, exist_ok=True)
    campaign = Campaign(options.design)
    stage = Stage(campaign, options.samples, options.scale)
    stage.render(options.out / "scene.png")
    if options.look:
        return
    stage.save_screens(options.out / "screens.npz")


if __name__ == "__main__":
    main()
