const std = @import("std");

const hittable = @import("hittable.zig");
const Hittable = hittable.Hittable;
const HitRecord = hittable.HitRecord;
const Vec3 = @import("vec.zig").Vec3;
const Ray = @import("Ray.zig");
const Aabb = @import("Aabb.zig");

pub const BvhTree = struct {
    allocator: std.mem.Allocator,
    rand: std.Random,

    root: ?*Hittable = null,

    pub fn init(allocator: std.mem.Allocator, rand: std.Random) BvhTree {
        return .{
            .allocator = allocator,
            .rand = rand,
        };
    }

    pub fn deinit(self: *BvhTree) void {
        if (self.root) |r| {
            self.destroySubtree(r);
            self.root = null;
        }
    }

    fn destroySubtree(self: *BvhTree, node: *Hittable) void {
        return switch (node.*) {
            .bvh_node => |n| {
                self.destroySubtree(n.left);
                self.destroySubtree(n.right);
                self.allocator.destroy(node);
            },
            else => return,
        };
    }

    pub fn createNode(self: BvhTree, left: *Hittable, right: *Hittable) !*Hittable {
        const hit_node = try self.allocator.create(Hittable);
        const node = BvhNode.init(left, right);
        hit_node.* = .{ .bvh_node = node };
        return hit_node;
    }

    pub fn fromSlice(self: *BvhTree, items: []Hittable) !*Hittable {
        const len = items.len;
        if (len == 1) {
            const node = try self.createNode(&items[0], &items[0]);
            self.root = node;
            return node;
        }

        if (len == 2) {
            const node = try self.createNode(&items[0], &items[1]);
            self.root = node;
            return node;
        }

        const ctx = hittable.SortContext{ .items = items, .seed = self.rand.enumValue(hittable.SortContext.SortType) };
        std.sort.heapContext(0, len, ctx);

        const left = try self.fromSlice(items[0 .. len / 2]);
        const right = try self.fromSlice(items[len / 2 ..]);
        const node = try self.createNode(left, right);
        self.root = node;
        return node;
    }

    pub fn hit(self: BvhTree, ray_in: Ray, t_min: f32, t_max: f32) HitRecord {
        return self.root.?.hit(ray_in, t_min, t_max);
    }

    pub fn boundingBox(self: BvhTree) Aabb {
        return self.root.?.boundingBox();
    }
};

pub const BvhNode = struct {
    left: *Hittable,
    right: *Hittable,
    aabb: Aabb,

    pub fn init(left: *Hittable, right: *Hittable) BvhNode {
        return .{
            .left = left,
            .right = right,
            .aabb = Aabb.combine(left.boundingBox(), right.boundingBox()),
        };
    }

    pub fn hit(self: BvhNode, ray_in: Ray, t_min: f32, t_max: f32) HitRecord {
        if (!self.aabb.intersect(ray_in, t_min, t_max)) {
            return .{ .is_hit = false };
        }

        const hit_left = self.left.hit(ray_in, t_min, t_max);
        const hit_right = self.right.hit(ray_in, t_min, t_max);
        if (!hit_left.is_hit) {
            return hit_right;
        }
        if (!hit_right.is_hit) {
            return hit_left;
        }
        if (hit_left.time < hit_right.time) {
            return hit_left;
        }
        return hit_right;
    }

    pub fn boundingBox(self: BvhNode) Aabb {
        return self.aabb;
    }
};

