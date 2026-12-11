const Ray = @This();

const vec = @import("vec.zig");
const Point = vec.Point;
const Vec3 = vec.Vec3;

origin: [3]f32,
direction: [3]f32 = .{ 0.0, 0.0, 0.0 },
time: f32 = 0.0,

pub fn atTime(self: Ray, t: f32) Point {
    return @as(Vec3, self.origin) + @as(Vec3, self.direction) * vec.splat(t);
}
