"""Offline grip for the fitted photo cast, expressed in seated avatar metres."""
import math
from mathutils import Matrix, Vector


def smoothstep(low, high, value):
    t = max(0., min(1., (value-low)/(high-low)))
    return t*t*(3.-2.*t)


class WheelHand:
    # DriverEntry.seat and DriverSteeringPose.center in the driver's frame.
    center = Vector((0, .31, .365))
    axis = Vector((0, .055, -.1735)).normalized()
    up = Vector((0, .1735, .055)).normalized()
    radius = .1735
    height = math.hypot(.1735, .055)

    def __init__(self, side, wrist):
        self.side = side
        self.wrist = wrist
        self.lengthwise = Vector((side*.32, -.947, 0)).normalized()
        self.across = Vector((0, 0, 1))
        self.normal = self.lengthwise.cross(self.across)
        self.anchor = self.surface(wrist)
        self.rotation = self.jacobian(wrist).to_quaternion().normalized().to_matrix()
        self.inverse = self.rotation.transposed()

    def surface(self, point):
        delta = point - self.wrist
        length = delta.dot(self.lengthwise)
        width = delta.dot(self.across)
        thickness = -self.side * delta.dot(self.normal)
        # Follow the elliptical centreline across the width of the palm. The
        # thumb sits higher on the rim than the little finger.
        theta = .52 + (width-.045)*.82/self.height
        c, s = math.cos(theta), math.sin(theta)
        rim = self.center + Vector((self.side*self.radius*c, 0, 0)) + self.up*(self.height*s)
        outward = (Vector((self.side*self.height*c, 0, 0)) + self.up*(self.radius*s)).normalized()
        # The palm approaches the outer surface. Past the knuckles, each digit
        # curls continuously around the 29 mm section using its own bind length.
        knuckle = .115
        curl = max(0., length-knuckle)/.031
        # The fitted thumb projects across the palm in bind space. Oppose its
        # pad on the driver-facing side while the longer digits wrap behind.
        thumb = smoothstep(.065,.110,width) * (1.-smoothstep(.138,.160,length))
        curl -= thumb*1.15
        # Leave room for the straight edges between curved contact samples.
        layer = .028 + .0105*math.tanh(thickness/.014)
        return rim + outward*(layer*math.cos(curl)) - self.axis*(
            min(0.,length-knuckle) + layer*math.sin(curl))

    def jacobian(self, point):
        columns = []
        for axis in range(3):
            offset = Vector((0,0,0))
            offset[axis] = .0001
            columns.append((self.surface(point+offset)-self.surface(point-offset))/.0002)
        return Matrix(columns).transposed()

    def bind_shape(self, point, normal):
        # Blend the fitted palm into the ordinary wrist rotation at the joint.
        reach = (point-self.wrist).dot(self.lengthwise)
        t = max(0.,min(1.,reach/.055))
        blend = t*t*(3.-2.*t)
        if not blend:
            return point, normal
        target = self.wrist + self.inverse @ (self.surface(point)-self.anchor)
        fitted_normal = self.inverse @ (self.jacobian(point).inverted_safe().transposed() @ normal)
        return point.lerp(target,blend), normal.lerp(fitted_normal.normalized(),blend).normalized()
