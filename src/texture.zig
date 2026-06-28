const std = @import("std");

const vec = @import("vec.zig");
const Vec3 = vec.Vec3;
const Color = vec.Color;
const Point = vec.Point;
const ImageData = @import("Image.zig");
const HitRecord = @import("hittable.zig").HitRecord;

pub const Texture = union(enum) {
    // Single types.
    solid_color: Solid,
    image: Image,
    noise: Noise,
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

pub const Noise = struct {
    point_count: u32,
    perm_x: []u8,
    perm_y: []u8,
    perm_z: []u8,
    rand_vecs: []Vec3,
    scale: f32,

    pub fn init(allocator: std.mem.Allocator, rand: std.Random, point_count: u32) !Noise {
        var rand_vecs = try allocator.alloc(Vec3, point_count);
        for (0..point_count) |i| {
            rand_vecs[i] = vec.randomUnitVec(rand);
        }
        return .{
            .point_count = point_count,
            .perm_x = try generatePermutation(allocator, rand, point_count),
            .perm_y = try generatePermutation(allocator, rand, point_count),
            .perm_z = try generatePermutation(allocator, rand, point_count),
            .rand_vecs = rand_vecs,
            .scale = 2.0,
        };
    }

    pub fn deinit(self: *Noise, allocator: std.mem.Allocator) void {
        allocator.free(self.perm_x);
        allocator.free(self.perm_y);
        allocator.free(self.perm_z);
        allocator.free(self.rand_vecs);
    }

    pub fn value(self: Noise, _: f64, _: f64, point: Point) Color {
        //return vec.splat(0.5 + 0.5*self.noise(vec.scale(point, self.scale)));
        //return vec.splat(self.turbulence(point));
        return vec.splat(0.5 + 0.5*@sin(self.scale * point[2] + 10 * self.turbulence(point)));
    }

    fn turbulence(self: Noise, point: Point) f32 {
        var accum: f32 = 0.0;
        var temp = point;
        var weight: f32 = 1.0;

        for (0..7) |_| {
            accum += weight * self.noise(temp);
            weight *= 0.5;
            temp = vec.scale(temp, 2.0);
        }
        return @abs(accum);
    }

    fn noise(self: Noise, point: Point) f32 {
        const i: i32 = @intFromFloat(@floor(point[0]));
        const j: i32 = @intFromFloat(@floor(point[1]));
        const k: i32 = @intFromFloat(@floor(point[2]));

        const u: f32 = point[0] - @floor(point[0]);
        const v: f32 = point[1] - @floor(point[1]);
        const w: f32 = point[2] - @floor(point[2]);
        var c: [2][2][2]Vec3 = undefined;

        for (0..2) |di| {
            for (0..2) |dj| {
                for (0..2) |dk| {
                    const idx = self.perm_x[@mod(toUsize(@as(i32, @intCast(di)) + i), 255)] ^
                        self.perm_y[@mod(toUsize(@as(i32, @intCast(dj)) + j), 255)] ^
                        self.perm_z[@mod(toUsize(@as(i32, @intCast(dk)) + k), 255)];
                    c[di][dj][dk] = self.rand_vecs[idx];
                }
            }
        }
        return perlinInterpolation(c, u, v, w);
    }

    fn toUsize(x: anytype) usize {
        if (x >= 0) {
            return @intCast(x);
        }
        return @intCast(-x);
    }

    fn generatePermutation(allocator: std.mem.Allocator, rand: std.Random, point_count: u32) ![]u8 {
        var perm = try allocator.alloc(u8, point_count);
        for (0..perm.len) |i| {
            perm[i] = @intCast(i);
        }
        for (0..perm.len) |i| {
            const target = rand.uintAtMost(u8, @intCast(perm.len - 1 - i));
            const temp = perm[i];
            perm[i] = perm[target];
            perm[target] = temp;
        }
        return perm;
    }

    fn perlinInterpolation(c: [2][2][2]Vec3, u: f32, v: f32, w: f32) f32 {
        const uu = u * u * (3 - 2 * u);
        const vv = v * v * (3 - 2 * v);
        const ww = w * w * (3 - 2 * w);
        var accum: f32 = 0.0;
        for (0..2) |i| {
            const i_f: f32 = @floatFromInt(i);
            for (0..2) |j| {
                const j_f: f32 = @floatFromInt(j);
                for (0..2) |k| {
                    const k_f: f32 = @floatFromInt(k);
                    const weight_vec = Vec3{ u-i_f, v-j_f, w-k_f };
                    accum += (i_f * uu + (1.0 - i_f) * (1.0 - uu)) *
                        (j_f * vv + (1.0 - j_f) * (1.0 - vv)) *
                        (k_f * ww + (1.0 - k_f) * (1.0 - ww)) *
                        vec.dot(c[i][j][k], weight_vec);
                }
            }
        }
        return accum;
    }
};
