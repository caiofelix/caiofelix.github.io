//! Core 64-bit 2x2 Rubik's Cube Engine (`Cube2x2`).
const std = @import("std");
const Io = std.Io;

pub const swar = @import("swar.zig");
pub const solver = @import("solver.zig");
pub const cube3x3 = @import("cube3x3.zig");
pub const solver3x3 = @import("solver3x3.zig");

/// Standard WCA Western Color Scheme.
pub const Color = enum(u3) {
    W = 0, // White  (U)
    Y = 1, // Yellow (D)
    G = 2, // Green  (F)
    B = 3, // Blue   (B)
    R = 4, // Red    (R)
    O = 5, // Orange (L)

    pub fn letter(self: Color) u8 {
        return switch (self) {
            .W => 'W',
            .Y => 'Y',
            .G => 'G',
            .B => 'B',
            .R => 'R',
            .O => 'O',
        };
    }

    pub fn fromChar(ch: u8) error{InvalidColor}!Color {
        return switch (std.ascii.toUpper(ch)) {
            'W' => .W,
            'Y' => .Y,
            'G' => .G,
            'B' => .B,
            'R' => .R,
            'O' => .O,
            else => error.InvalidColor,
        };
    }

    /// 24-bit TrueColor ANSI tile with contrasting bold text.
    pub fn ansiTile(self: Color) []const u8 {
        return switch (self) {
            .W => "\x1b[48;2;240;240;240m\x1b[38;2;20;20;20m\x1b[1m W \x1b[0m",
            .Y => "\x1b[48;2;245;215;0m\x1b[38;2;20;20;20m\x1b[1m Y \x1b[0m",
            .G => "\x1b[48;2;0;175;70m\x1b[38;2;255;255;255m\x1b[1m G \x1b[0m",
            .B => "\x1b[48;2;20;100;230m\x1b[38;2;255;255;255m\x1b[1m B \x1b[0m",
            .R => "\x1b[48;2;220;35;35m\x1b[38;2;255;255;255m\x1b[1m R \x1b[0m",
            .O => "\x1b[48;2;255;135;0m\x1b[38;2;20;20;20m\x1b[1m O \x1b[0m",
        };
    }
};

/// The 8 physical corner pieces (and home slots), ordered clockwise on U (0..3) and D (4..7).
pub const CornerId = enum(u3) {
    urf = 0,
    ufl = 1,
    ulb = 2,
    ubr = 3,
    dfr = 4,
    drb = 5,
    dbl = 6,
    dlf = 7,

    pub fn name(self: CornerId) []const u8 {
        return @tagName(self);
    }
};

/// Permanent 3-sticker color table for each corner piece, listed in clockwise
/// order around the vertex starting from its U/D ("North Star": White/Yellow) sticker.
pub const CORNER_COLORS: [8][3]Color = .{
    .{ .W, .R, .G }, // 0: urf [U, R, F]
    .{ .W, .G, .O }, // 1: ufl [U, F, L]
    .{ .W, .O, .B }, // 2: ulb [U, L, B]
    .{ .W, .B, .R }, // 3: ubr [U, B, R]
    .{ .Y, .G, .R }, // 4: dfr [D, F, R]
    .{ .Y, .R, .B }, // 5: drb [D, R, B]
    .{ .Y, .B, .O }, // 6: dbl [D, B, L]
    .{ .Y, .O, .G }, // 7: dlf [D, L, F]
};

/// 1-byte (8-bit) packed corner representation:
///   bits 0..2: `id`    (0..7)
///   bits 3..4: `twist` (0 = oriented, 1 = CW, 2 = CCW)
///   bits 5..7: `_pad`  (always 0; provides SWAR arithmetic headroom)
pub const Corner = packed struct(u8) {
    id: CornerId,
    twist: u2 = 0,
    _pad: u3 = 0,

    pub inline fn twisted(self: Corner, delta: u2) Corner {
        return .{
            .id = self.id,
            .twist = @intCast((@as(u3, self.twist) + delta) % 3),
        };
    }

    /// Returns the sticker color pointing in slot direction `dir` (0, 1, or 2).
    pub inline fn colorAt(self: Corner, dir: u2) Color {
        const idx: usize = (@as(usize, dir) + 3 - @as(usize, self.twist)) % 3;
        return CORNER_COLORS[@intFromEnum(self.id)][idx];
    }

    pub inline fn toByte(self: Corner) u8 {
        return @bitCast(self);
    }
};

