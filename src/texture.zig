const std = @import("std");

const vec = @import("vec.zig");
const Color = vec.Color;
const Point = vec.Point;
const ImageData = @import("Image.zig");
const HitRecord = @import("hittable.zig").HitRecord;

pub const Texture = union(enum) {
    // Single types.
    solid_color: Solid,
    image: Image,
    // Aggregate types.
    checker: Checker,

    pub fn value(self: Texture, rec: HitRecord) Color {
        return switch (self) {
            inline else => |t| t.value(rec),
        };
    }
};

pub const Solid = struct {
    color: [3]f32,

    pub fn value(self: Solid, _: HitRecord) Color {
        return self.color;
    }
};

pub const Checker = struct {
    even: *Texture,
    odd: *Texture,
    inverse_scale: f32,

    pub fn value(self: Checker, rec: HitRecord) Color {
        const is_even = @mod(@reduce(.Add, @as(@Vector(3, i32), @intFromFloat(@floor(rec.point * vec.splat(self.inverse_scale))))), 2) == 0;
        if (is_even) {
            return self.even.value(rec);
        }
        return self.odd.value(rec);
    }
};

pub const Image = struct {
    image: *ImageData,

    pub fn value(self: Image, rec: HitRecord) Color {
        if (self.image.height == 0) return .{ 0.0, 1.0, 1.0 };

        const p = if (rec.front_face) rec.normal else -rec.normal;
        const theta = std.math.acos(-p[1]);
        const phi = std.math.atan2(-p[2], p[0]) + std.math.pi;
        const u = phi / (2.0 * std.math.pi);
        const v = theta / std.math.pi;

        const clamp_u = @max(0.0, @min(1.0, u));
        const clamp_v = @max(0.0, @min(1.0, v));

        const i: u32 = @intFromFloat(clamp_u * @as(f32, @floatFromInt(self.image.width)));
        const j: u32 = @intFromFloat(clamp_v * @as(f32, @floatFromInt(self.image.height)));
        return self.image.pixelColor(i, j);
    }
};
