pub const HitList = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;

const Ray = @import("Ray.zig");
const hittable = @import("hittable.zig");
const Aabb = @import("Aabb.zig");

allocator: Allocator,
list: std.ArrayList(hittable.Hittable),
aabb: ?Aabb,

pub fn init(allocator: Allocator) !HitList {
    return .{
        .allocator = allocator,
        .list = try std.ArrayList(hittable.Hittable).initCapacity(allocator, 0),
        .aabb = null,
    };
}

pub fn deinit(self: *HitList) void {
    self.list.deinit(self.allocator);
}

pub fn append(self: *HitList, item: hittable.Hittable) !void {
    try self.list.append(self.allocator, item);
    if (self.aabb) |aabb| {
        self.aabb = Aabb.combine(aabb, item.boundingBox());
    } else {
        self.aabb = item.boundingBox();
    }
}

pub fn hit(self: *const HitList, ray: Ray, t_min: f32, t_max: f32) ?hittable.HitRecord {
    var hr: ?hittable.HitRecord = null;
    var hit_time = t_max;
    for (self.list.items) |*candidate| {
        if (candidate.hit(ray, t_min, hit_time)) |hit_rec| {
            hr = hit_rec;
            hit_time = hit_rec.time;
        }
    }
    return hr;
}

// Maybe shouldnt unwrap unsafely, but makes it easier to catch hit lists with not items.
pub fn boundingBox(self: *const HitList) Aabb {
    return self.aabb.?;
}
