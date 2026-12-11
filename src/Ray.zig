const Ray = @This();

const vec = @import("vec.zig");
const Point = vec.Point;
const Vec3 = vec.Vec3;

origin: Point,
direction: Vec3 = .{ 0.0, 0.0, 0.0 },
time: f32 = 0.0,

pub fn atTime(self: Ray, t: f32) Point {
    return self.origin + self.direction * vec.splat(t);
}
