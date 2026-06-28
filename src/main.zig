const std = @import("std");
const Allocator = std.mem.Allocator;

const vec = @import("vec.zig");
const Vec3 = vec.Vec3;
const Point = vec.Point;
const Color = vec.Color;
const Ray = @import("Ray.zig");
const hittable = @import("hittable.zig");
const Hittable = hittable.Hittable;
const Sphere = hittable.Sphere;
const HitRecord = hittable.HitRecord;
const HitList = @import("HitList.zig");
const Camera = @import("Camera.zig");
const Material = @import("material.zig").Material;
const bvh = @import("bvh.zig");
const Tree = bvh.Tree;
const FlatTree = bvh.FlatTree;
const texture = @import("texture.zig");
const Texture = texture.Texture;
const Checker = texture.Checker;
const ImageTexture = texture.ImageTexture;
const Image = @import("Image.zig");

pub fn main(init: std.process.Init) !void {
    const io = init.io;
    const gpa = init.gpa;

    var log_writer = std.Io.File.stderr().writer(io, &.{});
    var prng = std.Random.DefaultPrng.init(42);
    const log = &log_writer.interface;
    const rand = prng.random();

    var out_buf: [16 * 1024]u8 = undefined;
    var out_file = try std.Io.Dir.createFile(std.Io.Dir.cwd(), init.io, "output.ppm", .{});
    defer out_file.close(init.io);
    var out_writer = out_file.writer(io, &out_buf);
    const out_w = &out_writer.interface;

    const camera_opts = Camera.Options{
        .w = out_w,
        .log = log,
        .rand = rand,
        .aspect_ratio = 16.0 / 9.0,
        .image_width = 400,
        .samples_per_pixel = 200,
        .max_bounce_depth = 50,

        .vertical_fov = 20.0,
        .look_from = .{ 13.0, 2.0, 3.0 },
        .look_at = .{ 0.0, 0.0, 0.0 },
        .view_up = .{ 0.0, 1.0, 0.0 },

        .defocus_angle = 0.0,
        .focus_dist = 10.0,
    };
    var camera = Camera.init(&camera_opts);

    //try checkeredSpheres(gpa, rand, &camera);
    //try manySpheres(gpa, rand, &camera);
    //try earth(io, gpa, &camera);
    try perlinSphere(gpa, rand, &camera);
}

pub fn perlinSphere(gpa: std.mem.Allocator, rand: std.Random, camera: *Camera) !void {
    var perlin_texture = Texture{ .noise = try .init(gpa, rand, 256) };
    defer perlin_texture.noise.deinit(gpa);
    const perlin = Material{ .lambertian = .{ .texture = &perlin_texture } };

    var world = try HitList.init(gpa);
    defer world.deinit();

    try world.append(.{
        .sphere = .init(
            .{ .origin = .{ 0.0, 2.0, 0.0 } },
            2.0,
            perlin,
        ),
    });
    try world.append(.{
        .sphere = .init(
            .{ .origin = .{ 0.0, -1000.0, 0.0 } },
            1000.0,
            perlin,
        ),
    });

    try camera.render(Hittable{ .hit_list = world });
}

pub fn earth(io: std.Io, gpa: std.mem.Allocator, camera: *Camera) !void {
    var image = try Image.init(io, gpa, .ppm6, "image.ppm");
    defer image.deinit(gpa);
    var earth_texture = Texture{ .image = .{ .image = &image } };
    const earth_surface = Material{ .lambertian = .{ .texture = &earth_texture } };
    const globe = Hittable{ .sphere = .init(.{ .origin = .{ 0.0, 0.0, 0.0 } }, 2.0, earth_surface) };

    try camera.render(globe);
}

