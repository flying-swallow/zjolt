const std = @import("std");
pub const Body = @import("body.zig");
pub const Shape = @import("shape/Shape.zig");
pub const MeshShape = @import("shape/MeshShape.zig");
pub const PhysicsSystem = @import("physics_system.zig");
pub const CharacterVirtual = @import("character_virtual.zig");
pub const narrowphase = @import("narrowphase.zig");

test {
    //@import("std").testing.refAllDeclsRecursive(@This());
    _ = @import("index_pool.zig");
    _ = @import("body_manager.zig");
    _ = @import("narrowphase.zig");
    _ = PhysicsSystem;
    _ = CharacterVirtual;
    _ = Body;
    _ = Shape;
}