/// All 18 standard face turns in Half-Turn Metric (HTM).
pub const Move = enum(u5) {
    U,
    U_prime,
    U2,
    D,
    D_prime,
    D2,
    R,
    R_prime,
    R2,
    L,
    L_prime,
    L2,
    F,
    F_prime,
    F2,
    B,
    B_prime,
    B2,

    pub fn notation(self: Move) []const u8 {
        return switch (self) {
            .U => "U",
            .U_prime => "U'",
            .U2 => "U2",
            .D => "D",
            .D_prime => "D'",
            .D2 => "D2",
            .R => "R",
            .R_prime => "R'",
            .R2 => "R2",
            .L => "L",
            .L_prime => "L'",
            .L2 => "L2",
            .F => "F",
            .F_prime => "F'",
            .F2 => "F2",
            .B => "B",
            .B_prime => "B'",
            .B2 => "B2",
        };
    }

    pub fn inverse(self: Move) Move {
        return switch (self) {
            .U => .U_prime,
            .U_prime => .U,
            .U2 => .U2,
            .D => .D_prime,
            .D_prime => .D,
            .D2 => .D2,
            .R => .R_prime,
            .R_prime => .R,
            .R2 => .R2,
            .L => .L_prime,
            .L_prime => .L,
            .L2 => .L2,
            .F => .F_prime,
            .F_prime => .F,
            .F2 => .F2,
            .B => .B_prime,
            .B_prime => .B,
            .B2 => .B2,
        };
    }

    pub fn parse(token: []const u8) error{InvalidMove}!Move {
        const map = .{
            .{ "U", Move.U },
            .{ "U'", Move.U_prime },
            .{ "U2", Move.U2 },
            .{ "D", Move.D },
            .{ "D'", Move.D_prime },
            .{ "D2", Move.D2 },
            .{ "R", Move.R },
            .{ "R'", Move.R_prime },
            .{ "R2", Move.R2 },
            .{ "L", Move.L },
            .{ "L'", Move.L_prime },
            .{ "L2", Move.L2 },
            .{ "F", Move.F },
            .{ "F'", Move.F_prime },
            .{ "F2", Move.F2 },
            .{ "B", Move.B },
            .{ "B'", Move.B_prime },
            .{ "B2", Move.B2 },
        };
        inline for (map) |entry| {
            if (std.mem.eql(u8, token, entry[0])) return entry[1];
        }
        return error.InvalidMove;
    }
};

/// 24 unfolded sticker colors (each face indexed `[0: top-left, 1: top-right, 2: bottom-left, 3: bottom-right]`).
pub const Facelets = struct {
    u: [4]Color,
    d: [4]Color,
    f: [4]Color,
    b: [4]Color,
    r: [4]Color,
    l: [4]Color,
};

