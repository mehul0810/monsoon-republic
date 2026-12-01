"""Build Varsha Tea's original service furniture and urn as a static v5 mesh."""

import argparse
import base64
import json
import math
import random
from pathlib import Path


STONE, WOOD, TILE, GROUT, ENAMEL, COPPER, STEEL, BLACK, RED, PAPER, BACKSPLASH = range(11)
PALETTE = (
    ((.118, .138, .119), .0, .36),
    ((.28, .139, .066), .0, .53),
    ((.61, .56, .44), .0, .35),
    ((.22, .206, .167), .0, .92),
    ((.064, .204, .166), .0, .29),
    ((.73, .33, .144), .87, .31),
    ((.61, .63, .62), .82, .26),
    ((.043, .037, .030), .0, .68),
    ((.32, .064, .043), .0, .45),
    ((.69, .55, .33), .0, .81),
    ((1, 1, 1), .0, .36),
)


def grain(material):
    # Modulate the material colour rather than painting highlights or shadows into it.
    width, height = 128, 64
    rng = random.Random(250 + material)
    fibers = [rng.randrange(-18, 13) for _ in range(height)]
    pixels = bytearray()
    for y in range(height):
        for x in range(width):
            phase = math.tau * (x / width - y / height)
            if material == WOOD:
                value = 224 + 9 * math.sin(y * math.tau / height * 6 + math.sin(phase)) + fibers[y]
            elif material == COPPER:
                value = 237 + fibers[y] * .45 + 6 * math.cos(phase)
            else:
                value = 226 + 8 * math.cos(phase * 2) + rng.randint(-13, 13)
                if rng.random() < .028:
                    value -= 55
            value = round(max(0, min(255, value + rng.randrange(-5, 6))))
            pixels.extend((value, value, value, 255))
    return dict(width=width, height=height, srgbRGBA=base64.b64encode(pixels).decode("ascii"))


def tile_color():
    # Mipmapped grout resolves more reliably than subpixel gaps in adjoining tile meshes.
    width, height, columns, rows = 256, 128, 24, 8
    rng = random.Random(31)
    pigments = [[rng.uniform(.93, 1.06) for _ in range(columns)] for _ in range(rows)]
    pixels = bytearray()
    for y in range(height):
        for x in range(width):
            rgb = [0., 0., 0.]
            for j in range(4):
                for i in range(4):
                    u = (x + (i + .5) / 4) * columns / width
                    v = (y + (j + .5) / 4) * rows / height
                    column, row = int(u), int(v)
                    a, b = u - column, v - row
                    if min(a, 1 - a) < .015 or min(b, 1 - b) < .021:
                        pigment, variation = (.26, .242, .207), 1.
                    else:
                        pigment = (.066, .235, .194) if row in (0, rows - 1) else (.59, .545, .438)
                        variation = pigments[row][column] * (.975 + .03 * math.sin(math.pi * a * b))
                    for k, channel in enumerate(pigment):
                        rgb[k] += channel * variation / 16
            pixels.extend(round(255 * (1.055 * channel ** (1 / 2.4) - .055)) for channel in rgb)
            pixels.append(255)
    return dict(width=width, height=height, srgbRGBA=base64.b64encode(pixels).decode("ascii"))


