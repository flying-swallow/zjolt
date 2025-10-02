const std = @import("std");



pub const Body = struct {
};


pub fn PhysicsSystem() type {
    return struct {
        pool: std.heap.MemoryPool(Body),
        bodies: std.ArrayList(*Body),
        pub fn update() void {

        }
    };
}

test {
    _ = @import("index_pool.zig");
}