/// Entire 2x2 Rubik's Cube packed into a single 64-bit integer register (`u64`).
/// Solved state = `0x0706_0504_0302_0100`.
pub const Cube2x2 = packed struct(u64) {
    // Lower 32 bits: U layer clockwise
    urf: Corner = .{ .id = .urf },
    ufl: Corner = .{ .id = .ufl },
    ulb: Corner = .{ .id = .ulb },
    ubr: Corner = .{ .id = .ubr },

    // Upper 32 bits: D layer clockwise
    dfr: Corner = .{ .id = .dfr },
    drb: Corner = .{ .id = .drb },
    dbl: Corner = .{ .id = .dbl },
    dlf: Corner = .{ .id = .dlf },

    pub const solved: Cube2x2 = .{};

    pub inline fn toRaw(self: Cube2x2) u64 {
        return @bitCast(self);
    }

    pub inline fn fromRaw(raw: u64) Cube2x2 {
        return @bitCast(raw);
    }

    pub inline fn eql(a: Cube2x2, b: Cube2x2) bool {
        return a == b;
    }

    // ------------------------------------------------------------------------
    // Readable Struct-Based Quarter Turns (reference implementation)
    // ------------------------------------------------------------------------

    pub fn moveUStruct(c: Cube2x2) Cube2x2 {
        var next = c;
        next.ufl = c.urf;
        next.ulb = c.ufl;
        next.ubr = c.ulb;
        next.urf = c.ubr;
        return next;
    }

    pub fn moveDStruct(c: Cube2x2) Cube2x2 {
        var next = c;
        next.drb = c.dfr;
        next.dbl = c.drb;
        next.dlf = c.dbl;
        next.dfr = c.dlf;
        return next;
    }

    pub fn moveRStruct(c: Cube2x2) Cube2x2 {
        var next = c;
        next.ubr = c.urf.twisted(1);
        next.drb = c.ubr.twisted(2);
        next.dfr = c.drb.twisted(1);
        next.urf = c.dfr.twisted(2);
        return next;
    }

    pub fn moveLStruct(c: Cube2x2) Cube2x2 {
        var next = c;
        next.ufl = c.ulb.twisted(1);
        next.dlf = c.ufl.twisted(2);
        next.dbl = c.dlf.twisted(1);
        next.ulb = c.dbl.twisted(2);
        return next;
    }

    pub fn moveFStruct(c: Cube2x2) Cube2x2 {
        var next = c;
        next.urf = c.ufl.twisted(1);
        next.dfr = c.urf.twisted(2);
        next.dlf = c.dfr.twisted(1);
        next.ufl = c.dlf.twisted(2);
        return next;
    }

    pub fn moveBStruct(c: Cube2x2) Cube2x2 {
        var next = c;
        next.ulb = c.ubr.twisted(1);
        next.dbl = c.ulb.twisted(2);
        next.drb = c.dbl.twisted(1);
        next.ubr = c.drb.twisted(2);
        return next;
    }

    /// Applies any of the 18 moves using the readable struct implementation.
    pub fn applyStruct(self: Cube2x2, move: Move) Cube2x2 {
        return switch (move) {
            .U => self.moveUStruct(),
            .U2 => self.moveUStruct().moveUStruct(),
            .U_prime => self.moveUStruct().moveUStruct().moveUStruct(),
            .D => self.moveDStruct(),
            .D2 => self.moveDStruct().moveDStruct(),
            .D_prime => self.moveDStruct().moveDStruct().moveDStruct(),
            .R => self.moveRStruct(),
            .R2 => self.moveRStruct().moveRStruct(),
            .R_prime => self.moveRStruct().moveRStruct().moveRStruct(),
            .L => self.moveLStruct(),
            .L2 => self.moveLStruct().moveLStruct(),
            .L_prime => self.moveLStruct().moveLStruct().moveLStruct(),
            .F => self.moveFStruct(),
            .F2 => self.moveFStruct().moveFStruct(),
            .F_prime => self.moveFStruct().moveFStruct().moveFStruct(),
            .B => self.moveBStruct(),
            .B2 => self.moveBStruct().moveBStruct(),
            .B_prime => self.moveBStruct().moveBStruct().moveBStruct(),
        };
    }

    /// Fast SWAR register-level move application (default `.apply`).
    pub inline fn apply(self: Cube2x2, move: Move) Cube2x2 {
        return fromRaw(swar.apply(self.toRaw(), move));
    }

    /// Parses and applies a whitespace-separated sequence like `"R U R' U'"`.
    pub fn applySequence(self: Cube2x2, seq: []const u8) error{InvalidMove}!Cube2x2 {
        var cur = self;
        var it = std.mem.tokenizeAny(u8, seq, " \t\r\n,");
        while (it.next()) |tok| {
            const m = try Move.parse(tok);
            cur = cur.apply(m);
        }
        return cur;
    }

    /// Projects the 8 `(id, twist)` corners onto the 24 facelet colors of an unfolded 2x2 net.
    pub fn toFacelets(self: Cube2x2) Facelets {
        return .{
            // U face (top=B, bottom=F, left=L, right=R)
            .u = .{
                self.ulb.colorAt(0), self.ubr.colorAt(0),
                self.ufl.colorAt(0), self.urf.colorAt(0),
            },
            // D face (top=F, bottom=B, left=L, right=R)
            .d = .{
                self.dlf.colorAt(0), self.dfr.colorAt(0),
                self.dbl.colorAt(0), self.drb.colorAt(0),
            },
            // F face (top=U, bottom=D, left=L, right=R)
            .f = .{
                self.ufl.colorAt(1), self.urf.colorAt(2),
                self.dlf.colorAt(2), self.dfr.colorAt(1),
            },
            // B face (top=U, bottom=D, left=R, right=L)
            .b = .{
                self.ubr.colorAt(1), self.ulb.colorAt(2),
                self.drb.colorAt(2), self.dbl.colorAt(1),
            },
            // R face (top=U, bottom=D, left=F, right=B)
            .r = .{
                self.urf.colorAt(1), self.ubr.colorAt(2),
                self.dfr.colorAt(2), self.drb.colorAt(1),
            },
            // L face (top=U, bottom=D, left=B, right=F)
            .l = .{
                self.ulb.colorAt(1), self.ufl.colorAt(2),
                self.dbl.colorAt(2), self.dlf.colorAt(1),
            },
        };
    }

    /// Renders a colored 2D unfolded cube net + 64-bit register hex breakdown to `writer`.
    pub fn renderTerminal(self: Cube2x2, writer: *Io.Writer) Io.Writer.Error!void {
        const net = self.toFacelets();
        const raw = self.toRaw();

        try writer.print("  u64 hex : 0x{X:0>4}_{X:0>4}_{X:0>4}_{X:0>4}\n", .{
            @as(u16, @truncate(raw >> 48)),
            @as(u16, @truncate(raw >> 32)),
            @as(u16, @truncate(raw >> 16)),
            @as(u16, @truncate(raw)),
        });

        const corners = [8]struct { slot: []const u8, c: Corner }{
            .{ .slot = "dlf", .c = self.dlf },
            .{ .slot = "dbl", .c = self.dbl },
            .{ .slot = "drb", .c = self.drb },
            .{ .slot = "dfr", .c = self.dfr },
            .{ .slot = "ubr", .c = self.ubr },
            .{ .slot = "ulb", .c = self.ulb },
            .{ .slot = "ufl", .c = self.ufl },
            .{ .slot = "urf", .c = self.urf },
        };

        try writer.writeAll("  slots   : ");
        for (corners, 0..) |item, i| {
            if (i == 4) try writer.writeAll("| ");
            try writer.print("{s}={s}:{d}(0x{X:0>2}) ", .{
                item.slot,
                item.c.id.name(),
                item.c.twist,
                item.c.toByte(),
            });
        }
        try writer.writeAll("\n\n");

        // Top (U)
        try writer.print("           {s}{s}\n", .{ net.u[0].ansiTile(), net.u[1].ansiTile() });
        try writer.print("           {s}{s}\n\n", .{ net.u[2].ansiTile(), net.u[3].ansiTile() });

        // Middle band: L  F  R  B
        try writer.print("   {s}{s}  {s}{s}  {s}{s}  {s}{s}\n", .{
            net.l[0].ansiTile(), net.l[1].ansiTile(),
            net.f[0].ansiTile(), net.f[1].ansiTile(),
            net.r[0].ansiTile(), net.r[1].ansiTile(),
            net.b[0].ansiTile(), net.b[1].ansiTile(),
        });
        try writer.print("   {s}{s}  {s}{s}  {s}{s}  {s}{s}\n\n", .{
            net.l[2].ansiTile(), net.l[3].ansiTile(),
            net.f[2].ansiTile(), net.f[3].ansiTile(),
            net.r[2].ansiTile(), net.r[3].ansiTile(),
            net.b[2].ansiTile(), net.b[3].ansiTile(),
        });

        // Bottom (D)
        try writer.print("           {s}{s}\n", .{ net.d[0].ansiTile(), net.d[1].ansiTile() });
        try writer.print("           {s}{s}\n", .{ net.d[2].ansiTile(), net.d[3].ansiTile() });
    }

    pub const ConfigError = error{
        InvalidColor,
        InvalidFaceLabel,
        DuplicateFace,
        MissingFace,
        WrongStickerCount,
        InvalidCornerColors,
        DuplicateCornerPiece,
        UnsolvableCornerTwist,
        InvalidHexFormat,
        InvalidRawCubeState,
    };

    fn decodeCorner(c0: Color, c1: Color, c2: Color) ConfigError!Corner {
        const obs = [3]Color{ c0, c1, c2 };
        for (CORNER_COLORS, 0..) |piece_colors, id_usize| {
            var twist: u2 = 0;
            while (twist < 3) : (twist += 1) {
                const t: usize = twist;
                if (obs[t] == piece_colors[0] and
                    obs[(t + 1) % 3] == piece_colors[1] and
                    obs[(t + 2) % 3] == piece_colors[2])
                {
                    return .{
                        .id = @enumFromInt(@as(u3, @intCast(id_usize))),
                        .twist = twist,
                    };
                }
            }
        }
        return error.InvalidCornerColors;
    }

    /// Validates that a `Cube2x2` contains all 8 unique corner pieces (0..7),
    /// clean `_pad == 0` bits, valid twists `0..2`, and legal total twist (`sum % 3 == 0`).
    pub fn validate(self: Cube2x2) ConfigError!void {
        const corners = [8]Corner{
            self.urf, self.ufl, self.ulb, self.ubr,
            self.dfr, self.drb, self.dbl, self.dlf,
        };
        var seen_mask: u8 = 0;
        var twist_sum: u32 = 0;
        for (corners) |c| {
            if (c._pad != 0 or c.twist > 2) return error.InvalidRawCubeState;
            const bit = @as(u8, 1) << @intFromEnum(c.id);
            if ((seen_mask & bit) != 0) return error.DuplicateCornerPiece;
            seen_mask |= bit;
            twist_sum += c.twist;
        }
        if (twist_sum % 3 != 0) return error.UnsolvableCornerTwist;
    }

    /// Reconstructs and validates a 64-bit `Cube2x2` from 24 facelet sticker colors.
    pub fn fromFacelets(net: Facelets) ConfigError!Cube2x2 {
        const cube = Cube2x2{
            .urf = try decodeCorner(net.u[3], net.r[0], net.f[1]),
            .ufl = try decodeCorner(net.u[2], net.f[0], net.l[1]),
            .ulb = try decodeCorner(net.u[0], net.l[0], net.b[1]),
            .ubr = try decodeCorner(net.u[1], net.b[0], net.r[1]),
            .dfr = try decodeCorner(net.d[1], net.f[3], net.r[2]),
            .drb = try decodeCorner(net.d[3], net.r[3], net.b[2]),
            .dbl = try decodeCorner(net.d[2], net.b[3], net.l[2]),
            .dlf = try decodeCorner(net.d[0], net.l[3], net.f[2]),
        };
        try cube.validate();
        return cube;
    }

    /// Parses a cube configuration from either:
    /// 1. Labeled faces in any order: `"U:WWWW F:GGGG R:RRRR B:BBBB L:OOOO D:YYYY"`
    /// 2. 24 color letters in unfolded net order (`U L F R B D`): `"WWWW OOOO GGGG RRRR BBBB YYYY"`
    /// Each face's 4 colors are ordered `[Top-Left, Top-Right, Bottom-Left, Bottom-Right]`.
    pub fn parseColors(input: []const u8) ConfigError!Cube2x2 {
        var net: Facelets = undefined;

        if (std.mem.indexOfAny(u8, input, ":=") != null) {
            var face_seen: u8 = 0;
            var i: usize = 0;
            while (i < input.len) {
                while (i < input.len and (std.ascii.isWhitespace(input[i]) or input[i] == ',')) : (i += 1) {}
                if (i >= input.len) break;

                const face_ch = std.ascii.toUpper(input[i]);
                i += 1;
                while (i < input.len and std.ascii.isWhitespace(input[i])) : (i += 1) {}
                if (i >= input.len or (input[i] != ':' and input[i] != '=')) return error.InvalidFaceLabel;
                i += 1;

                var colors: [4]Color = undefined;
                var count: usize = 0;
                while (count < 4) {
                    while (i < input.len and std.ascii.isWhitespace(input[i])) : (i += 1) {}
                    if (i >= input.len) return error.WrongStickerCount;
                    colors[count] = try Color.fromChar(input[i]);
                    count += 1;
                    i += 1;
                }

                const target: struct { bit: u8, ptr: *[4]Color } = switch (face_ch) {
                    'U' => .{ .bit = 1 << 0, .ptr = &net.u },
                    'D' => .{ .bit = 1 << 1, .ptr = &net.d },
                    'F' => .{ .bit = 1 << 2, .ptr = &net.f },
                    'B' => .{ .bit = 1 << 3, .ptr = &net.b },
                    'R' => .{ .bit = 1 << 4, .ptr = &net.r },
                    'L' => .{ .bit = 1 << 5, .ptr = &net.l },
                    else => return error.InvalidFaceLabel,
                };
                if ((face_seen & target.bit) != 0) return error.DuplicateFace;
                face_seen |= target.bit;
                target.ptr.* = colors;
            }
            if (face_seen != 0b0011_1111) return error.MissingFace;
        } else {
            // Unlabeled 24-sticker string in unfolded net order: U, L, F, R, B, D
            var all: [24]Color = undefined;
            var count: usize = 0;
            for (input) |ch| {
                if (std.ascii.isWhitespace(ch) or ch == ',') continue;
                if (count >= 24) return error.WrongStickerCount;
                all[count] = try Color.fromChar(ch);
                count += 1;
            }
            if (count != 24) return error.WrongStickerCount;
            net.u = all[0..4].*;
            net.l = all[4..8].*;
            net.f = all[8..12].*;
            net.r = all[12..16].*;
            net.b = all[16..20].*;
            net.d = all[20..24].*;
        }

        return fromFacelets(net);
    }

    /// Parses and validates a raw 64-bit hex state like `"0x0A01_0813_0706_0415"`.
    pub fn parseHex(input: []const u8) ConfigError!Cube2x2 {
        var trimmed = std.mem.trim(u8, input, " \t\r\n");
        if (std.mem.startsWith(u8, trimmed, "0x") or std.mem.startsWith(u8, trimmed, "0X")) {
            trimmed = trimmed[2..];
        }
        var clean_buf: [16]u8 = undefined;
        var len: usize = 0;
        for (trimmed) |ch| {
            if (ch == '_') continue;
            if (!std.ascii.isHex(ch) or len >= 16) return error.InvalidHexFormat;
            clean_buf[len] = ch;
            len += 1;
        }
        if (len == 0) return error.InvalidHexFormat;
        const raw = std.fmt.parseUnsigned(u64, clean_buf[0..len], 16) catch return error.InvalidHexFormat;
        const cube = fromRaw(raw);
        try cube.validate();
        return cube;
    }
};

