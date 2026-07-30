const std = @import("std");
const zla = @import("zla");

const V = @Vector(3, f32);

pub const BvhNode = struct {
    bounds: zla.geom.AABB(f32),
    left: u32 = 0,
    right: u32 = 0,
    first: u32 = 0,
    count: u32 = 0,

    pub fn leaf(self: BvhNode) bool {
        return self.count != 0;
    }
};

/// Immutable static triangle soup. Vertices are local to the owning body and
/// indices are validated triangle triplets. The BVH is also local-space, so one
/// immutable tree serves every query regardless of the body's rigid transform.
allocator: std.mem.Allocator,
vertices: []V,
indices: []u32,
local_bounds: zla.geom.AABB(f32),
triangle_order: []u32,
nodes: []BvhNode,

fn triangleBounds(vertices: []const V, indices: []const u32, triangle: u32) zla.geom.AABB(f32) {
    const offset: usize = @as(usize, triangle) * 3;
    const a = vertices[indices[offset]];
    const b = vertices[indices[offset + 1]];
    const c = vertices[indices[offset + 2]];
    return .{ .min = @min(a, @min(b, c)), .max = @max(a, @max(b, c)) };
}

fn centroid(vertices: []const V, indices: []const u32, triangle: u32) V {
    const bounds = triangleBounds(vertices, indices, triangle);
    return (bounds.min + bounds.max) * @as(V, @splat(0.5));
}

fn lane(value: V, axis: usize) f32 {
    const array: [3]f32 = value;
    return array[axis];
}

fn buildNode(
    allocator: std.mem.Allocator,
    nodes: *std.ArrayListUnmanaged(BvhNode),
    order: []u32,
    vertices: []const V,
    indices: []const u32,
    first: usize,
    count: usize,
) !u32 {
    var bounds = triangleBounds(vertices, indices, order[first]);
    var centroid_min = centroid(vertices, indices, order[first]);
    var centroid_max = centroid_min;
    for (order[first + 1 .. first + count]) |triangle| {
        const triangle_bounds = triangleBounds(vertices, indices, triangle);
        bounds.min = @min(bounds.min, triangle_bounds.min);
        bounds.max = @max(bounds.max, triangle_bounds.max);
        const center = centroid(vertices, indices, triangle);
        centroid_min = @min(centroid_min, center);
        centroid_max = @max(centroid_max, center);
    }

    const node_index: u32 = @intCast(nodes.items.len);
    try nodes.append(allocator, .{ .bounds = bounds });
    if (count <= 8) {
        nodes.items[node_index].first = @intCast(first);
        nodes.items[node_index].count = @intCast(count);
        return node_index;
    }

    const extent = centroid_max - centroid_min;
    const axis: usize = if (extent[1] > extent[0] and extent[1] >= extent[2])
        1
    else if (extent[2] > extent[0])
        2
    else
        0;
    const pivot = (lane(centroid_min, axis) + lane(centroid_max, axis)) * 0.5;
    var middle = first;
    for (first..first + count) |i| {
        if (lane(centroid(vertices, indices, order[i]), axis) >= pivot) continue;
        std.mem.swap(u32, &order[middle], &order[i]);
        middle += 1;
    }
    if (middle == first or middle == first + count) middle = first + count / 2;

    const left = try buildNode(allocator, nodes, order, vertices, indices, first, middle - first);
    const right = try buildNode(allocator, nodes, order, vertices, indices, middle, first + count - middle);
    nodes.items[node_index].left = left;
    nodes.items[node_index].right = right;
    return node_index;
}

pub fn init(allocator: std.mem.Allocator, vertices: []const V, indices: []const u32) !@This() {
    if (vertices.len < 3 or indices.len < 3 or indices.len % 3 != 0)
        return error.InvalidMesh;
    for (indices) |index| if (index >= vertices.len) return error.InvalidMesh;
    const owned_vertices = try allocator.dupe(V, vertices);
    errdefer allocator.free(owned_vertices);
    const owned_indices = try allocator.dupe(u32, indices);
    errdefer allocator.free(owned_indices);
    const triangle_order = try allocator.alloc(u32, indices.len / 3);
    errdefer allocator.free(triangle_order);
    for (triangle_order, 0..) |*triangle, i| triangle.* = @intCast(i);
    var node_list: std.ArrayListUnmanaged(BvhNode) = .empty;
    errdefer node_list.deinit(allocator);
    _ = try buildNode(
        allocator,
        &node_list,
        triangle_order,
        owned_vertices,
        owned_indices,
        0,
        triangle_order.len,
    );
    const nodes = try node_list.toOwnedSlice(allocator);
    errdefer allocator.free(nodes);
    var min = owned_vertices[0];
    var max = owned_vertices[0];
    for (owned_vertices[1..]) |vertex| {
        min = @min(min, vertex);
        max = @max(max, vertex);
    }
    return .{
        .allocator = allocator,
        .vertices = owned_vertices,
        .indices = owned_indices,
        .local_bounds = .{ .min = min, .max = max },
        .triangle_order = triangle_order,
        .nodes = nodes,
    };
}

pub fn deinit(self: *@This()) void {
    self.allocator.free(self.nodes);
    self.allocator.free(self.triangle_order);
    self.allocator.free(self.indices);
    self.allocator.free(self.vertices);
    self.* = undefined;
}
