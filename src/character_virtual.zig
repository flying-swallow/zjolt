//! A kinematic character controller (Jolt's `CharacterVirtual` analog): the capsule is moved
//! directly and depenetrated against static geometry — there is NO rigid-body constraint or
//! impulse solver. It owns its vertical (gravity-accumulated) velocity; the caller supplies a
//! horizontal desired velocity each step. Collide-and-slide is a discrete
//! "move -> iterative EPA depenetration -> slide" loop, robust for static boxes at moderate
//! speeds; continuous/cast-based sweeping is a later hardening step.

const std = @import("std");
const zla = @import("zla");
const np = @import("narrowphase.zig");
const PhysicsSystem = @import("physics_system.zig");

const V = @Vector(3, f32);

pub const CharacterSettings = struct {
    radius: f32,
    /// Half the cylinder segment height (excluding the two hemispheres), Jolt convention.
    half_height: f32,
    up: V = .{ 0, 1, 0 },
    max_slope_angle: f32 = std.math.degreesToRadians(50),
    max_slide_iterations: u32 = 4,
    /// Extra separation kept after depenetration so the capsule rests just clear of surfaces.
    skin_width: f32 = 0.02,
    gravity_factor: f32 = 1.0,
};

pub const MoveResult = struct {
    position: V,
    velocity: V,
    grounded: bool,
    ground_normal: V,
};

const CharacterVirtual = @This();

settings: CharacterSettings,
/// World position of the capsule centre.
position: V,
/// Gravity-accumulated velocity (persists across steps; zeroed on ground contact).
vertical_velocity: V = .{ 0, 0, 0 },

pub fn init(settings: CharacterSettings, position: V) CharacterVirtual {
    return .{ .settings = settings, .position = position, .vertical_velocity = .{ 0, 0, 0 } };
}

/// The upright world-space capsule at the current position (yaw is irrelevant — a capsule is
/// rotationally symmetric about its axis, so collision uses identity rotation).
fn worldCapsule(self: *const CharacterVirtual) np.Capsule {
    return np.capsuleWorld(self.settings.radius, self.settings.half_height, self.position, zla.quat.identity(f32));
}

pub fn get_position(self: *const CharacterVirtual) V {
    return self.position;
}

pub fn set_position(self: *CharacterVirtual, p: V) void {
    self.position = p;
    self.vertical_velocity = .{ 0, 0, 0 };
}

/// Give the character an upward launch velocity (call only when grounded).
pub fn jump(self: *CharacterVirtual, speed: f32) void {
    self.vertical_velocity = self.settings.up * @as(V, @splat(speed));
}