// ============================================================================
// Unit Tests
// ============================================================================

test "solved cube matches exact u64 bit layout" {
    try std.testing.expectEqual(@as(u64, 0x0706_0504_0302_0100), Cube2x2.solved.toRaw());
    const after_u = Cube2x2.solved.apply(.U);
    try std.testing.expectEqual(@as(u64, 0x0706_0504_0201_0003), after_u.toRaw());
}

test "move orders, inverses, and group-theory identities" {
    const quarter_turns = [_]Move{ .U, .D, .R, .L, .F, .B };
    for (quarter_turns) |m| {
        // 4 quarter turns == identity
        var c = Cube2x2.solved;
        for (0..4) |_| c = c.apply(m);
        try std.testing.expectEqual(Cube2x2.solved, c);

        // move followed by inverse == identity
        try std.testing.expectEqual(Cube2x2.solved, Cube2x2.solved.apply(m).apply(m.inverse()));
    }

    // Sexy move (R U R' U') has order 6
    var c = Cube2x2.solved;
    for (0..6) |_| c = try c.applySequence("R U R' U'");
    try std.testing.expectEqual(Cube2x2.solved, c);

    // (L' U' L U)^6 == solved and (F R F' R')^6 == solved and (B D B' D')^6 == solved
    for ([_][]const u8{ "L' U' L U", "F R F' R'", "B D B' D'" }) |alg| {
        var state = Cube2x2.solved;
        for (0..6) |_| state = try state.applySequence(alg);
        try std.testing.expectEqual(Cube2x2.solved, state);
    }

    // On a 2x2 (corners only), (R U) has exact order 15
    c = Cube2x2.solved;
    for (1..15) |_| {
        c = try c.applySequence("R U");
        try std.testing.expect(!c.eql(Cube2x2.solved));
    }
    c = try c.applySequence("R U");
    try std.testing.expectEqual(Cube2x2.solved, c);
}

