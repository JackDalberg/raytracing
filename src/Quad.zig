const vec = @import("vec.zig");
const Point = vec.Point;
const Vec3 = vec.Vec3;

const Ray = @import("Ray.zig");

const hittable = @import("hittable.zig");
const HitRecord = hittable.HitRecord;

const material = @import("material.zig");
const Material = material.Material;

const Aabb = @import("Aabb.zig");

q: Point,
u: Vec3,
v: Vec3,
normal: Vec3,
d: f32,
mat: Material,
aabb: Aabb,

const Quad = @This();

pub fn init(q: Point, u: Vec3, v: Vec3, mat: Material) Quad {
    const normal = vec.unit(vec.cross(u, v));
    return .{
        .q = q,
        .u = u,
        .v = v,
        .normal = normal,
        .d = vec.dot(normal, q),
        .mat = mat,
        .aabb = .combine(.init(q + u, q + v), .init(q, q + u + v)),
    };
}

pub fn hit(self: Quad, ray: Ray, t_min: f32, t_max: f32) HitRecord {
    const denom = vec.dot(self.normal, ray.direction);
    if (@abs(denom) < 1e-8)
        return .{ .is_hit = false };

    const t = (self.d - vec.dot(self.normal, ray.origin)) / denom;
    if (t_min > t or t_max < t)
        return .{ .is_hit = false };

    return .init(ray, t, self.normal, self.mat);
}

pub fn boundingBox(self: Quad) Aabb {
    return self.aabb;
}
