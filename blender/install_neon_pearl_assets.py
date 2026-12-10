"""Pack authored assets as ModelBlobs and place the blackjack tray to the left."""
from pathlib import Path
import base64
import json
import re
import struct
import sys

ASSETS = Path(__file__).resolve().parents[1] / "assets"
BYTE_ARRAY = re.compile(r'PackedByteArray\("([^"]+)"\)')


def pack(path, data):
    encoded = base64.b64encode(data).decode()
    path.write_text('[gd_resource type="Resource" script_class="ModelBlob" format=4]\n\n'
                    '[ext_resource type="Script" path="res://model_blob.gd" id="1"]\n\n'
                    '[resource]\nscript = ExtResource("1")\n'
                    f'data = PackedByteArray("{encoded}")\n')


def move_tray(path):
    # This table's tray and inset are the BlackGloss and DarkMetal primitives.
    source = path.read_text()
    glb = base64.b64decode(BYTE_ARRAY.search(source)[1])
    json_length = struct.unpack_from("<I", glb, 12)[0]
    scene = json.loads(glb[20:20 + json_length])
    data = bytearray(glb[28 + json_length:])
    for primitive in scene["meshes"][0]["primitives"]:
        if scene["materials"][primitive["material"]]["name"] not in {"BlackGloss", "DarkMetal"}:
            continue
        accessor = scene["accessors"][primitive["attributes"]["POSITION"]]
        # Guard against moving a tray that already shipped in its new position.
        if accessor["max"][0] < 0.0:
            continue
        view = scene["bufferViews"][accessor["bufferView"]]
        assert accessor["componentType"] == 5126 and accessor["type"] == "VEC3"
        offset = view.get("byteOffset", 0) + accessor.get("byteOffset", 0)
        for index in range(accessor["count"]):
            address = offset + index * view.get("byteStride", 12)
            x = struct.unpack_from("<f", data, address)[0]
            struct.pack_into("<f", data, address, x - 0.65)
        accessor["min"][0] -= 0.65
        accessor["max"][0] -= 0.65
    info = json.dumps(scene, separators=(",", ":")).encode()
    info += b" " * (-len(info) % 4)
    data += b"\0" * (-len(data) % 4)
    result = (struct.pack("<4sIII4s", b"glTF", 2, 28 + len(info) + len(data), len(info), b"JSON")
              + info + struct.pack("<I4s", len(data), b"BIN\0") + data)
    pack(path, result)


if __name__ == "__main__":
    kit = Path(sys.argv[1])
    pack(ASSETS / "model_data/neon_pearl_chips.tres", (kit / "neon_pearl_chips.glb").read_bytes())
    pack(ASSETS / "texture_data/neon_pearl_card_back.tres", (kit / "neon_pearl_card_back.jpg").read_bytes())
    move_tray(ASSETS / "model_data/casino_bj_table.tres")
