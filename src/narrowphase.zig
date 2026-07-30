//! World-space collision primitives for the character-vs-world milestone. zjolt's math dep
//! (`zla`) is the caliper library, whose `geom.Capsule` / `geom.OrientedBoundedBox` already
//! satisfy the `get_support(direction)` + `child` interface that `geom.GJK`/`geom.EPA` consume.
//! So there is nothing to port: these helpers just place caliper's primitives in world space
//! from a body's (position, rotation, shape) and expose a support-based world AABB for
//! broadphase pruning.

const std = @import("std");
const zla = @import("zla");
const Body = @import("body.zig");
const MeshShape = @import("shape/MeshShape.zig");

pub const V = @Vector(3, f32);
pub const Quat = zla.quat.Quat4f32;
pub const Capsule = zla.geom.Capsule(f32);
pub const OBB = zla.geom.OrientedBoundedBox(f32);
pub const AABB = zla.geom.AABB(f32);
pub const Contact = struct {
    normal: V,
    depth: f32,
};

/// World-space capsule of `radius` and cylinder half-height `half_height`, centred at `pos`
/// with orientation `rot` (the shape's local +Y is the cylinder axis).
pub fn capsuleWorld(radius: f32, half_height: f32, pos: V, rot: Quat) Capsule {
    const axis = zla.quat.rotate_vector(rot, V{ 0, half_height, 0 });
    return .{ .hemisphere_centers = .{ pos - axis, pos + axis }, .radius = radius };
}

/// World-space oriented box of half-extents `half_extent`, centred at `center`, rotated `rot`.
pub fn boxWorld(half_extent: V, center: V, rot: Quat) OBB {
    var m = zla.quat.to_matrix(rot);
    m.items[3] = .{ center[0], center[1], center[2], 1 }; // set the translation column
    return OBB.from_orientation_and_half_extent(m, half_extent);
}

/// Tight world AABB of any convex support object, from its extreme points along ±X/±Y/±Z.
pub fn supportAabb(obj: anytype) AABB {
    var mn: V = undefined;
    var mx: V = undefined;
    inline for (0..3) |i| {
        var dp: V = @splat(0);
        dp[i] = 1;
        mx[i] = obj.get_support(dp)[i];
        var dn: V = @splat(0);
        dn[i] = -1;
        mn[i] = obj.get_support(dn)[i];
    }
    return .{ .min = mn, .max = mx };
}

pub fn aabbOverlap(a: AABB, b: AABB) bool {
    return zla.geom.overlap.overlap_aabb_aabb(a, b);
}

/// World OBB of `body` if its shape is a box, else null. MVP static world geometry is boxes
/// (a ground plane is modelled as a large thin box), so the character controller dispatches
/// through this.
pub fn staticBoxObb(body: *const Body) ?OBB {
    return switch (body.shape.inner) {
        .box => |b| boxWorld(b.half_extent, body.position, body.rotation),
        else => null,
    };
}

fn closestPointSegment(p: V, a: V, b: V) V {
    const ab = b - a;
    const denom = zla.vec.dot(ab, ab);
    if (denom <= 1.0e-12) return a;
    const t = std.math.clamp(zla.vec.dot(p - a, ab) / denom, 0, 1);
    return a + ab * @as(V, @splat(t));
}

/// Closest point on triangle ABC to P (Real-Time Collision Detection, §5.1.5).
fn closestPointTriangle(p: V, a: V, b: V, c: V) V {
    const ab = b - a;
    const ac = c - a;
    const ap = p - a;
    const d1 = zla.vec.dot(ab, ap);
    const d2 = zla.vec.dot(ac, ap);
    if (d1 <= 0 and d2 <= 0) return a;

    const bp = p - b;
    const d3 = zla.vec.dot(ab, bp);
    const d4 = zla.vec.dot(ac, bp);
    if (d3 >= 0 and d4 <= d3) return b;
    const vc = d1 * d4 - d3 * d2;
    if (vc <= 0 and d1 >= 0 and d3 <= 0) {
        const v = d1 / (d1 - d3);
        return a + ab * @as(V, @splat(v));
    }

    const cp = p - c;
    const d5 = zla.vec.dot(ab, cp);
    const d6 = zla.vec.dot(ac, cp);
    if (d6 >= 0 and d5 <= d6) return c;
    const vb = d5 * d2 - d1 * d6;
    if (vb <= 0 and d2 >= 0 and d6 <= 0) {
        const w = d2 / (d2 - d6);
        return a + ac * @as(V, @splat(w));
    }
    const va = d3 * d6 - d5 * d4;
    if (va <= 0 and d4 - d3 >= 0 and d5 - d6 >= 0) {
        const w = (d4 - d3) / ((d4 - d3) + (d5 - d6));
        return b + (c - b) * @as(V, @splat(w));
    }
    const denom = 1.0 / (va + vb + vc);
    const v = vb * denom;
    const w = vc * denom;
    return a + ab * @as(V, @splat(v)) + ac * @as(V, @splat(w));
}

