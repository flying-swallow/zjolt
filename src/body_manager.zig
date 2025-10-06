const zjolt = @import("root.zig");
const std = @import("std");
const index_pool = @import("index_pool.zig");
const Body = @import("body.zig");
const BodyManager = @This();

allocator: std.mem.Allocator,
pool: std.heap.MemoryPool(Body),

num_bodies: usize,
bodies: std.ArrayList(?*Body),
sequence_numbers: std.ArrayList(u8),
body_index_pool: index_pool.IndexPool(u32), // Pool of body indices

active_bodies: std.ArrayList(Body.BodyID)[Body.NumBodyTypes],
num_active_bodies: [Body.NumBodyTypes]usize,


//pub fn allocate_body(self: *BodyManager) *Body {
//    const body = self.pool.create() catch |err| switch (err) {
//        error.OutOfMemory => return null,
//    };
//    return body;
//}
//
//pub fn destroy_body(self: *BodyManager, body: *Body) void {
//    std.debug.assert(body.is_invalid()); // Body must be valid
//    self.pool.destroy(body);
//}



pub const BodyCreateInfo = struct {
    shape: zjolt.Shape,
};


pub fn allocate_body(desc: *const BodyCreateInfo) void {

}

pub fn create_and_register_body(self: *BodyManager) !*Body {
    const body = self.pool.create() catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
    };
    try self.internal_register_body(body);
    return body;
}


fn internal_register_body(self: *BodyManager, body: *Body) !void {
    // need to grow the index pool and bodies array if the index pool is empty
    if (self.body_index_pool.is_empty()) {
        self.body_index_pool.grow(1);
        try self.bodies.append(self.allocator, body);
        try self.sequence_numbers.append(self.allocator, 0);
        std.debug.assert(self.bodies.len == self.body_index_pool.capacity);
    } else {
        const index = try self.body_index_pool.pull();
        std.debug.assert(self.bodies.items[@intCast(index)] == null);
        self.bodies.items[@intCast(index)] = body;

        self.sequence_numbers.items[@intCast(index)] = @addWithOverflow(self.sequence_numbers.items[@intCast(index)], 1)[0];
        self.bodies.items[@intCast(index)].?.id = Body.BodyID{
            .broad_phase = false,
            .sequence_number = self.sequence_numbers.items[@intCast(index)],
            .body_index = @intCast(index),
        };
    }
    self.num_bodies += 1;
}


fn internal_destroy(self: *BodyManager, id: Body.BodyID) void {
    std.debug.assert(self.num_bodies > 0);
    std.debug.assert(id.is_invalid());
    std.debug.assert(id.body_index < self.bodies.items.len);
    self.num_bodies -= 1;
    const body = self.bodies.items[@intCast(id.body_index)];
    std.debug.assert(body != null);
    std.debug.assert(body.?.id == id);

    self.body_index_pool.return_index(@intCast(id.body_index)) catch |err| switch (err) {
        error.InvalidIndex => std.debug.assert(false), // This should never happen
    };
    self.bodies.items[@intCast(id.body_index)] = null;
}

//pub fn remove_bodies(self: *BodyManager, ids: []const Body.BodyID, outBodies: ?[]*Body) void {
//    std.debug.assert(outBodies != null and outBodies.?.len >= ids.len); // Ensure we have enough space to store the removed bodies
//    for (ids, 0..) |id, idx| {
//        const body = self.remove_body_internal(id);
//        body.id = Body.BodyID.invalid; // Invalidate the body ID
//        if (outBodies) |b| {
//            b[idx] = body;
//        }
//    }
//}

//pub fn free_body(self: *BodyManager, body: *Body) void {
//    std.debug.assert(body.is_invalid()); // Body must be invalid
//    self.pool.destroy(body); 
//}