pub const FlatBvhTree = struct {
    nodes: []FlatBvhNode,
    primitives: []Hittable,

    pub fn init(allocator: std.mem.Allocator, primitives: []Hittable) !FlatBvhTree {
        if (primitives.len == 0) {
            return .{ .nodes = &.{}, .primitives = &.{} };
        }

        const max_nodes = 2 * primitives.len;
        const nodes = try allocator.alloc(FlatBvhNode, max_nodes);

        nodes[0] = .{
            .aabb = computeBounds(primitives),
            .left_or_first = 0,
            .primitive_count = @intCast(primitives.len),
        };

        var nodes_used: u32 = 2;
        subdivide(nodes, primitives, 0, &nodes_used);

        return .{
            .nodes = nodes,
            .primitives = primitives,
        };
    }

    pub fn deinit(self: *FlatBvhTree, allocator: std.mem.Allocator) void {
        if (self.nodes.len > 0) allocator.free(self.nodes);
        self.nodes = &.{};
        self.primitives = &.{};
    }

    pub fn hit(self: FlatBvhTree, ray_in: Ray, t_min: f32, t_max: f32) HitRecord {
        if (self.nodes.len == 0) return .{ .is_hit = false };
        return self.hitNode(0, ray_in, t_min, t_max);
    }

    pub fn hitNode(self: FlatBvhTree, node_idx: u32, ray_in: Ray, t_min: f32, t_max: f32) HitRecord {
        const node = self.nodes[node_idx];
        if (!node.aabb.intersect(ray_in, t_min, t_max)) {
            return .{ .is_hit = false };
        }

        switch (node.kind()) {
            .internal => |children| {
                const hit_left = self.hitNode(children.left, ray_in, t_min, t_max);
                const left_time = if (hit_left.is_hit) hit_left.time else t_max;

                const hit_right = self.hitNode(children.right, ray_in, t_min, left_time);
                return if (hit_right.is_hit) hit_right else hit_left;
            },
            .leaf => |leaf| {
                var best: HitRecord = .{ .is_hit = false, .time = t_max };
                for (self.primitives[leaf.first .. leaf.first + leaf.count]) |prim| {
                    const hit_leaf = prim.hit(ray_in, t_min, best.time);
                    if (hit_leaf.is_hit) {
                        best = hit_leaf;
                    }
                }
                return best;
            },
        }
    }

    pub fn boundingBox(self: FlatBvhTree) Aabb {
        if (self.nodes.len == 0) return .none;
        return self.nodes[0].aabb;
    }

    fn computeBounds(primitives: []Hittable) Aabb {
        if (primitives.len == 0) return .none;
        var box = primitives[0].boundingBox();
        for (primitives[1..]) |prim| {
            box = box.combine(prim.boundingBox());
        }
        return box;
    }

    fn subdivide(nodes: []FlatBvhNode, primitives: []Hittable, node_idx: u32, nodes_used: *u32) void {
        const node = &nodes[node_idx];
        if (node.primitive_count <= 2) return;

        const first = node.left_or_first;
        const count = node.primitive_count;
        const slice = primitives[first .. first + count];

        const extent: [3]f32 = @as(Vec3, node.aabb.max) - @as(Vec3, node.aabb.min);
        var axis: hittable.SortContext.SortType = .x;
        if (extent[0] < extent[1]) axis = .y;
        if (extent[@backingInt(axis)] < extent[2]) axis = .z;

        std.sort.pdqContext(0, slice.len, hittable.SortContext{ .items = slice, .seed = axis });

        const left_count = count / 2;
        const right_count = count - left_count;

        const left_idx = nodes_used.*;
        const right_idx = left_idx + 1;
        nodes_used.* += 2;

        nodes[left_idx] = .{
            .aabb = computeBounds(slice[0..left_count]),
            .left_or_first = first,
            .primitive_count = left_count,
        };

        nodes[right_idx] = .{
            .aabb = computeBounds(slice[left_count..]),
            .left_or_first = first + left_count,
            .primitive_count = right_count,
        };

        // Fix current node.
        node.left_or_first = left_idx;
        node.primitive_count = 0;

        subdivide(nodes, primitives, left_idx, nodes_used);
        subdivide(nodes, primitives, right_idx, nodes_used);
    }
};

pub const FlatBvhNode = struct {
    aabb: Aabb,
    left_or_first: u32,
    primitive_count: u32,

    const Kind = union(enum) {
        internal: struct { left: u32, right: u32 },
        leaf: struct { first: u32, count: u32 },
    };

    pub fn kind(self: FlatBvhNode) Kind {
        if (self.primitive_count == 0) {
            return .{ .internal = .{
                .left = self.left_or_first,
                .right = self.left_or_first + 1,
            } };
        }
        return .{ .leaf = .{
            .first = self.left_or_first,
            .count = self.primitive_count,
        } };
    }
};
