const std = @import("std");
const zla = @import("zla");
const Body = @import("body.zig");
const BodyManager = @import("body_manager.zig");
const CharacterVirtual = @import("character_virtual.zig");
const Shape = @import("shape/Shape.zig");
const BoxShape = @import("shape/BoxShape.zig");
const MeshShape = @import("shape/MeshShape.zig");
const narrowphase = @import("narrowphase.zig");

const PhysicsSystem = @This();

const V = @Vector(3, f32);
const Quat = zla.quat.Quat4f32;

allocator: std.mem.Allocator,
body_manager: BodyManager,
/// Ids of every static body, kept as a flat list. For the character-vs-world milestone this
/// doubles as the broadphase set: the character controller iterates it and prunes by AABB
/// overlap (a real acceleration structure is deferred). It also owns static shape lifetime —
/// each static body's `Shape` points at an allocation freed when that body is removed.
statics: std.ArrayList(Body.BodyID),
characters: std.ArrayList(*CharacterVirtual),
gravity: V = .{ 0, -9.81, 0 },

pub fn init(allocator: std.mem.Allocator) !PhysicsSystem {
    return .{
        .allocator = allocator,
        .body_manager = try BodyManager.init(allocator),
        .statics = .empty,
        .characters = .empty,
        .gravity = .{ 0, -9.81, 0 },
    };
}

pub fn deinit(self: *PhysicsSystem) void {
    for (self.characters.items) |ch| self.allocator.destroy(ch);
    self.characters.deinit(self.allocator);
    // Free static shape allocations (the Body structs themselves are freed by body_manager).
    for (self.statics.items) |sid| {
        if (self.body_manager.get_body(sid)) |body| self.free_shape(body.shape);
    }
    self.statics.deinit(self.allocator);
    self.body_manager.deinit();
}

fn free_shape(self: *PhysicsSystem, shape: Shape) void {
    switch (shape.inner) {
        .box => |b| self.allocator.destroy(b),
        .mesh => |mesh| {
            mesh.deinit();
            self.allocator.destroy(mesh);
        },
        else => {},
    }
}

// ---- bodies ---------------------------------------------------------------

/// Create a body from `settings`, returning its handle. Static bodies are also tracked in
/// `statics`. (Local AABB/bounds are computed lazily by the narrowphase from the shape.)
pub fn create_body(self: *PhysicsSystem, settings: Body.BodyCreationSettings) !Body.BodyID {
    const body = try self.body_manager.create_and_register_body();
    body.shape = settings.shape;
    body.position = settings.position;
    body.rotation = settings.rotation;
    body.motion_type = settings.motion_type;
    body.layer = settings.layer;
    if (settings.motion_type == .static) {
        self.statics.append(self.allocator, body.id) catch |err| {
            self.body_manager.destroy_body(body.id); // roll back so we don't leak a body on OOM
            return err;
        };
    }
    return body.id;
}

/// Resolve a live body by handle, or null if the handle is stale/invalid.
pub fn get_body(self: *PhysicsSystem, id: Body.BodyID) ?*Body {
    return self.body_manager.get_body(id);
}

/// Remove and free a body (and any shape it owns). No-op on a stale/invalid handle.
pub fn remove_body(self: *PhysicsSystem, id: Body.BodyID) void {
    if (self.get_body(id)) |body| self.free_shape(body.shape);
    for (self.statics.items, 0..) |sid, i| {
        if (Body.BodyID.eql(sid, id)) {
            _ = self.statics.swapRemove(i);
            break;
        }
    }
    self.body_manager.destroy_body(id);
}

/// Add an immovable oriented box to the world.
pub fn add_static_box(self: *PhysicsSystem, center: V, half_extent: V, rot: Quat) !Body.BodyID {
    const box = try self.allocator.create(BoxShape);
    box.* = .{ .half_extent = half_extent, .convex_radius = 0 };
    return self.create_body(.{
        .shape = Shape.init(box),
        .position = center,
        .rotation = rot,
        .motion_type = .static,
    }) catch |err| {
        self.allocator.destroy(box);
        return err;
    };
}

/// Add an immutable static triangle mesh. Vertices are local to `center`/`rot`;
/// the shape copies both slices and owns them until the body is removed.
pub fn add_static_mesh(
    self: *PhysicsSystem,
    center: V,
    rot: Quat,
    vertices: []const V,
    indices: []const u32,
) !Body.BodyID {
    const mesh = try self.allocator.create(MeshShape);
    mesh.* = MeshShape.init(self.allocator, vertices, indices) catch |err| {
        self.allocator.destroy(mesh);
        return err;
    };
    return self.create_body(.{
        .shape = Shape.init(mesh),
        .position = center,
        .rotation = rot,
        .motion_type = .static,
    }) catch |err| {
        mesh.deinit();
        self.allocator.destroy(mesh);
        return err;
    };
}