/// Advance one fixed step: integrate gravity + `desired_velocity` (horizontal only), then
/// resolve penetration against every static body and slide along contacts. Returns the new
/// position, the post-slide velocity, and ground state.
pub fn move(self: *CharacterVirtual, system: *PhysicsSystem, dt: f32, desired_velocity: V) MoveResult {
    const up = self.settings.up;
    const cos_slope = @cos(self.settings.max_slope_angle);

    // Accumulate gravity, then integrate the combined velocity.
    self.vertical_velocity += system.gravity * @as(V, @splat(self.settings.gravity_factor * dt));
    var velocity = desired_velocity + self.vertical_velocity;
    self.position += velocity * @as(V, @splat(dt));

    var epa = zla.geom.EPA(f32){};

    // Resolve penetration and slide along contacts (position only).
    var iter: u32 = 0;
    while (iter < self.settings.max_slide_iterations) : (iter += 1) {
        const cap = self.worldCapsule();
        const cap_aabb = np.supportAabb(cap);
        var penetrating = false;
        for (system.statics.items) |sid| {
            const body = system.get_body(sid) orelse continue;
            const contact: ?np.Contact = if (np.staticBoxObb(body)) |obb| blk: {
                if (!np.aabbOverlap(cap_aabb, np.supportAabb(obb))) break :blk null;
                const r = epa.penetration_depth(cap, obb, 1.0e-4, 1.0e-3) orelse break :blk null;
                break :blk .{ .normal = -zla.vec.normalize(r.axis), .depth = r.depth };
            } else np.staticMeshContact(body, cap);
            const hit = contact orelse continue;
            const n = hit.normal;
            self.position += n * @as(V, @splat(hit.depth + self.settings.skin_width));
            // Slide: remove the into-surface component of velocity.
            velocity -= n * @as(V, @splat(zla.vec.dot(velocity, n)));
            penetrating = true;
        }
        if (!penetrating) break;
    }

    // Ground check: probe just below the feet for a walkable surface. This is decoupled from
    // the depenetration above — a character resting `skin_width` clear of the floor is not
    // penetrating, but must still report grounded (and stop accumulating gravity), otherwise
    // it jitters between "falling" and "penetrating" every few frames.
    var grounded = false;
    var ground_normal: V = .{ 0, 0, 0 };
    {
        const probe = self.settings.skin_width + 0.05;
        const foot = self.position - up * @as(V, @splat(probe));
        const probe_cap = np.capsuleWorld(self.settings.radius, self.settings.half_height, foot, zla.quat.identity(f32));
        const probe_aabb = np.supportAabb(probe_cap);
        for (system.statics.items) |sid| {
            const body = system.get_body(sid) orelse continue;
            const contact: ?np.Contact = if (np.staticBoxObb(body)) |obb| blk: {
                if (!np.aabbOverlap(probe_aabb, np.supportAabb(obb))) break :blk null;
                const r = epa.penetration_depth(probe_cap, obb, 1.0e-4, 1.0e-3) orelse break :blk null;
                break :blk .{ .normal = -zla.vec.normalize(r.axis), .depth = r.depth };
            } else np.staticMeshContact(body, probe_cap);
            const n = (contact orelse continue).normal;
            if (zla.vec.dot(n, up) > cos_slope) {
                grounded = true;
                ground_normal = n;
                break;
            }
        }
    }

    // On the ground, stop gravity from accumulating downward through the floor.
    if (grounded and zla.vec.dot(self.vertical_velocity, up) < 0) {
        self.vertical_velocity = .{ 0, 0, 0 };
    }

    return .{ .position = self.position, .velocity = velocity, .grounded = grounded, .ground_normal = ground_normal };
}

test "character falls and rests on the floor" {
    var sys = try PhysicsSystem.init(std.testing.allocator);
    defer sys.deinit();
    // Floor: large thin box whose top face is at y = 0.
    _ = try sys.add_static_box(.{ 0, -0.5, 0 }, .{ 50, 0.5, 50 }, zla.quat.identity(f32));

    var ch = try sys.create_character(.{ .radius = 0.3, .half_height = 0.6 }, .{ 0, 5, 0 });
    var res: MoveResult = undefined;
    var i: u32 = 0;
    while (i < 300) : (i += 1) res = ch.move(&sys, 1.0 / 60.0, .{ 0, 0, 0 });

    try std.testing.expect(res.grounded);
    // Capsule bottom = center - (half_height + radius) should rest at ~the floor top (y=0).
    const bottom = res.position[1] - (0.6 + 0.3);
    try std.testing.expect(@abs(bottom) < 0.1);
    try std.testing.expect(res.position[1] > 0.5); // did not fall through
}

test "character is blocked by and slides along a wall" {
    var sys = try PhysicsSystem.init(std.testing.allocator);
    defer sys.deinit();
    _ = try sys.add_static_box(.{ 0, -0.5, 0 }, .{ 50, 0.5, 50 }, zla.quat.identity(f32)); // floor, top y=0
    _ = try sys.add_static_box(.{ 1.3, 5, 0 }, .{ 0.3, 5, 50 }, zla.quat.identity(f32)); // wall, near face x=1.0

    var ch = try sys.create_character(.{ .radius = 0.3, .half_height = 0.6 }, .{ 0, 1, 0 });
    var res: MoveResult = undefined;
    var i: u32 = 0;
    // Drive hard into the wall (+x) while also moving along it (+z).
    while (i < 300) : (i += 1) res = ch.move(&sys, 1.0 / 60.0, .{ 6, 0, 3 });

    // The capsule's right edge cannot pass the wall face at x = 1.0.
    try std.testing.expect(res.position[0] + 0.3 < 1.0 + 0.05);
    try std.testing.expect(res.position[0] < 1.0); // did not tunnel through
    try std.testing.expect(res.position[2] > 1.0); // still slid along the wall in +z
}
