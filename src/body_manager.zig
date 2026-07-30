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
body_index_pool: index_pool.IndexPool(u32), // Pool of free body indices

active_bodies: [Body.NumBodyTypes]std.ArrayList(Body.BodyID),
num_active_bodies: [Body.NumBodyTypes]usize,

pub const BodyCreateInfo = struct {
    shape: zjolt.Shape,
};

pub fn init(allocator: std.mem.Allocator) !BodyManager {
    return .{
        .allocator = allocator,
        .pool = .empty,
        .num_bodies = 0,
        .bodies = .empty,
        .sequence_numbers = .empty,
        .body_index_pool = try index_pool.IndexPool(u32).init(allocator, 0),
        .active_bodies = @splat(.empty),
        .num_active_bodies = @splat(0),
    };
}

pub fn deinit(self: *BodyManager) void {
    self.bodies.deinit(self.allocator);
    self.sequence_numbers.deinit(self.allocator);
    self.body_index_pool.deinit();
    inline for (0..Body.NumBodyTypes) |i| self.active_bodies[i].deinit(self.allocator);
    self.pool.deinit(self.allocator);
}

/// Allocate a body from the pool, default-initialize it, register it (assigning a unique
/// `BodyID`), and return it. Storage is owned by the manager's pool.
pub fn create_and_register_body(self: *BodyManager) !*Body {
    const body = try self.pool.create(self.allocator);
    body.* = .{};
    try self.internal_register_body(body);
    return body;
}

/// Resolve a live body by id, or null if the id is stale/invalid (index freed or its
/// sequence number bumped by a later reuse).
pub fn get_body(self: *BodyManager, id: Body.BodyID) ?*Body {
    if (id.is_invalid()) return null;
    if (id.body_index >= self.bodies.items.len) return null;
    const body = self.bodies.items[@intCast(id.body_index)] orelse return null;
    if (!Body.BodyID.eql(body.id, id)) return null;
    return body;
}

/// Unregister and free a body by id. No-op on a stale/invalid id.
pub fn destroy_body(self: *BodyManager, id: Body.BodyID) void {
    const body = self.get_body(id) orelse return;
    self.internal_destroy(id);
    self.pool.destroy(body);
}

fn internal_register_body(self: *BodyManager, body: *Body) !void {
    // No free slot: grow the index pool and the backing arrays in lockstep so
    // `bodies.items.len == body_index_pool.reserved` stays invariant.
    if (self.body_index_pool.is_empty()) {
        try self.bodies.append(self.allocator, null);
        try self.sequence_numbers.append(self.allocator, 0);
        try self.body_index_pool.grow(1);
        std.debug.assert(self.bodies.items.len == self.body_index_pool.reserved);
    }
    const index = self.body_index_pool.pull();
    std.debug.assert(self.bodies.items[@intCast(index)] == null);
    // Bump the sequence number so an old `BodyID` for this slot no longer resolves.
    self.sequence_numbers.items[@intCast(index)] +%= 1;
    body.id = .{
        .broad_phase = false,
        .sequence_number = self.sequence_numbers.items[@intCast(index)],
        .body_index = @intCast(index),
    };
    self.bodies.items[@intCast(index)] = body;
    self.num_bodies += 1;
}

fn internal_destroy(self: *BodyManager, id: Body.BodyID) void {
    std.debug.assert(self.num_bodies > 0);
    std.debug.assert(!id.is_invalid());
    std.debug.assert(id.body_index < self.bodies.items.len);
    const body = self.bodies.items[@intCast(id.body_index)];
    std.debug.assert(body != null);
    std.debug.assert(Body.BodyID.eql(body.?.id, id));
    self.num_bodies -= 1;

    self.body_index_pool.return_index(@intCast(id.body_index)) catch |err| switch (err) {
        error.InvalidIndex => std.debug.assert(false), // must never double-free an index
        error.OutOfMemory => {}, // index leaks under memory pressure; the body is still freed
    };
    self.bodies.items[@intCast(id.body_index)] = null;
}

test "BodyManager create/destroy recycles indices" {
    var bm = try BodyManager.init(std.testing.allocator);
    defer bm.deinit();

    const a = try bm.create_and_register_body();
    const b = try bm.create_and_register_body();
    try std.testing.expect(!Body.BodyID.eql(a.id, b.id));
    try std.testing.expectEqual(@as(usize, 2), bm.num_bodies);

    const a_id = a.id;
    bm.destroy_body(a_id);
    try std.testing.expectEqual(@as(usize, 1), bm.num_bodies);
    try std.testing.expect(bm.get_body(a_id) == null); // stale id rejected

    // Next allocation reuses index 0 with a bumped sequence number.
    const c = try bm.create_and_register_body();
    try std.testing.expectEqual(a_id.body_index, c.id.body_index);
    try std.testing.expect(!Body.BodyID.eql(a_id, c.id));
    try std.testing.expectEqual(@as(usize, 2), bm.num_bodies);
}