fn closestSegmentSegment(p1: V, q1: V, p2: V, q2: V) struct { a: V, b: V } {
    const d1 = q1 - p1;
    const d2 = q2 - p2;
    const r = p1 - p2;
    const a = zla.vec.dot(d1, d1);
    const e = zla.vec.dot(d2, d2);
    const eps = 1.0e-12;
    var s: f32 = 0;
    var t: f32 = 0;
    if (a <= eps and e <= eps) return .{ .a = p1, .b = p2 };
    if (a <= eps) {
        t = std.math.clamp(zla.vec.dot(d2, r) / e, 0, 1);
    } else {
        const c = zla.vec.dot(d1, r);
        if (e <= eps) {
            s = std.math.clamp(-c / a, 0, 1);
        } else {
            const b = zla.vec.dot(d1, d2);
            const denom = a * e - b * b;
            if (denom != 0) s = std.math.clamp((b * zla.vec.dot(d2, r) - c * e) / denom, 0, 1);
            t = (b * s + zla.vec.dot(d2, r)) / e;
            if (t < 0) {
                t = 0;
                s = std.math.clamp(-c / a, 0, 1);
            } else if (t > 1) {
                t = 1;
                s = std.math.clamp((b - c) / a, 0, 1);
            }
        }
    }
    return .{ .a = p1 + d1 * @as(V, @splat(s)), .b = p2 + d2 * @as(V, @splat(t)) };
}

fn considerPair(best_d2: *f32, best_cap: *V, best_tri: *V, cap: V, tri: V) void {
    const delta = cap - tri;
    const d2 = zla.vec.dot(delta, delta);
    if (d2 < best_d2.*) {
        best_d2.* = d2;
        best_cap.* = cap;
        best_tri.* = tri;
    }
}

fn capsuleTriangleContact(cap: Capsule, a: V, b: V, c: V) ?Contact {
    const seg_a = cap.hemisphere_centers[0];
    const seg_b = cap.hemisphere_centers[1];
    var best_d2 = std.math.floatMax(f32);
    var best_cap: V = undefined;
    var best_tri: V = undefined;

    considerPair(&best_d2, &best_cap, &best_tri, seg_a, closestPointTriangle(seg_a, a, b, c));
    considerPair(&best_d2, &best_cap, &best_tri, seg_b, closestPointTriangle(seg_b, a, b, c));
    inline for (.{ a, b, c }) |vertex|
        considerPair(&best_d2, &best_cap, &best_tri, closestPointSegment(vertex, seg_a, seg_b), vertex);
    inline for (.{ .{ a, b }, .{ b, c }, .{ c, a } }) |edge| {
        const pair = closestSegmentSegment(seg_a, seg_b, edge[0], edge[1]);
        considerPair(&best_d2, &best_cap, &best_tri, pair.a, pair.b);
    }

    const radius2 = cap.radius * cap.radius;
    if (best_d2 >= radius2) return null;
    const distance = @sqrt(@max(0, best_d2));
    var normal: V = undefined;
    if (distance > 1.0e-6) {
        normal = (best_cap - best_tri) / @as(V, @splat(distance));
    } else {
        normal = zla.vec.normalize(zla.vec.cross(b - a, c - a));
        const center = (seg_a + seg_b) * @as(V, @splat(0.5));
        if (zla.vec.dot(normal, center - best_tri) < 0) normal = -normal;
    }
    return .{ .normal = normal, .depth = cap.radius - distance };
}

/// Deepest capsule contact against a static triangle mesh. Meshes are two-sided;
/// the normal is always oriented from the surface toward the capsule.
pub fn staticMeshContact(body: *const Body, cap: Capsule) ?Contact {
    const mesh = switch (body.shape.inner) {
        .mesh => |shape| shape,
        else => return null,
    };
    const local_cap: Capsule = .{
        .hemisphere_centers = .{
            zla.quat.rotate_vector_inv(body.rotation, cap.hemisphere_centers[0] - body.position),
            zla.quat.rotate_vector_inv(body.rotation, cap.hemisphere_centers[1] - body.position),
        },
        .radius = cap.radius,
    };
    var best: ?Contact = null;
    meshContactNode(mesh, 0, local_cap, supportAabb(local_cap), &best);
    if (best) |*contact|
        contact.normal = zla.quat.rotate_vector(body.rotation, contact.normal);
    return best;
}

fn meshContactNode(
    mesh: *const MeshShape,
    node_index: u32,
    cap: Capsule,
    cap_bounds: AABB,
    best: *?Contact,
) void {
    const node = mesh.nodes[node_index];
    if (!aabbOverlap(cap_bounds, node.bounds)) return;
    if (!node.leaf()) {
        meshContactNode(mesh, node.left, cap, cap_bounds, best);
        meshContactNode(mesh, node.right, cap, cap_bounds, best);
        return;
    }
    const first: usize = node.first;
    for (mesh.triangle_order[first .. first + node.count]) |triangle| {
        const offset: usize = @as(usize, triangle) * 3;
        const a = mesh.vertices[mesh.indices[offset]];
        const b = mesh.vertices[mesh.indices[offset + 1]];
        const c = mesh.vertices[mesh.indices[offset + 2]];
        const cross = zla.vec.cross(b - a, c - a);
        if (zla.vec.dot(cross, cross) <= 1.0e-12) continue;
        const contact = capsuleTriangleContact(cap, a, b, c) orelse continue;
        if (best.* == null or contact.depth > best.*.?.depth) best.* = contact;
    }
}

