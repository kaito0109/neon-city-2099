"""Build bevelled, UV-mapped casino chips and export shared-texture glTF."""
from pathlib import Path
import math
import sys

import bpy

output = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
bpy.ops.object.select_all(action="SELECT")
bpy.ops.object.delete(use_global=False)
atlas = bpy.data.images.load(str(output / "neon_pearl_chip_uv.png"))
atlas.pack()
ceramic = bpy.data.materials.new("Pearl ceramic • UV atlas")
ceramic.use_nodes = True
nodes = ceramic.node_tree.nodes
shader = nodes.get("Principled BSDF")
shader.inputs["Roughness"].default_value = 0.45
texture = nodes.new("ShaderNodeTexImage")
texture.image = atlas
ceramic.node_tree.links.new(texture.outputs["Color"], shader.inputs["Base Color"])

segments = 64
rings = ((0.95, 0.0), (1.0, 0.0005), (1.0, 0.0028), (0.95, 0.0033))
for index, amount in enumerate((25, 100, 500, 1000, 5000, 10000)):
    col, row = index % 2, index // 2
    offset_x, offset_y = col * 512, row * 320
    vertices = []
    for radius_scale, z in rings:
        for step in range(segments):
            angle = step * math.tau / segments
            vertices.append((0.0195 * radius_scale * math.cos(angle),
                             0.0195 * radius_scale * math.sin(angle), z))
    faces = [tuple(reversed(range(segments))), tuple(range(3 * segments, 4 * segments))]
    for ring in range(3):
        for step in range(segments):
            a = ring * segments + step
            b = ring * segments + (step + 1) % segments
            faces.append((a, b, b + segments, a + segments))
    mesh = bpy.data.meshes.new(f"Chip {amount} UV")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    uv = mesh.uv_layers.new(name="Pearl UV")
    for poly in mesh.polygons:
        if poly.index < 2:
            center_x = offset_x + (267.5 if poly.index == 0 else 91.5)
            for li in poly.loop_indices:
                co = mesh.vertices[mesh.loops[li].vertex_index].co
                x = center_x + co.x / 0.018525 * (77 if poly.index == 1 else -77)
                y = offset_y + 91.5 - co.y / 0.018525 * 77
                uv.data[li].uv = (x / 1024, 1.0 - y / 1024)
        else:
            ring, step = divmod(poly.index - 2, segments)
            for corner, li in enumerate(poly.loop_indices):
                u = (step + (1 if corner in (1, 2) else 0)) / segments
                v = (ring + (1 if corner >= 2 else 0)) / 3
                uv.data[li].uv = ((offset_x + 12.5 + u * 478) / 1024,
                                  1.0 - (offset_y + 238.5 - v * 46) / 1024)
    obj = bpy.data.objects.new(f"Chip{amount}", mesh)
    bpy.context.collection.objects.link(obj)
    obj.location = ((index % 3 - 1) * 0.054, (index // 3) * 0.054, 0)
    mesh.materials.append(ceramic)

bpy.ops.wm.save_as_mainfile(filepath=str(output / "NeonPearlChips.blend"))
bpy.ops.export_scene.gltf(filepath=str(output / "neon_pearl_chips.glb"), export_format="GLB")