/// Model a plane (points x with dot(normal, x) == distance) as a large thin static box whose
/// top face lies on the plane. The footprint is finite (`half_size`), which is sufficient for
/// a world floor; a true infinite plane is deferred.
pub fn add_static_plane(self: *PhysicsSystem, normal: V, distance: f32) !Body.BodyID {
    const half_thickness: f32 = 0.5;
    const half_size: f32 = 1000.0;
    const n = zla.vec.normalize(normal);
    const rot = zla.quat.from_to(V{ 0, 1, 0 }, n); // rotate local +Y (box thin axis) onto the normal
    const center = n * @as(V, @splat(distance - half_thickness)); // top face sits on the plane
    const box = try self.allocator.create(BoxShape);
    box.* = .{ .half_extent = .{ half_size, half_thickness, half_size }, .convex_radius = 0 };
    return self.create_body(.{
        .shape = Shape.init(box),
        .position = center,
        .rotation = rot,
        .motion_type = .static,
    }) catch |err| {
        self.allocator.destroy(box);
        return err;
    };
}

// ---- queries --------------------------------------------------------------

pub const RayHit = struct {
    /// Distance along the (normalized) ray direction to the hit.
    distance: f32,
    /// World-space hit point.
    point: V,
    /// World-space outward surface normal at the hit face.
    normal: V,
    /// The static body that was hit.
    body: Body.BodyID,
};

/// Cast a ray against static world geometry, returning the nearest hit within `max_dist`
/// (or null). `dir` need not be normalized; the returned `distance` is in world units.
/// Static boxes and triangle meshes are tested. Characters/dynamic bodies are ignored,
/// so a ray cast from inside a character (e.g. a third-person camera boom starting at
/// the player's head) never self-hits.
pub fn cast_ray(self: *PhysicsSystem, origin: V, dir: V, max_dist: f32) ?RayHit {
    const len = @sqrt(zla.vec.dot(dir, dir));
    if (len < 1.0e-8) return null;
    const d = dir / @as(V, @splat(len)); // normalized -> ray_aabb fraction == world distance

    var best: f32 = max_dist;
    var best_hit: ?RayHit = null;

    for (self.statics.items) |sid| {
        const body = self.get_body(sid) orelse continue;
        if (narrowphase.rayStaticMesh(body, origin, d, best)) |mesh_hit| {
            best = mesh_hit.distance;
            best_hit = .{
                .distance = mesh_hit.distance,
                .point = origin + d * @as(V, @splat(mesh_hit.distance)),
                .normal = mesh_hit.normal,
                .body = sid,
            };
            continue;
        }
        const half = switch (body.shape.inner) {
            .box => |b| b.half_extent,
            else => continue,
        };
        // Bring the ray into the box's local frame; rotation preserves length, so the
        // fraction (== distance) is identical in local and world space.
        const local_o = zla.quat.rotate_vector_inv(body.rotation, origin - body.position);
        const local_d = zla.quat.rotate_vector_inv(body.rotation, d);
        const aabb: zla.geom.AABB(f32) = .from_two_points(-half, half);
        const t = zla.geom.ray.ray_aabb(aabb, local_o, .from_direction(local_d));
        if (t == std.math.floatMax(f32)) continue; // miss
        if (t < 0 or t >= best) continue; // behind the origin / inside, or farther than best
        best = t;

        // Local hit point -> the face whose |coord| is nearest its half-extent is the one hit.
        const lp = local_o + local_d * @as(V, @splat(t));
        var best_gap: f32 = std.math.floatMax(f32);
        var local_n: V = .{ 0, 0, 0 };
        inline for (0..3) |i| {
            const gap = @abs(@abs(lp[i]) - half[i]);
            if (gap < best_gap) {
                best_gap = gap;
                var n: V = .{ 0, 0, 0 };
                n[i] = if (lp[i] >= 0) 1 else -1; // comptime i -> comptime vector index
                local_n = n;
            }
        }
        best_hit = .{
            .distance = t,
            .point = origin + d * @as(V, @splat(t)),
            .normal = zla.quat.rotate_vector(body.rotation, local_n),
            .body = sid,
        };
    }
    return best_hit;
}

// ---- characters -----------------------------------------------------------

pub fn create_character(self: *PhysicsSystem, settings: CharacterVirtual.CharacterSettings, pos: V) !*CharacterVirtual {
    const ch = try self.allocator.create(CharacterVirtual);
    ch.* = CharacterVirtual.init(settings, pos);
    self.characters.append(self.allocator, ch) catch |err| {
        self.allocator.destroy(ch);
        return err;
    };
    return ch;
}

