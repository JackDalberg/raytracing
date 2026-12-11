const Aabb = @This();

const std = @import("std");
const math = std.math;

const vec = @import("vec.zig");
const Point = vec.Point;
const Vec3 = vec.Vec3;
const Ray = @import("Ray.zig");

min: [3]f32,
max: [3]f32,

pub const none: Aabb = .{
    .min = [3]f32{
        math.floatMax(f32),
        math.floatMax(f32),
        math.floatMax(f32),
    },
    .max = [3]f32{
        -math.floatMax(f32),
        -math.floatMax(f32),
        -math.floatMax(f32),
    },
};

pub const all: Aabb = .{
    .min = [3]f32{
        -math.floatMax(f32),
        -math.floatMax(f32),
        -math.floatMax(f32),
    },
    .max = [3]f32{
        math.floatMax(f32),
        math.floatMax(f32),
        math.floatMax(f32),
    },
};

pub fn init(a: Point, b: Point) Aabb {
    return .{
        .min = @min(a, b),
        .max = @max(a, b),
    };
}

// Check whether the ray_in intersects ALL intervals in the given time range.
pub fn intersect(self: Aabb, ray_in: Ray, t_min: f32, t_max: f32) bool {
    const box_min: Vec3 = self.min;
    const box_max: Vec3 = self.max;
    const inv_dir = vec.splat(1.0) / ray_in.direction;

    const t0 = (box_min - ray_in.origin) * inv_dir;
    const t1 = (box_max - ray_in.origin) * inv_dir;

    const t_near = @min(t0, t1);
    const t_far = @max(t0, t1);

    const t_enter = @max(t_min, @reduce(.Max, t_near));
    const t_exit = @min(t_max, @reduce(.Min, t_far));
    return t_exit > t_enter;
}

pub fn combine(a: Aabb, b: Aabb) Aabb {
    const a_min: Vec3 = a.min;
    const a_max: Vec3 = a.max;
    const b_min: Vec3 = b.min;
    const b_max: Vec3 = b.max;
    return .{
        .min = @min(a_min, b_min),
        .max = @max(a_max, b_max),
    };
}