/// Two-sided Möller–Trumbore raycast against one static triangle mesh.
pub fn rayStaticMesh(body: *const Body, origin: V, direction: V, max_dist: f32) ?struct { distance: f32, normal: V } {
    const mesh = switch (body.shape.inner) {
        .mesh => |shape| shape,
        else => return null,
    };
    const local_origin = zla.quat.rotate_vector_inv(body.rotation, origin - body.position);
    const local_direction = zla.quat.rotate_vector_inv(body.rotation, direction);
    var best = max_dist;
    var best_normal: V = undefined;
    const found = rayMeshNode(mesh, 0, local_origin, local_direction, &best, &best_normal);
    return if (found) .{
        .distance = best,
        .normal = zla.quat.rotate_vector(body.rotation, best_normal),
    } else null;
}

fn rayMeshNode(
    mesh: *const MeshShape,
    node_index: u32,
    origin: V,
    direction: V,
    best: *f32,
    best_normal: *V,
) bool {
    const node = mesh.nodes[node_index];
    const node_hit = zla.geom.ray.ray_aabb(node.bounds, origin, .from_direction(direction));
    if (node_hit == std.math.floatMax(f32) or node_hit >= best.*) return false;
    if (!node.leaf()) {
        const left = rayMeshNode(mesh, node.left, origin, direction, best, best_normal);
        const right = rayMeshNode(mesh, node.right, origin, direction, best, best_normal);
        return left or right;
    }
    var found = false;
    const first: usize = node.first;
    for (mesh.triangle_order[first .. first + node.count]) |triangle| {
        const offset: usize = @as(usize, triangle) * 3;
        const a = mesh.vertices[mesh.indices[offset]];
        const b = mesh.vertices[mesh.indices[offset + 1]];
        const c = mesh.vertices[mesh.indices[offset + 2]];
        const e1 = b - a;
        const e2 = c - a;
        const p = zla.vec.cross(direction, e2);
        const det = zla.vec.dot(e1, p);
        if (@abs(det) < 1.0e-8) continue;
        const inv_det = 1.0 / det;
        const tvec = origin - a;
        const u = zla.vec.dot(tvec, p) * inv_det;
        if (u < 0 or u > 1) continue;
        const q = zla.vec.cross(tvec, e1);
        const v = zla.vec.dot(direction, q) * inv_det;
        if (v < 0 or u + v > 1) continue;
        const distance = zla.vec.dot(e2, q) * inv_det;
        if (distance <= 1.0e-5 or distance >= best.*) continue;
        var normal = zla.vec.normalize(zla.vec.cross(e1, e2));
        if (zla.vec.dot(normal, direction) > 0) normal = -normal;
        best.* = distance;
        best_normal.* = normal;
        found = true;
    }
    return found;
}

test "capsuleWorld support upright" {
    const cap = capsuleWorld(0.5, 1.0, .{ 0, 2, 0 }, zla.quat.identity(f32));
    // Top: center 2 + half_height 1 + radius 0.5 = 3.5; bottom: 2 - 1 - 0.5 = 0.5.
    try std.testing.expect(zla.vec.is_close_default(cap.get_support(.{ 0, 1, 0 }), .{ 0, 3.5, 0 }));
    try std.testing.expect(zla.vec.is_close_default(cap.get_support(.{ 0, -1, 0 }), .{ 0, 0.5, 0 }));
}

test "boxWorld support axis-aligned" {
    const obb = boxWorld(.{ 1, 2, 3 }, .{ 5, 0, 0 }, zla.quat.identity(f32));
    try std.testing.expect(zla.vec.is_close_default(obb.get_support(.{ 1, 1, 1 }), .{ 6, 2, 3 }));
    try std.testing.expect(zla.vec.is_close_default(obb.get_support(.{ -1, -1, -1 }), .{ 4, -2, -3 }));
}

test "supportAabb of capsule" {
    const cap = capsuleWorld(0.5, 1.0, .{ 0, 2, 0 }, zla.quat.identity(f32));
    const aabb = supportAabb(cap);
    try std.testing.expect(zla.vec.is_close_default(aabb.min, .{ -0.5, 0.5, -0.5 }));
    try std.testing.expect(zla.vec.is_close_default(aabb.max, .{ 0.5, 3.5, 0.5 }));
}

test "aabbOverlap" {
    const a = AABB{ .min = .{ 0, 0, 0 }, .max = .{ 1, 1, 1 } };
    const b = AABB{ .min = .{ 0.5, 0.5, 0.5 }, .max = .{ 2, 2, 2 } };
    const c = AABB{ .min = .{ 2.1, 2.1, 2.1 }, .max = .{ 3, 3, 3 } };
    try std.testing.expect(aabbOverlap(a, b));
    try std.testing.expect(!aabbOverlap(a, c));
}
