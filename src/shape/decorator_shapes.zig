const zjolt = @import("../root.zig");
const zla = @import("zla");

pub const DecoratorShape = struct {
    inner_shape: zjolt.Shape

};

pub const OffsetCenterOfMassShape = struct {
    pub const Self = @This();
    decorator: DecoratorShape,
    offset: zla.Vec3f32,

//    pub fn init(allocator: std.mem.Allocator, inner_shape: zjolt.Shape, offset: zla.Vec3f32) OffsetCenterOfMassShape {
//        return OffsetCenterOfMassShape{
//            .allocator = allocator,
//            .decorator = DecoratorShape{
//                .inner_shape = inner_shape,
//            },
//            .offset = offset,
//        };
//    }
};

pub const ScaleShape = struct {
    pub const Self = @This();
    decorator: DecoratorShape,
    scale: zla.Vec3f32,
};

pub const RotationTranslationShape = struct {
    pub const Self = @This();
    decorator: DecoratorShape,
    rotation: zla.Quat4f32,
    translation: zla.Vec3f32,
};
