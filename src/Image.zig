const Image = @This();

const std = @import("std");
const Allocator = std.mem.Allocator;

const vec = @import("vec.zig");
const Color = vec.Color;

// In pixels.
width: u32,
height: u32,
pixels: []Rgba8,

const Rgba8 = packed struct(u32) {
    r: u8,
    g: u8,
    b: u8,
    a: u8 = 255,
};

pub const Format = enum {
    ppm,
    ppm6,
};

pub const Error = error{
    InvalidHeader,
    InvalidFileFormat,
    // Too many colors since we assume 0-255 only.
    TooManyColors,
};

pub fn init(io: std.Io, allocator: Allocator, file_type: Format, file_name: []const u8) !Image {
    switch (file_type) {
        .ppm6 => {
            const cwd = std.Io.Dir.cwd();
            const file = try cwd.openFile(io, file_name, .{});
            defer file.close(io);

            var read_buf: [1024]u8 = undefined;

            var file_reader = file.reader(io, &read_buf);
            const reader = &file_reader.interface;

            var line_buffer = std.Io.Writer.Allocating.init(allocator);
            defer line_buffer.deinit();

            const ParserState = enum {
                start,
                p6_done,
                dimensions_done,
                header_done,
                pixels_done,
            };
            var parser_state = ParserState.Start;

            var image: Image = undefined;
            var max_color_value: u8 = 0;

            // .Start "P6\n" => .P6Read "%d %d\n" => .DimensionsRead "%d\n" => .HeaderDone
            // Ignores comments in file header (should be of form "#"++... but for now its any non compliant line)
            while (parser_state != .header_done) {
                _ = try reader.streamDelimiter(&line_buffer.writer, '\n');
                switch (parser_state) {
                    .start => {
                        if (std.mem.eql(u8, line_buffer.written(), "P6")) {
                            parser_state = .p6_done;
                        }
                    },
                    .p6_done => {
                        if (!std.mem.startsWith(u8, line_buffer.written(), "#")) {
                            const image_dimensions = line_buffer.written();
                            const idx = if (std.mem.find(u8, image_dimensions, " ")) |i|
                                i
                            else
                                Error.InvalidHeader;

                            image.width = try std.fmt.parseInt(u16, image_dimensions[0..idx], 10);
                            while (image_dimensions[idx] == ' ') {
                                idx += 1;
                            }
                            image.height = try std.fmt.parseInt(u16, image_dimensions[idx..], 10);
                            parser_state = .dimensions_done;
                        }
                    },
                    .dimensions_done => {
                        if (!std.mem.startsWith(u8, line_buffer.written(), "#")) {
                            max_color_value = try std.fmt.parseInt(u8, line_buffer.written(), 10);
                            parser_state = .header_done;
                        }
                    },
                    else => {},
                }

                line_buffer.clearRetainingCapacity();
                // Toss away the '\n'
                reader.toss(1);
            }
            image.pixels = try allocator.alloc(Rgba8, image.width * image.height);
            errdefer allocator.free(image.pixel);

            // Now the binary color data
            var written: usize = 0;
            var color_buffer: [60]u8 = undefined;
            while (parser_state != .pixels_done) {
                written = try reader.readSliceShort(color_buffer[0..]);
                if (written < 60) parser_state = .pixels_done;

                var idx: usize = 0;
                while (idx < written) : (idx += 3) {
                    var color: Color = undefined;
                    color[0] = @as(f32, @floatFromInt(color_buffer[idx + 0])) / 255.0;
                    color[1] = @as(f32, @floatFromInt(color_buffer[idx + 1])) / 255.0;
                    color[2] = @as(f32, @floatFromInt(color_buffer[idx + 2])) / 255.0;
                    try image.pixels.append(allocator, color);
                }
            }
            return image;
        },
        .ppm => {
            // P3\n
            // image_width image_height\n
            // 255\n
            // R G B\n
            // R G B\n...
            const cwd = std.Io.Dir.cwd();
            const file = try cwd.openFile(io, file_name, .{});
            defer file.close(io);

            var read_buf: [1024]u8 = undefined;

            var file_reader = file.reader(io, &read_buf);
            const reader = &file_reader.interface;

            var line_buffer = std.Io.Writer.Allocating.init(allocator);
            defer line_buffer.deinit();

            _ = try reader.streamDelimiter(&line_buffer.writer, '\n');
            const header = line_buffer.written();
            if (!std.mem.eql(u8, "P3", header)) {
                return Error.InvalidHeader;
            }
            line_buffer.clearRetainingCapacity();
            reader.toss(1);

            _ = try reader.streamDelimiter(&line_buffer.writer, '\n');
            const image_dim = line_buffer.written();
            var idx: usize = 0;
            while (image_dim[idx] != ' ') {
                idx += 1;
            }
            const image_width = try std.fmt.parseInt(u32, image_dim[0..idx], 10);
            while (image_dim[idx] == ' ') {
                idx += 1;
            }
            const image_height = try std.fmt.parseInt(u32, image_dim[idx..], 10);
            line_buffer.clearRetainingCapacity();
            reader.toss(1);

            _ = try reader.streamDelimiter(&line_buffer.writer, '\n');
            const colors = line_buffer.written();
            if (!std.mem.eql(u8, "255", colors)) {
                return Error.TooManyColors;
            }
            line_buffer.clearRetainingCapacity();
            reader.toss(1);

            var total_pixels: u32 = 0;
            const image_size = image_width * image_height;
            var pixels = try allocator.alloc(Rgba8, image_width * image_height);
            errdefer allocator.free(pixels);
            for (0..image_size) |pixel_idx| {
                if (total_pixels > image_size) {
                    return Error.InvalidFileFormat;
                }
                _ = reader.streamDelimiter(&line_buffer.writer, '\n') catch |err| switch (err) {
                    error.EndOfStream => break,
                    else => return err,
                };
                const pix = line_buffer.written();
                const rgba = try parseRgba8(pix);
                pixels[pixel_idx] = rgba;

                line_buffer.clearRetainingCapacity();
                reader.toss(1);
                total_pixels += 1;
            }

            return .{
                .width = image_width,
                .height = image_height,
                .pixels = pixels,
            };
        },
    }
}

pub fn deinit(self: *Image, allocator: Allocator) void {
    self.pixels.deinit(allocator);
}

pub fn pixelColor(self: Image, x: u32, y: u32) Color {
    const p = self.pixels[(self.height - y) * self.width + x];
    const v: @Vector(3, u8) = .{ p.r, p.g, p.b };
    return @as(Color, @floatFromInt(v)) * vec.splat(1.0 / 255.0);
}

// Expects rbg to be of the form "ddd ddd ddd"
// where "d" is a digit 0-9 or not there
// ex: "255 1 90"
fn parseRgba8(rgb: []u8) !Rgba8 {
    var idx1: usize = 0;
    var idx2: usize = 0;
    while (rgb[idx2] != ' ') {
        idx2 += 1;
    }
    const r = try std.fmt.parseInt(u8, rgb[idx1..idx2], 10);
    while (rgb[idx2] == ' ') {
        idx2 += 1;
    }
    idx1 = idx2;
    while (rgb[idx2] != ' ') {
        idx2 += 1;
    }
    const g = try std.fmt.parseInt(u8, rgb[idx1..idx2], 10);
    while (rgb[idx2] == ' ') {
        idx2 += 1;
    }
    idx1 = idx2;
    const b = try std.fmt.parseInt(u8, rgb[idx1..], 10);
    return .{
        .r = r,
        .g = g,
        .b = b,
    };
}
