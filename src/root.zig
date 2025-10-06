const std = @import("std");
pub const Body = @import("body.zig");
pub const Shape = @import("shape/Shape.zig");

test {
    //@import("std").testing.refAllDeclsRecursive(@This());
    _ = @import("index_pool.zig");
    _ = Shape;
}
