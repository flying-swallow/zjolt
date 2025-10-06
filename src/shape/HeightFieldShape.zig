const zla = @import("zla");

pub const RangeBlock = struct {
    min: [4]u16,
    max: [4]u16
};

/// The height field is a surface defined by: mOffset + mScale * (x, mHeightSamples[y * mSampleCount + x], y).
/// where x and y are integers in the range x and y e [0, mSampleCount - 1].
offset: zla.Vec3f32 = .{  0,  0,  0 },
scale: zla.Vec3f32 = .{  1,  1,  1 },


// Height data,
sample_count: u32 = 0,
block_size: u32 = 2,
height_sample_size: u32 = 0,
range_block_size: u32 = 0,
active_edige_size: u32 = 0,
bits_per_sample: u8 = 0,
sample_mask: u8 = 0xff,
min_sample: u16 = 0xffff,
max_sample: u16 = 0xffff,
range_blocks: []RangeBlock,
height_samples: []u8,
active_edges: []u8,


// TODO: materials
material_indeces : []u8,
num_bits_per_material_index: u8,