pub fn destroy_character(self: *PhysicsSystem, ch: *CharacterVirtual) void {
    for (self.characters.items, 0..) |c, i| {
        if (c == ch) {
            _ = self.characters.swapRemove(i);
            break;
        }
    }
    self.allocator.destroy(ch);
}

// ---- step -----------------------------------------------------------------

/// Advance the simulation by `dt` seconds. No dynamic rigid bodies exist in the MVP, so this
/// is a no-op; the kinematic character is advanced by the caller via `CharacterVirtual.move`.
/// Kept so callers can wire the fixed-step driver now.
pub fn update(self: *PhysicsSystem, dt: f32) void {
    _ = self;
    _ = dt;
}

test "PhysicsSystem body create/get/remove" {
    var sys = try PhysicsSystem.init(std.testing.allocator);
    defer sys.deinit();

    const id = try sys.add_static_box(.{ 0, 0, 0 }, .{ 1, 1, 1 }, zla.quat.identity(f32));
    try std.testing.expect(sys.get_body(id) != null);
    try std.testing.expectEqual(@as(usize, 1), sys.statics.items.len);

    sys.remove_body(id);
    try std.testing.expect(sys.get_body(id) == null);
    try std.testing.expectEqual(@as(usize, 0), sys.statics.items.len);
}

test "PhysicsSystem cast_ray hits the nearest static box" {
    var sys = try PhysicsSystem.init(std.testing.allocator);
    defer sys.deinit();

    // A unit box centered at x=5 (spans x in [4,6]); a ray from the origin along +X hits its
    // near face at distance 4, with a -X outward normal.
    _ = try sys.add_static_box(.{ 5, 0, 0 }, .{ 1, 1, 1 }, zla.quat.identity(f32));
    const hit = sys.cast_ray(.{ 0, 0, 0 }, .{ 1, 0, 0 }, 100).?;
    try std.testing.expectApproxEqAbs(@as(f32, 4), hit.distance, 1.0e-4);
    try std.testing.expectApproxEqAbs(@as(f32, 4), hit.point[0], 1.0e-4);
    try std.testing.expectApproxEqAbs(@as(f32, -1), hit.normal[0], 1.0e-4);

    // A second, nearer box at x=2 (spans [1,3]) must win — nearest hit at distance 1.
    _ = try sys.add_static_box(.{ 2, 0, 0 }, .{ 1, 1, 1 }, zla.quat.identity(f32));
    try std.testing.expectApproxEqAbs(@as(f32, 1), sys.cast_ray(.{ 0, 0, 0 }, .{ 1, 0, 0 }, 100).?.distance, 1.0e-4);

    // A ray pointing away from both boxes misses.
    try std.testing.expect(sys.cast_ray(.{ 0, 0, 0 }, .{ -1, 0, 0 }, 100) == null);
    // max_dist shorter than the nearest box also misses.
    try std.testing.expect(sys.cast_ray(.{ 0, 0, 0 }, .{ 1, 0, 0 }, 0.5) == null);
}

test "PhysicsSystem triangle mesh supports characters and raycasts" {
    var sys = try PhysicsSystem.init(std.testing.allocator);
    defer sys.deinit();
    const vertices = [_]V{
        .{ -10, 0, -10 },
        .{ 10, 0, -10 },
        .{ 10, 0, 10 },
        .{ -10, 0, 10 },
    };
    // Ten triangles force the BVH to split while retaining the same flat surface.
    const indices = [_]u32{
        0, 2, 1, 0, 3, 2,
        0, 2, 1, 0, 3, 2,
        0, 2, 1, 0, 3, 2,
        0, 2, 1, 0, 3, 2,
        0, 2, 1, 0, 3, 2,
    };
    const mesh_id = try sys.add_static_mesh(.{ 0, 0, 0 }, zla.quat.identity(f32), &vertices, &indices);
    const mesh_shape = switch (sys.get_body(mesh_id).?.shape.inner) {
        .mesh => |mesh| mesh,
        else => unreachable,
    };
    try std.testing.expect(mesh_shape.nodes.len > 1);

    const ray = sys.cast_ray(.{ 0, 5, 0 }, .{ 0, -1, 0 }, 10).?;
    try std.testing.expectApproxEqAbs(@as(f32, 5), ray.distance, 1.0e-4);
    try std.testing.expect(ray.normal[1] > 0.99);

    const character = try sys.create_character(.{ .radius = 0.3, .half_height = 0.6 }, .{ 0, 3, 0 });
    var result: CharacterVirtual.MoveResult = undefined;
    for (0..300) |_| result = character.move(&sys, 1.0 / 60.0, .{ 0, 0, 0 });
    try std.testing.expect(result.grounded);
    try std.testing.expect(@abs(result.position[1] - 0.9) < 0.1);
}