test "SWAR bitwise moves match struct moves bit-for-bit across random scrambles" {
    const all_moves = std.enums.values(Move);
    var prng = std.Random.DefaultPrng.init(0xC0BE_2026);
    const rand = prng.random();

    var cube = Cube2x2.solved;
    for (0..500) |_| {
        // Check all 18 moves from current scrambled state
        for (all_moves) |m| {
            const via_struct = cube.applyStruct(m).toRaw();
            const via_swar = swar.apply(cube.toRaw(), m);
            try std.testing.expectEqual(via_struct, via_swar);
        }
        // Advance to next random state
        const next_move = all_moves[rand.uintLessThan(usize, all_moves.len)];
        cube = cube.apply(next_move);
    }
}

fn rotateFaceCW(face: [4]Color) [4]Color {
    // [0:TL, 1:TR, 2:BL, 3:BR] rotated 90 deg CW:
    // new TL = BL(2), new TR = TL(0), new BR = TR(1), new BL = BR(3)
    return .{ face[2], face[0], face[3], face[1] };
}

test "facelet colors match direct 2D sticker rotations on all 6 faces" {
    // Scramble first so all 24 sticker positions hold distinct combinations
    const base = try Cube2x2.solved.applySequence("R U F' L D' B");
    const n = base.toFacelets();

    // Verify U on facelets directly
    {
        var exp = n;
        exp.u = rotateFaceCW(n.u);
        exp.l[0] = n.f[0];
        exp.l[1] = n.f[1];
        exp.b[0] = n.l[0];
        exp.b[1] = n.l[1];
        exp.r[0] = n.b[0];
        exp.r[1] = n.b[1];
        exp.f[0] = n.r[0];
        exp.f[1] = n.r[1];
        try std.testing.expectEqual(exp, base.apply(.U).toFacelets());
    }

    // Verify D on facelets directly
    {
        var exp = n;
        exp.d = rotateFaceCW(n.d);
        exp.r[2] = n.f[2];
        exp.r[3] = n.f[3];
        exp.b[2] = n.r[2];
        exp.b[3] = n.r[3];
        exp.l[2] = n.b[2];
        exp.l[3] = n.b[3];
        exp.f[2] = n.l[2];
        exp.f[3] = n.l[3];
        try std.testing.expectEqual(exp, base.apply(.D).toFacelets());
    }

    // Verify R on facelets directly
    {
        var exp = n;
        exp.r = rotateFaceCW(n.r);
        exp.u[1] = n.f[1];
        exp.u[3] = n.f[3];
        exp.b[0] = n.u[3];
        exp.b[2] = n.u[1];
        exp.d[1] = n.b[2];
        exp.d[3] = n.b[0];
        exp.f[1] = n.d[1];
        exp.f[3] = n.d[3];
        try std.testing.expectEqual(exp, base.apply(.R).toFacelets());
    }

    // Verify L on facelets directly
    {
        var exp = n;
        exp.l = rotateFaceCW(n.l);
        exp.f[0] = n.u[0];
        exp.f[2] = n.u[2];
        exp.d[0] = n.f[0];
        exp.d[2] = n.f[2];
        exp.b[3] = n.d[0];
        exp.b[1] = n.d[2];
        exp.u[0] = n.b[3];
        exp.u[2] = n.b[1];
        try std.testing.expectEqual(exp, base.apply(.L).toFacelets());
    }

    // Verify F on facelets directly
    {
        var exp = n;
        exp.f = rotateFaceCW(n.f);
        exp.r[0] = n.u[2];
        exp.r[2] = n.u[3];
        exp.d[1] = n.r[0];
        exp.d[0] = n.r[2];
        exp.l[1] = n.d[0];
        exp.l[3] = n.d[1];
        exp.u[3] = n.l[1];
        exp.u[2] = n.l[3];
        try std.testing.expectEqual(exp, base.apply(.F).toFacelets());
    }

    // Verify B on facelets directly
    {
        var exp = n;
        exp.b = rotateFaceCW(n.b);
        exp.l[0] = n.u[1];
        exp.l[2] = n.u[0];
        exp.d[2] = n.l[0];
        exp.d[3] = n.l[2];
        exp.r[3] = n.d[2];
        exp.r[1] = n.d[3];
        exp.u[1] = n.r[3];
        exp.u[0] = n.r[1];
        try std.testing.expectEqual(exp, base.apply(.B).toFacelets());
    }
}

