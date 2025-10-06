const std = @import("std");
const zla = @import("zla");
const zjolt = @import("../root.zig");

pub const CompoundVTable = struct {

};


pub const CompoundShape = struct {
    vtable: *const CompoundVTable = undefined,
    center_of_mass: zla.Vec3f32 = .{ 0, 0, 0 },
    local_bounds: zla.geom.AABBf32 = .empty,
    sub_shapes: std.ArrayList(zjolt.Shape.Shape) = .empty,
};


pub const StaticCompoundShape = struct {
    pub const Self = @This();
    pub const Node = struct {
        bounds_min_x: [4]u16,
        bounds_min_y: [4]u16,
        bounds_min_z: [4]u16,
        bounds_max_x: [4]u16,
        bounds_max_y: [4]u16,
        bounds_max_z: [4]u16,
        node_properites: [4]u32
    };
    allocator: std.mem.Allocator,
    compound: CompoundShape,
    nodes: std.ArrayList(Node) = .empty,

    pub fn init(allocator: std.mem.Allocator) StaticCompoundShape {
        return StaticCompoundShape{
            .allocator = allocator,
            .compound = CompoundShape{},
            .nodes = .empty
        };
    }
};

pub const MutableCompoundShape = struct {
    pub const Self = @This();
    allocator: std.mem.Allocator,
    compound: CompoundShape,
};
