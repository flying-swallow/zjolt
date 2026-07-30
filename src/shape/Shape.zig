const jolt = @import("../root.zig");
const std = @import("std");

pub const ConvexHull = @import("ConvexHull.zig");
pub const BoxShape = @import("BoxShape.zig");
pub const SphereShape = @import("SphereShape.zig");
pub const TriangleShape = @import("TriangleShape.zig");
pub const MeshShape = @import("MeshShape.zig");
pub const CapsuleShape = @import("CapsuleShape.zig");
pub const HeightFieldShape = @import("HeightFieldShape.zig");
pub const TaperedCylinderShape = @import("TaperedCylinderShape.zig");
pub const TaperedCapsuleShape = @import("TaperedCapsuleShape.zig");

pub const compound_shape = @import("compound_shape.zig");
pub const decorator_shapes = @import("decorator_shapes.zig");

pub const RayCastResult = struct {};

/// @brief A sub shape id contains a path to an element (usually a triangle or other primitive type) of a compound shape
///
/// Each sub shape knows how many bits it needs to encode its ID, so knows how many bits to take from the sub shape ID.
///
/// For example:
/// * We have a CompoundShape A with 5 child shapes (identify sub shape using 3 bits AAA)
/// * One of its child shapes is CompoundShape B which has 3 child shapes (identify sub shape using 2 bits BB)
/// * One of its child shapes is MeshShape C which contains enough triangles to need 7 bits to identify a triangle (identify sub shape using 7 bits CCCCCCC, note that MeshShape is block based and sorts triangles spatially, you can't assume that the first triangle will have bit pattern 0000000).
///
/// The bit pattern of the sub shape ID to identify a triangle in MeshShape C will then be CCCCCCCBBAAA.
///
/// A sub shape ID will become invalid when the structure of the shape changes. For example, if a child shape is removed from a compound shape, the sub shape ID will no longer be valid.
/// This can be a problem when caching sub shape IDs from one frame to the next. See comments at ContactListener::OnContactPersisted / OnContactRemoved.
pub const SubShapeID = struct { id: u32 };

pub const BroadPhaseResult = struct { body_id: jolt.Body };

//pub const ShapeType = enum {
//    unknown,
//    sphere,
//    box,
//    capsule,
//    convex_hull,
//    triangle,
//
//    // decorator shapes
//    offset_center_of_mass_shape,
//};

pub const Shape = @This();
inner: union(enum) {
    unknown: void,
    
    // primitive shapes (should be small and fit in the union)
    box: *BoxShape,
    capsule: *CapsuleShape,
    sphere: *SphereShape,
    triangle: *TriangleShape,
    mesh: *MeshShape,
    tapered_cylinder: *TaperedCylinderShape,
    tapered_capsule: *TaperedCapsuleShape,

    convex_hull: *ConvexHull, 
    height_field: *HeightFieldShape,
    
    //decorator shapes
    offcenter_center_of_mass_shape: *decorator_shapes.OffsetCenterOfMassShape,
    scale_shape: *decorator_shapes.ScaleShape,
    rotation_translation_shape: *decorator_shapes.RotationTranslationShape,

    // compound shapes
    mutable_compound_shape: *compound_shape.MutableCompoundShape, 
    static_compound_shape: *compound_shape.StaticCompoundShape
},

pub const empty: Shape = .{ .inner = .{.unknown  = {} } };

pub fn init(in: anytype) Shape {
    return switch (@TypeOf(in)) {
        *BoxShape => .{ .inner = .{ .box = in } },
        *CapsuleShape => .{ .inner = .{ .capsule = in } },
        *SphereShape => .{ .inner = .{ .sphere = in } },
        *TriangleShape => .{ .inner = .{ .triangle = in } },
        *MeshShape => .{ .inner = .{ .mesh = in } },
        *TaperedCylinderShape => .{ .inner = .{ .tapered_cylinder = in } },
        *TaperedCapsuleShape => .{ .inner = .{ .tapered_capsule = in } },
        *ConvexHull => .{ .inner = .{ .convex_hull = in } },
        *HeightFieldShape => .{ .inner = .{ .height_field = in } },
        *decorator_shapes.OffsetCenterOfMassShape => .{ .inner = .{ .offcenter_center_of_mass_shape = in } },
        *decorator_shapes.ScaleShape => .{ .inner = .{ .scale_shape = in } },
        *decorator_shapes.RotationTranslationShape => .{ .inner = .{ .rotation_translation_shape = in } },
        *compound_shape.MutableCompoundShape => .{ .inner = .{ .mutable_compound_shape = in } },
        *compound_shape.StaticCompoundShape => .{ .inner = .{ .static_compound_shape = in } },
        else => {
            @compileLog("Unsupported shape type: ", .{@TypeOf(in)});
            unreachable;
        }
    };
}

test "convex hull shape" {
    var convex = ConvexHull{};
    const shape = Shape.init(&convex);
    std.mem.doNotOptimizeAway(shape);
}

test "box shap test" {
    var box = BoxShape{
        .half_extent = .{ 1.0, 1.0, 1.0 },
        .convex_radius = 0.1,
    };
    const shape = Shape.init(&box);
    std.mem.doNotOptimizeAway(shape);
}

//pub const Self = @This();
//pub const empty: Self = struct {
//    shape_type: ShapeType = .unknown,
//};
//pub const BoxShape = struct {
//    half_extent: @Vector(3, f32),
//    convex_radius: f32,
//};

//pub const CapsuleShape = struct {
//    half_height: f32,
//    radius: f32,
//};

//he: std.heap.ArenaAllocator.init
//allocator: std.mem.Allocator,
//inner: union(enum) {
//    box: BoxShape,
//    capsule: CapsuleShape,
//    sphere: SphereShape,
//    triangle: TriangleShape,
//    convex_hull: *ConvexHull, // larger shapes should be heap allocated
//},

//pub fn init_box_shape(half_extent: @Vector(3, f32), convex_radius: f32) !Shape {
//    return Shape{
//        .box = .{
//            .half_extent = half_extent,
//            .convex_radius = convex_radius,
//        },
//    };
//}
//
//pub fn init_convex_hull(shape: *ConvexHull) !Shape {
//    return Shape {
//        .convex_hull = shape,
//    };
//}
//
//pub fn deinit(shape: *Shape, allocator: std.mem.Allocator) void {
//    switch (shape.type) {
//        .box => |box| {
//            allocator.destroy(box);
//        },
//        else => {},
//    }
//}
//
//pub fn inner_shape(shape: Shape) ?*Shape {
//    return switch (shape.type) {
//        .offset_center_of_mass_shape => |offset| offset.inner_shape,
//        else => null,
//    };
//}
//
//pub fn is_convex(shape: Shape) bool {
//    return switch (shape.type) {
//        .box => true,
//        .capsule => true,
//        .sphere => true,
//        else => false,
//    };
//}