test "fromFacelets, parseColors, and parseHex round-trip scrambled configurations" {
    const all_moves = std.enums.values(Move);
    var prng = std.Random.DefaultPrng.init(0xFACE_2026);
    const rand = prng.random();

    var cube = Cube2x2.solved;
    for (0..200) |_| {
        const net = cube.toFacelets();
        const reconstructed = try Cube2x2.fromFacelets(net);
        try std.testing.expectEqual(cube, reconstructed);
        cube = cube.apply(all_moves[rand.uintLessThan(usize, all_moves.len)]);
    }

    // Labeled face colors (in arbitrary face order!) matching "R U2 F' D' L B2"
    const expected = try Cube2x2.solved.applySequence("R U2 F' D' L B2");
    const parsed_labeled = try Cube2x2.parseColors("U:YYYR F:GYOR R:BGWW B:OORG L:BROW D:BBWG");
    try std.testing.expectEqual(expected, parsed_labeled);

    // Unlabeled 24-letter net order (U L F R B D)
    const parsed_net = try Cube2x2.parseColors("YYYR BROW GYOR BGWW OORG BBWG");
    try std.testing.expectEqual(expected, parsed_net);

    // Raw 64-bit hex input
    const parsed_hex = try Cube2x2.parseHex("0x0A01_0813_0706_0415");
    try std.testing.expectEqual(expected, parsed_hex);

    // Illegal single-corner twist in hex is caught immediately
    try std.testing.expectError(error.UnsolvableCornerTwist, Cube2x2.parseHex("0x0706_0504_0302_0108"));
}

test {
    _ = swar;
    _ = solver;
    _ = cube3x3;
    _ = solver3x3;
}