class CounterMesh:
    def __init__(self):
        self.vertices = []
        self.groups = [[] for _ in PALETTE]

    def vertex(self, position, normal, uv):
        index = len(self.vertices)
        self.vertices.append([round(value, 6) for value in (*position, *normal, *uv)])
        return index

    def box(self, center, size, material):
        points = [
            tuple(c + d * s / 2 for c, d, s in zip(center, size, (i, j, k)))
            for k in (-1, 1) for j in (-1, 1) for i in (-1, 1)
        ]
        faces = (
            ((0, 2, 3, 1), (0, 0, -1), (0, 1)),
            ((4, 5, 7, 6), (0, 0, 1), (0, 1)),
            ((0, 4, 6, 2), (-1, 0, 0), (2, 1)),
            ((1, 3, 7, 5), (1, 0, 0), (2, 1)),
            ((2, 6, 7, 3), (0, 1, 0), (2, 0)),
            ((0, 1, 5, 4), (0, -1, 0), (2, 0)),
        )
        for face, normal, axes in faces:
            indices = [
                self.vertex(points[i], normal, tuple(
                    (points[i][axis] - center[axis]) / size[axis] + .5 for axis in axes))
                for i in face
            ]
            a, b, c, d = indices
            self.groups[material].extend((a, b, c, a, c, d))

    def lathe(self, center, profile, material, sides=24, spout_axis=False):
        """Revolve an ordered (radius, elevation) section with continuous normals."""
        first = len(self.vertices)
        bottom = min(height for _, height in profile)
        span = max(height for _, height in profile) - bottom
        for row, (radius, height) in enumerate(profile):
            before = profile[max(0, row - 1)]
            after = profile[min(len(profile) - 1, row + 1)]
            dr, dy = after[0] - before[0], after[1] - before[1]
            length = math.hypot(dr, dy)
            radial, vertical = dy / length, -dr / length
            for col in range(sides + 1):
                angle = math.tau * (col % sides) / sides
                c, s = math.cos(angle), math.sin(angle)
                if spout_axis:
                    position = (center[0] - height, center[1] + radius * c, center[2] + radius * s)
                    normal = (-vertical, radial * c, radial * s)
                else:
                    position = (center[0] + radius * c, center[1] + height, center[2] + radius * s)
                    normal = (radial * c, vertical, radial * s)
                self.vertex(position, normal, (col / sides, (height - bottom) / span))
        for row in range(len(profile) - 1):
            for col in range(sides):
                a = first + row * (sides + 1) + col
                b = a + sides + 1
                self.groups[material].extend((a, b, b + 1, a, b + 1, a + 1))

    def caddy_label(self, center, radius, bottom, top):
        first = len(self.vertices)
        for row, y in enumerate((bottom, top)):
            for col in range(5):
                angle = math.pi + .68 * (col / 4 - .5)
                c, s = math.cos(angle), math.sin(angle)
                self.vertex((center[0] + radius * c, y, center[2] + radius * s),
                            (c, 0, s), (col / 4, row))
        for col in range(4):
            a = first + col
            self.groups[PAPER].extend((a, a + 5, a + 6, a, a + 6, a + 1))

    def document(self):
        indices, submeshes, materials = [], [], []
        for material, group in enumerate(self.groups):
            if not group:
                continue
            submeshes.append(dict(indexStart=len(indices), indexCount=len(group), material=material))
            indices.extend(group)
            color, metal, roughness = PALETTE[material]
            parameters = dict(id=material, linearColor=color,
                              metallicRoughness=dict(metallic=metal, roughness=roughness))
            if material in (STONE, WOOD, COPPER):
                parameters["baseColor"] = grain(material)
            if material == BACKSPLASH:
                parameters["baseColor"] = tile_color()
            materials.append(parameters)
        if len(self.vertices) > 4096 or len(indices) > 12_288:
            raise ValueError("Tea counter vertex or index budget exceeded")
        return dict(version=5, vertices=self.vertices, indices=indices,
                    materials=materials, submeshes=submeshes)


def furniture(mesh):
    # Keep solid counter furniture within QuarterSession.serviceCounter, with the same 35 mm lip.
    mesh.box((20.035, .4935, 5.525), (.67, .729, 5.95), WOOD)
    mesh.box((20.023, .085, 5.524), (.57, .094, 5.86), BLACK)
    mesh.box((20.01, .9725, 5.525), (.79, .065, 6.02), STONE)
    mesh.box((20.009, .936, 5.525), (.735, .014, 5.995), GROUT)
    mesh.box((20.01, .887, 5.525), (.706, .096, 5.95), WOOD)
    for z in (3.05, 4.04, 5.03, 6.02, 7.01, 8.00):
        mesh.box((19.680, .485, z), (.046, .68, .974), GROUT)
        mesh.box((19.662, .451, z), (.024, .48, .938), WOOD)
        mesh.box((19.662, .779, z), (.024, .133, .938), WOOD)
        mesh.box((19.65, .78, z), (.016, .014, .126), BLACK)
        mesh.box((19.65, .68, z + .385), (.014, .012, .075), STEEL)

    # Wall fittings sit at the rear wall and remain off the player's service aisle.
    mesh.box((21.743, 1.612, 5.57), (.023, 1.272, 6.0), BACKSPLASH)
    for height in (1.44, 2.22):
        mesh.box((21.61, height, 5.54), (.27, .047, 6.04), WOOD)
        for z in (2.64, 4.21, 6.91, 8.44):
            mesh.box((21.668, height - .09, z), (.15, .15, .035), BLACK)
    for z, width in ((3.7, 1.62), (6.68, 2.0)):
        mesh.box((21.51, 2.179, z), (.053, .034, width), BLACK)

    # Groups read like an in-use service station rather than a row of the same props.
    for z, radius, height, color in (
        (3.11, .105, .237, ENAMEL), (3.39, .101, .222, ENAMEL),
        (3.66, .093, .184, RED), (4.44, .116, .279, RED),
        (4.75, .100, .24, ENAMEL), (5.53, .096, .157, STEEL),
        (5.76, .091, .142, STEEL), (6.48, .104, .295, ENAMEL),
        (6.77, .097, .193, RED), (7.74, .115, .237, ENAMEL),
    ):
        y = 1.4635
        mesh.lathe((21.62, y, z), ((radius - .01, 0), (radius, .013),
                                  (radius, height - .014), (radius - .005, height)), color, 12)
        mesh.lathe((21.62, y + height - .011, z), ((radius, 0), (radius + .004, .006),
                                                  (radius, .016), (.003, .02)), STEEL, 12)
        if color != STEEL:
            mesh.caddy_label((21.62, y, z), radius + .002, y + height * .41, y + height * .70)
    for z in (3.01, 5.02, 7.62):
        mesh.box((21.63, 2.301, z), (.19, .105, .47), PAPER)


