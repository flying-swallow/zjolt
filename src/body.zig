const zla = @import("zla"); 

const Body = @This();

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

pub fn init() void {
}
