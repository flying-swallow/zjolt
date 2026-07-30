const std = @import("std");
const zla = @import("zla");
const zjolt = @import("root.zig");
const body_manager = @import("body_manager.zig");

const Body = @This();

pub const BodyID = packed struct {
    pub const Self = @This();
    broad_phase: bool,
    sequence_number: u8,
    body_index: u23,

    pub const invalid_index: u23 = std.math.maxInt(u23);
    pub const invalid = BodyID{
        .broad_phase = false,
        .sequence_number = 0,
        .body_index = invalid_index,
    };

    pub fn is_invalid(self: BodyID) bool {
        return self.body_index == invalid_index;
    }

    /// Packed structs have no built-in `==`; compare via the 32-bit backing value.
    pub fn eql(a: BodyID, b: BodyID) bool {
        return @as(u32, @bitCast(a)) == @as(u32, @bitCast(b));
    }

    comptime {
        std.debug.assert(@sizeOf(BodyID) == 4); // Ensure it fits in 4 bytes
    }
};

/// How the simulation integrates a body. For the character-vs-world milestone only
/// `static` (immovable world geometry) is exercised; `kinematic`/`dynamic` are reserved
/// for later stages (the player is a kinematic CharacterVirtual, not a rigid Body).
pub const MotionType = enum { static, kinematic, dynamic };

pub const BodyCreationSettings = struct {
    shape: zjolt.Shape = .empty,
    position: zla.vec.Vec3f32 = .{ 0, 0, 0 },
    rotation: zla.quat.Quat4f32 = zla.quat.identity(f32),
    motion_type: MotionType = .static,
    layer: u16 = 0,
};

pub const Type = enum { rigid, soft };
pub const MotionQuality = enum(u1) {
    // Update the body in discrete steps. Body will tunnel through thin objects if its velocity is high enough.
    // This is the cheapest way of simulating a body.
    discrete,

    // Update the body using linear casting. When stepping the body, its collision shape is cast from
    // start to destination using the starting rotation. The body will not be able to tunnel through thin
    // objects at high velocity, but tunneling is still possible if the body is long and thin and has high
    // angular velocity. Time is stolen from the object (which means it will move up to the first collision
    // and will not bounce off the surface until the next integration step). This will make the body appear
    // to go slower when it collides with high velocity. In order to not get stuck, the body is always
    // allowed to move by a fraction of it's inner radius, which may eventually lead it to pass through geometry.
    //
    // Note that if you're using a collision listener, you can receive contact added/persisted notifications of contacts
    // that may in the end not happen. This happens between bodies that are using casting: If bodies A and B collide at t1
    // and B and C collide at t2 where t2 < t1 and A and C don't collide. In this case you may receive an incorrect contact
    // point added callback between A and B (which will be removed the next frame).
    linear_castin,
};
pub const NumBodyTypes = 2;

pub const AllowedDOF = packed struct {
    translation_x: bool,
    translation_y: bool,
    translation_z: bool,
    rotation_x: bool,
    rotation_y: bool,
    rotation_z: bool,

    pub const none: AllowedDOF = .{
        .translation_x = false,
        .translation_y = false,
        .translation_z = false,
        .rotation_x = false,
        .rotation_y = false,
        .rotation_z = false,
    };
    pub const all: AllowedDOF = .{
        .translation_x = true,
        .translation_y = true,
        .translation_z = true,
        .rotation_x = true,
        .rotation_y = true,
        .rotation_z = true,
    };
    pub const plane_2d: AllowedDOF = .{
        .translation_x = true,
        .translation_y = true,
        .translation_z = false,
        .rotation_x = false,
        .rotation_y = false,
        .rotation_z = true,
    };
};

pub const RigidBodyMotionState = struct {
    linear_velocity: zla.vec.Vec3f32 = .{ 0, 0, 0 },
    angular_velocity: zla.vec.Vec3f32 = .{ 0, 0, 0 },
    inv_inertia_diagonal: zla.vec.Vec3f32 = .{ 0, 0, 0 },
    inerta_rotation: zla.quat.Quat4f32 = zla.quat.identity(f32),

    force: zla.vec.Vec3f32 = .{ 0, 0, 0 },
    torque: zla.vec.Vec3f32 = .{ 0, 0, 0 },
    inv_mass: f32 = 0.0,
    linear_damping: f32 = 0.0,
    angular_damping: f32 = 0.0,
    max_linear_velocity: f32 = 0,
    max_angular_velocity: f32 = 0,
    gravity_factor: f32 = 0.0,
    index_in_active_bodies: u32 = std.math.maxInt(u32),
    island_index: u32 = std.math.maxInt(u32),

    motion_quality: MotionQuality = .discrete,
    allow_sleeping: bool = true,
    allowed_def: AllowedDOF = .all,
    num_velocity_steps_override: u8 = 0,
    num_position_steps_override: u8 = 0,

    sleep_test_spheres: zla.geom.Sphere(f32) = .empty,
    sleep_test_timer: f32 = 0.0,
};

motion_properties: union(Type) { rigid: RigidBodyMotionState, soft: struct {} } = .{ .rigid = .{} },
id: Body.BodyID = .invalid,
is_sensor: bool = false,
collide_kinematic_vs_non_dynamic: bool = false,
is_in_broad_phase: bool = false,
invalidate_contact_cache: bool = false,
use_mainfold_reduction: bool = true,
apply_gyroscopic_force: bool = true,
enhcnaged_internal_edge_removal: bool = true,

shape: zjolt.Shape = .empty,
position: zla.vec.Vec3f32 = .{ 0, 0, 0 },
rotation: zla.quat.Quat4f32 = zla.quat.identity(f32),
bounds: zla.geom.AABB(f32) = .empty,

is_sesion: bool = false,
layer: u16 = 0,
motion_type: MotionType = .static,

pub fn is_invalid(self: *const Body) bool {
    return self.id.is_invalid();
}

//pub fn init(allocator: std.mem.Allocator) Body {
//    return Body{
//    };
//}

//pub fn deinit(self: *Body) void {
////    self.shape.deinit(self.allocator);
//}