def urn(mesh):
    # Keep the application tap's physical nozzle, lever pivot and liquid origin.
    center = (19.99, 1.005, 4.25)
    mesh.lathe(center, ((.158, 0), (.176, .005), (.18, .033), (.176, .041)), BLACK, 36)
    mesh.lathe(center, ((.174, .041), (.203, .047), (.221, .063), (.227, .1),
                       (.225, .184), (.217, .345), (.206, .417), (.196, .45)), COPPER, 48)
    mesh.lathe(center, ((.182, .044), (.214, .05), (.223, .061), (.221, .074),
                       (.219, .078)), STEEL, 48)
    mesh.lathe(center, ((.194, .436), (.207, .445), (.217, .456), (.214, .468), (.205, .474)),
               STEEL, 48)
    mesh.lathe(center, ((.205, .469), (.2, .481), (.176, .496), (.13, .511), (.061, .521),
                       (.002, .522)), COPPER, 48)
    mesh.lathe(center, ((.029, .521), (.027, .539), (.042, .556), (.041, .568), (.008, .578)),
               BLACK, 32)
    for side in (-1, 1):
        support = 4.25 + side * .203
        grip = 4.25 + side * .263
        for y in (1.306, 1.4):
            mesh.box((19.99, y, support), (.07, .033, .095), STEEL)
        mesh.box((19.99, 1.353, grip), (.072, .128, .024), BLACK)
    mesh.lathe((19.801, 1.139, 4.25), ((.063, 0), (.06, .015), (.032, .035),
                                        (.029, .106), (.023, .123)), STEEL, 28, True)
    mesh.lathe((19.676, 1.121, 4.25), ((.017, 0), (.025, .005), (.025, .025),
                                       (.023, .031)), STEEL, 24)
    for z in (5.04, 5.39):
        profile = [(.086, 0)]
        for layer in range(4):
            rise = layer * .012
            profile.extend(((.107, rise + .003), (.111, rise + .008), (.094, rise + .011)))
        profile.extend(((.074, .043), (.002, .042)))
        mesh.lathe((20.01, 1.005, z), profile, TILE, 20)


def main():
    default = Path(__file__).resolve().parents[1] / "Assets/District"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output_directory", type=Path, nargs="?", default=default)
    destination = parser.parse_args().output_directory
    for name, build in (("tea-counter", furniture), ("tea-urn", urn)):
        mesh = CounterMesh()
        build(mesh)
        document = mesh.document()
        encoded = json.dumps(document, separators=(",", ":")) + "\n"
        if len(encoded) > 448 * 1024:
            raise ValueError(f"{name} file budget exceeded")
        (destination / f"{name}.mesh.json").write_text(encoded)
        print(f"{name}: {len(mesh.vertices)} vertices, {len(document['indices']) // 3} triangles, "
              f"{len(document['materials'])} materials, {len(encoded)} bytes")


if __name__ == "__main__":
    main()
