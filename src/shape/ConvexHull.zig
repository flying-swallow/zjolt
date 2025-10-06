const zla = @import("zla");
const std = @import("std");


const Self = @This();

pub const Face = struct {
    first_vertex: u16, // first index in vertex idx to use
    num_vertices: u16, // number of vertices in this face
};

pub const Point = struct {
    position: zla.Vec3f32, //Position of vertex
    num_faces: u32, //Number of faces sharing this vertex
    faces: [3]u32 // Indices of 3 neighboring faces with the biggest difference in normal (used to shift vertices for convex radius)
};

local_bounds: zla.geom.AABBf32 = .empty,
center_of_mass: zla.Vec3f32 = .{0, 0, 0},
inertia: zla.Mat4f32 = .identity,
convex_radius: f32 = 0.0,
volume: f32 = 0.0,
inner_radius: f32 = 0.0,
points: std.ArrayList(Point) = .empty,
faces: std.ArrayList(Face) = .empty,
planes: std.ArrayList(zla.geom.Planef32) = .empty,
