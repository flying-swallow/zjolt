const std = @import("std");
const zla = @import("zla"); 
const body_manager = @import("body_manager.zig");

const Body = @This();

pub const BodyID = struct {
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

    comptime {
        std.debug.assert(@sizeOf(BodyID) == 4); // Ensure it fits in 4 bytes
    }
};

pub const Type = enum {
    Rigid,
    Soft
};
pub const NumBodyTypes = 2;

id: body_manager.BodyID = .invalid,
is_sensor: bool = false,
collide_kinematic_vs_non_dynamic: bool = false,
is_in_broad_phase: bool = false,
invalidate_contact_cache: bool = false,
use_mainfold_reduction: bool = true,
apply_gyroscopic_force: bool = true,
enhcnaged_internal_edge_removal: bool = true,

position: zla.vec.Vec3f32 = .{ .x = 0, .y = 0, .z = 0 },
rotation: zla.quat.Quat4f32 = zla.quat.identity(f32),
bounds: zla.geom.AABB(f32) = .empty,

is_sesion: bool = false,
layer: u16 = 0,

pub fn is_invalid(self: *Body) bool {
    return self.id == .invalid;
}

pub fn init() void {
}