fn checkeredSpheres(gpa: Allocator, rand: std.Random, camera: *Camera) !void {
    // Materials for the world.
    var even = Texture{ .solid_color = .{ .color = .{ 0.2, 0.3, 0.1 } } };
    var odd = Texture{ .solid_color = .{ .color = .{ 0.9, 0.9, 0.9 } } };
    const checker = Texture{ .checker = .{ .even = &even, .odd = &odd, .inverse_scale = 1.0 / 0.32 } };
    const mat_checker = Material{ .lambertian = .{ .texture = checker } };

    var world = try HitList.init(gpa);
    defer world.deinit();
    try world.append(.{
        .sphere = .{
            .center = .{ 0.0, -10.0, 0.0 },
            .radius = 10.0,
            .material = mat_checker,
        },
    });
    try world.append(.{
        .sphere = .{
            .center = .{ 0.0, 10.0, 0.0 },
            .radius = 10.0,
            .material = mat_checker,
        },
    });

    var tree = Tree.init(gpa, rand);
    defer tree.deinit();
    const root = try tree.fromSlice(world.list.items);

    try camera.render(root.*);
}

fn manySpheres(gpa: Allocator, rand: std.Random, camera: *Camera) !void {
    // Materials for the world.
    var even = Texture{ .solid_color = .{ .color = .{ 0.2, 0.3, 0.1 } } };
    var odd = Texture{ .solid_color = .{ .color = .{ 0.9, 0.9, 0.9 } } };
    const checker = Texture{ .checker = .{ .even = &even, .odd = &odd, .inverse_scale = 1.0 / 0.32 } };
    const mat_ground = Material{ .lambertian = .{ .texture = checker } };

    // World full of objects.
    var world = try HitList.init(gpa);
    defer world.deinit();
    try world.append(.{
        .sphere = .{
            .center = .{ 0.0, -1000.0, 0.0 },
            .radius = 1000.0,
            .material = mat_ground,
        },
    });

    for (0..22) |a| {
        const a_float: f32 = @floatFromInt(@as(i8, @intCast(a)) - 11);
        for (0..22) |b| {
            const b_float: f32 = @floatFromInt(@as(i8, @intCast(b)) - 11);
            // rand_double below
            const choose_mat = rand.float(f32);
            const center = Point{ a_float + 0.9 * rand.float(f32), 0.2, b_float + 0.9 * rand.float(f32) };

            if (vec.len(center - Point{ 4.0, 0.2, 0.0 }) > 0.9) {
                var sphere_material: Material = undefined;
                if (choose_mat < 0.8) {
                    // diffuse
                    const albedo = @abs(vec.randomVec(rand) * vec.randomVec(rand));
                    sphere_material = .{ .lambertian = .fromColor(albedo) };
                } else if (choose_mat < 0.95) {
                    // metal
                    const albedo = Vec3{ 0.5, 0.5, 0.5 } + vec.scale(Vec3{ 1.0, 1.0, 1.0 } + vec.randomVec(rand), 0.25);
                    const fuzz = rand.float(f32) * 0.5;
                    sphere_material = .{ .metal = .{ .albedo = albedo, .fuzz = fuzz } };
                } else {
                    // glass
                    sphere_material = .{ .dielectric = .{ .refraction_index = 1.5 } };
                }
                try world.append(.{
                    .sphere = .{
                        .center = center,
                        .radius = 0.2,
                        .material = sphere_material,
                    },
                });
            }
        }
    }

    const material1 = Material{ .dielectric = .{ .refraction_index = 1.5 } };
    try world.append(.{
        .sphere = .{
            .center = .{ 0.0, 1.0, 0.0 },
            .radius = 1.0,
            .material = material1,
        },
    });
    const material2 = Material{ .lambertian = .fromColor(.{ 0.4, 0.2, 0.1 }) };
    try world.append(.{
        .sphere = .{
            .center = .{ -4.0, 1.0, 0.0 },
            .radius = 1.0,
            .material = material2,
        },
    });
    const material3 = Material{ .metal = .{ .albedo = .{ 0.7, 0.6, 0.5 }, .fuzz = 0.0 } };
    try world.append(.{
        .sphere = .{
            .center = .{ 4.0, 1.0, 0.0 },
            .radius = 1.0,
            .material = material3,
        },
    });

    var tree: Hittable = .{ .flat_tree = try FlatTree.init(gpa, world.list.items) };
    defer tree.flat_tree.deinit(gpa);

    try camera.render(&tree);
}
