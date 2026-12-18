//! 128-Bit 3x3 Rubik's Cube Engine (`Cube3x3` = `Cube2x2` Corners `u64` + `Edges64` `u64`).
//!
//! Because a 3x3 cube's 6 centers are fixed and its 8 corners behave identically to a 2x2:
//!   - Lower 64 bits (`corners: Cube2x2`): reuses the 2x2 SWAR corner engine untouched!
//!   - Upper 64 bits (`edges: Edges64`): packs all 12 edges into `12 * 5 = 60 bits`
//!     (`id: u4` + `flip: u1`) plus 4 zero-padding bits.

const std = @import("std");
const Io = std.Io;
const root = @import("root.zig");
pub const Color = root.Color;
pub const Move = root.Move;
pub const Cube2x2 = root.Cube2x2;

/// The 12 physical edge pieces (and home slots):
///   - `0..3`  (`ur, uf, ul, ub`): U layer clockwise (bits 0..19  -> `u20`)
///   - `4..7`  (`dr, db, dl, df`): D layer clockwise (bits 20..39 -> `u20`)
///   - `8..11` (`fr, fl, bl, br`): Middle E-slice    (bits 40..59 -> `u20`, all have `id >= 8`!)
pub const EdgeId = enum(u4) {
    ur = 0,
    uf = 1,
    ul = 2,
    ub = 3,
    dr = 4,
    db = 5,
    dl = 6,
    df = 7,
    fr = 8,
    fl = 9,
    bl = 10,
    br = 11,

    pub fn name(self: EdgeId) []const u8 {
        return @tagName(self);
    }
};

/// Permanent 2-sticker color table for each edge piece `[dir 0, dir 1]`:
///   - For U/D edges (`0..7`), `dir 0` is the U/D (White/Yellow) sticker.
///   - For E-slice edges (`8..11`), `dir 0` is the F/B (Green/Blue) sticker.
pub const EDGE_COLORS: [12][2]Color = .{
    .{ .W, .R }, // 0:  ur [U, R]
    .{ .W, .G }, // 1:  uf [U, F]
    .{ .W, .O }, // 2:  ul [U, L]
    .{ .W, .B }, // 3:  ub [U, B]
    .{ .Y, .R }, // 4:  dr [D, R]
    .{ .Y, .B }, // 5:  db [D, B]
    .{ .Y, .O }, // 6:  dl [D, L]
    .{ .Y, .G }, // 7:  df [D, F]
    .{ .G, .R }, // 8:  fr [F, R]
    .{ .G, .O }, // 9:  fl [F, L]
    .{ .B, .O }, // 10: bl [B, L]
    .{ .B, .R }, // 11: br [B, R]
};

/// 5-bit packed edge (`id: u4` + `flip: u1`).
pub const Edge = packed struct(u5) {
    id: EdgeId,
    flip: u1 = 0,

    pub inline fn flipped(self: Edge) Edge {
        return .{ .id = self.id, .flip = self.flip ^ 1 };
    }

    pub inline fn colorAt(self: Edge, dir: u1) Color {
        return EDGE_COLORS[@intFromEnum(self.id)][dir ^ self.flip];
    }

    pub inline fn toU5(self: Edge) u5 {
        return @bitCast(self);
    }
};

/// All 12 edges packed into a single 64-bit register (`12 * 5 = 60 bits` + `4` pad bits).
pub const Edges64 = packed struct(u64) {
    // Bits 0..19: U layer clockwise
    ur: Edge = .{ .id = .ur },
    uf: Edge = .{ .id = .uf },
    ul: Edge = .{ .id = .ul },
    ub: Edge = .{ .id = .ub },

    // Bits 20..39: D layer clockwise
    dr: Edge = .{ .id = .dr },
    db: Edge = .{ .id = .db },
    dl: Edge = .{ .id = .dl },
    df: Edge = .{ .id = .df },

    // Bits 40..59: E-slice (middle equator)
    fr: Edge = .{ .id = .fr },
    fl: Edge = .{ .id = .fl },
    bl: Edge = .{ .id = .bl },
    br: Edge = .{ .id = .br },

    _pad: u4 = 0,

    pub const solved: Edges64 = .{};

    pub inline fn toRaw(self: Edges64) u64 {
        return @bitCast(self);
    }

    pub inline fn fromRaw(raw: u64) Edges64 {
        return @bitCast(raw);
    }

    // ------------------------------------------------------------------------
    // Readable Struct Reference Moves
    // ------------------------------------------------------------------------

    pub fn moveUStruct(e: Edges64) Edges64 {
        var next = e;
        next.uf = e.ur;
        next.ul = e.uf;
        next.ub = e.ul;
        next.ur = e.ub;
        return next;
    }

    pub fn moveDStruct(e: Edges64) Edges64 {
        var next = e;
        next.db = e.dr;
        next.dl = e.db;
        next.df = e.dl;
        next.dr = e.df;
        return next;
    }

    pub fn moveRStruct(e: Edges64) Edges64 {
        var next = e;
        next.br = e.ur;
        next.dr = e.br;
        next.fr = e.dr;
        next.ur = e.fr;
        return next;
    }

    pub fn moveLStruct(e: Edges64) Edges64 {
        var next = e;
        next.fl = e.ul;
        next.dl = e.fl;
        next.bl = e.dl;
        next.ul = e.bl;
        return next;
    }

    pub fn moveFStruct(e: Edges64) Edges64 {
        // F quarter-turns flip all 4 F-face edges!
        var next = e;
        next.fr = e.uf.flipped();
        next.df = e.fr.flipped();
        next.fl = e.df.flipped();
        next.uf = e.fl.flipped();
        return next;
    }

    pub fn moveBStruct(e: Edges64) Edges64 {
        // B quarter-turns flip all 4 B-face edges!
        var next = e;
        next.bl = e.ub.flipped();
        next.db = e.bl.flipped();
        next.br = e.db.flipped();
        next.ub = e.br.flipped();
        return next;
    }

    pub fn applyStruct(self: Edges64, move: Move) Edges64 {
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

    // ------------------------------------------------------------------------
    // SWAR Register Bitwise Edge Moves (`u20` hardware-width rotates + `XOR` flips!)
    // ------------------------------------------------------------------------

    inline fn slotMask(comptime s: EdgeId) u64 {
        return @as(u64, 0x1F) << (@as(u6, @intFromEnum(s)) * 5);
    }

    inline fn flipBit(comptime s: EdgeId) u64 {
        return @as(u64, 0x10) << (@as(u6, @intFromEnum(s)) * 5);
    }

    inline fn shiftSlot(raw: u64, comptime from: EdgeId, comptime to: EdgeId) u64 {
        const f: i8 = @as(i8, @intFromEnum(from)) * 5;
        const t: i8 = @as(i8, @intFromEnum(to)) * 5;
        const masked = raw & slotMask(from);
        return if (t >= f)
            masked << @as(u6, @intCast(t - f))
        else
            masked >> @as(u6, @intCast(f - t));
    }

    inline fn cycle4(raw: u64, comptime a: EdgeId, comptime b: EdgeId, comptime c: EdgeId, comptime d: EdgeId) u64 {
        const keep = ~(slotMask(a) | slotMask(b) | slotMask(c) | slotMask(d));
        return (raw & keep) |
            shiftSlot(raw, a, b) |
            shiftSlot(raw, b, c) |
            shiftSlot(raw, c, d) |
            shiftSlot(raw, d, a);
    }

    inline fn swap2x2(raw: u64, comptime a: EdgeId, comptime c: EdgeId, comptime b: EdgeId, comptime d: EdgeId) u64 {
        const keep = ~(slotMask(a) | slotMask(b) | slotMask(c) | slotMask(d));
        return (raw & keep) |
            shiftSlot(raw, a, c) |
            shiftSlot(raw, c, a) |
            shiftSlot(raw, b, d) |
            shiftSlot(raw, d, b);
    }

    const U_LAYER_MASK: u64 = 0xFFFFF; // bits 0..19 (u20)
    const D_LAYER_MASK: u64 = 0xFFFFF << 20; // bits 20..39 (u20)
    const F_FLIP_MASK: u64 = flipBit(.uf) | flipBit(.fr) | flipBit(.df) | flipBit(.fl);
    const B_FLIP_MASK: u64 = flipBit(.ub) | flipBit(.bl) | flipBit(.db) | flipBit(.br);

    pub fn applySwar(raw: u64, move: Move) u64 {
        return switch (move) {
            // U layer: 20-bit arbitrary bit-width rotate (`u20`)!
            .U => (raw & ~U_LAYER_MASK) | std.math.rotl(u20, @truncate(raw), 5),
            .U_prime => (raw & ~U_LAYER_MASK) | std.math.rotr(u20, @truncate(raw), 5),
            .U2 => (raw & ~U_LAYER_MASK) | std.math.rotl(u20, @truncate(raw), 10),

            // D layer: 20-bit arbitrary bit-width rotate (`u20`) at bit offset 20!
            .D => (raw & ~D_LAYER_MASK) | (@as(u64, std.math.rotl(u20, @truncate(raw >> 20), 5)) << 20),
            .D_prime => (raw & ~D_LAYER_MASK) | (@as(u64, std.math.rotr(u20, @truncate(raw >> 20), 5)) << 20),
            .D2 => (raw & ~D_LAYER_MASK) | (@as(u64, std.math.rotl(u20, @truncate(raw >> 20), 10)) << 20),

            // R & L: zero edge flips
            .R => cycle4(raw, .ur, .br, .dr, .fr),
            .R_prime => cycle4(raw, .fr, .dr, .br, .ur),
            .R2 => swap2x2(raw, .ur, .dr, .br, .fr),

            .L => cycle4(raw, .ul, .fl, .dl, .bl),
            .L_prime => cycle4(raw, .bl, .dl, .fl, .ul),
            .L2 => swap2x2(raw, .ul, .dl, .fl, .bl),

            // F & B: quarter turns XOR-flip all 4 face edges in 1 instruction; half-turns don't flip!
            .F => cycle4(raw, .uf, .fr, .df, .fl) ^ F_FLIP_MASK,
            .F_prime => cycle4(raw, .fl, .df, .fr, .uf) ^ F_FLIP_MASK,
            .F2 => swap2x2(raw, .uf, .df, .fr, .fl),

            .B => cycle4(raw, .ub, .bl, .db, .br) ^ B_FLIP_MASK,
            .B_prime => cycle4(raw, .br, .db, .bl, .ub) ^ B_FLIP_MASK,
            .B2 => swap2x2(raw, .ub, .db, .bl, .br),
        };
    }

    pub inline fn apply(self: Edges64, move: Move) Edges64 {
        return fromRaw(applySwar(self.toRaw(), move));
    }
};

/// 54 unfolded sticker colors for a 3x3 cube (`0..8` in reading order `[TL, T, TR, L, Center, R, BL, B, BR]`).
pub const Facelets3x3 = struct {
    u: [9]Color,
    d: [9]Color,
    f: [9]Color,
    b: [9]Color,
    r: [9]Color,
    l: [9]Color,
};

/// Complete 3x3 Rubik's Cube packed into 128 bits (two 64-bit registers: `corners` + `edges`).
pub const Cube3x3 = packed struct(u128) {
    corners: Cube2x2 = Cube2x2.solved,
    edges: Edges64 = Edges64.solved,

    pub const solved: Cube3x3 = .{};

    pub inline fn isSolved(self: Cube3x3) bool {
        return self == solved;
    }

    pub inline fn apply(self: Cube3x3, move: Move) Cube3x3 {
        return .{
            .corners = self.corners.apply(move),
            .edges = self.edges.apply(move),
        };
    }

    pub fn applyStruct(self: Cube3x3, move: Move) Cube3x3 {
        return .{
            .corners = self.corners.applyStruct(move),
            .edges = self.edges.applyStruct(move),
        };
    }

    pub fn applySequence(self: Cube3x3, seq: []const u8) error{InvalidMove}!Cube3x3 {
        var cur = self;
        var it = std.mem.tokenizeAny(u8, seq, " \t\r\n,");
        while (it.next()) |tok| {
            const m = try Move.parse(tok);
            cur = cur.apply(m);
        }
        return cur;
    }

    pub const ConfigError = Cube2x2.ConfigError || error{
        InvalidCenterColor,
        InvalidEdgeColors,
        DuplicateEdgePiece,
        UnsolvableEdgeFlip,
        UnsolvablePermutationParity,
    };

    fn cornerParity(c: Cube2x2) u1 {
        const ids = [8]u8{
            @intFromEnum(c.urf.id), @intFromEnum(c.ufl.id), @intFromEnum(c.ulb.id), @intFromEnum(c.ubr.id),
            @intFromEnum(c.dfr.id), @intFromEnum(c.drb.id), @intFromEnum(c.dbl.id), @intFromEnum(c.dlf.id),
        };
        var inv: u32 = 0;
        for (0..8) |i| {
            for ((i + 1)..8) |j| {
                if (ids[i] > ids[j]) inv += 1;
            }
        }
        return @intCast(inv & 1);
    }

    fn edgeParity(e: Edges64) u1 {
        const ids = [12]u8{
            @intFromEnum(e.ur.id), @intFromEnum(e.uf.id), @intFromEnum(e.ul.id), @intFromEnum(e.ub.id),
            @intFromEnum(e.dr.id), @intFromEnum(e.db.id), @intFromEnum(e.dl.id), @intFromEnum(e.df.id),
            @intFromEnum(e.fr.id), @intFromEnum(e.fl.id), @intFromEnum(e.bl.id), @intFromEnum(e.br.id),
        };
        var inv: u32 = 0;
        for (0..12) |i| {
            for ((i + 1)..12) |j| {
                if (ids[i] > ids[j]) inv += 1;
            }
        }
        return @intCast(inv & 1);
    }

    /// Validates all 4 physical laws of the 3x3 cube:
    /// 1. Unique corners `0..7` & `sum(corner_twists) % 3 == 0`
    /// 2. Unique edges `0..11` & `xor_sum(edge_flips) == 0`
    /// 3. Clean zero padding bits
    /// 4. `corner_permutation_parity == edge_permutation_parity`
    pub fn validate(self: Cube3x3) ConfigError!void {
        try self.corners.validate();

        if (self.edges._pad != 0) return error.InvalidRawCubeState;
        const edge_list = [12]Edge{
            self.edges.ur, self.edges.uf, self.edges.ul, self.edges.ub,
            self.edges.dr, self.edges.db, self.edges.dl, self.edges.df,
            self.edges.fr, self.edges.fl, self.edges.bl, self.edges.br,
        };
        var seen_edges: u16 = 0;
        var flip_xor: u1 = 0;
        for (edge_list) |edge| {
            const id_val = @intFromEnum(edge.id);
            if (id_val >= 12) return error.InvalidRawCubeState;
            const bit = @as(u16, 1) << id_val;
            if ((seen_edges & bit) != 0) return error.DuplicateEdgePiece;
            seen_edges |= bit;
            flip_xor ^= edge.flip;
        }
        if (flip_xor != 0) return error.UnsolvableEdgeFlip;

        if (cornerParity(self.corners) != edgeParity(self.edges)) {
            return error.UnsolvablePermutationParity;
        }
    }

    /// Projects `Cube3x3` onto the 54 sticker colors of an unfolded 3x3 cross net.
    pub fn toFacelets(self: Cube3x3) Facelets3x3 {
        const c = self.corners.toFacelets();
        const e = self.edges;
        return .{
            .u = .{
                c.u[0], e.ub.colorAt(0), c.u[1],
                e.ul.colorAt(0), .W, e.ur.colorAt(0),
                c.u[2], e.uf.colorAt(0), c.u[3],
            },
            .d = .{
                c.d[0], e.df.colorAt(0), c.d[1],
                e.dl.colorAt(0), .Y, e.dr.colorAt(0),
                c.d[2], e.db.colorAt(0), c.d[3],
            },
            .f = .{
                c.f[0], e.uf.colorAt(1), c.f[1],
                e.fl.colorAt(0), .G, e.fr.colorAt(0),
                c.f[2], e.df.colorAt(1), c.f[3],
            },
            .b = .{
                c.b[0], e.ub.colorAt(1), c.b[1],
                e.br.colorAt(0), .B, e.bl.colorAt(0),
                c.b[2], e.db.colorAt(1), c.b[3],
            },
            .r = .{
                c.r[0], e.ur.colorAt(1), c.r[1],
                e.fr.colorAt(1), .R, e.br.colorAt(1),
                c.r[2], e.dr.colorAt(1), c.r[3],
            },
            .l = .{
                c.l[0], e.ul.colorAt(1), c.l[1],
                e.bl.colorAt(1), .O, e.fl.colorAt(1),
                c.l[2], e.dl.colorAt(1), c.l[3],
            },
        };
    }

    fn decodeEdge(c0: Color, c1: Color) ConfigError!Edge {
        for (EDGE_COLORS, 0..) |pair, id_usize| {
            if (c0 == pair[0] and c1 == pair[1]) {
                return .{ .id = @enumFromInt(@as(u4, @intCast(id_usize))), .flip = 0 };
            }
            if (c0 == pair[1] and c1 == pair[0]) {
                return .{ .id = @enumFromInt(@as(u4, @intCast(id_usize))), .flip = 1 };
            }
        }
        return error.InvalidEdgeColors;
    }

    /// Reconstructs and validates a `Cube3x3` from 54 sticker colors.
    pub fn fromFacelets(net: Facelets3x3) ConfigError!Cube3x3 {
        if (net.u[4] != .W or net.d[4] != .Y or net.f[4] != .G or
            net.b[4] != .B or net.r[4] != .R or net.l[4] != .O)
        {
            return error.InvalidCenterColor;
        }

        const corners = try Cube2x2.fromFacelets(.{
            .u = .{ net.u[0], net.u[2], net.u[6], net.u[8] },
            .d = .{ net.d[0], net.d[2], net.d[6], net.d[8] },
            .f = .{ net.f[0], net.f[2], net.f[6], net.f[8] },
            .b = .{ net.b[0], net.b[2], net.b[6], net.b[8] },
            .r = .{ net.r[0], net.r[2], net.r[6], net.r[8] },
            .l = .{ net.l[0], net.l[2], net.l[6], net.l[8] },
        });

        const edges = Edges64{
            .ur = try decodeEdge(net.u[5], net.r[1]),
            .uf = try decodeEdge(net.u[7], net.f[1]),
            .ul = try decodeEdge(net.u[3], net.l[1]),
            .ub = try decodeEdge(net.u[1], net.b[1]),
            .dr = try decodeEdge(net.d[5], net.r[7]),
            .db = try decodeEdge(net.d[7], net.b[7]),
            .dl = try decodeEdge(net.d[3], net.l[7]),
            .df = try decodeEdge(net.d[1], net.f[7]),
            .fr = try decodeEdge(net.f[5], net.r[3]),
            .fl = try decodeEdge(net.f[3], net.l[5]),
            .bl = try decodeEdge(net.b[5], net.l[3]),
            .br = try decodeEdge(net.b[3], net.r[5]),
        };

        const cube = Cube3x3{ .corners = corners, .edges = edges };
        try cube.validate();
        return cube;
    }

    /// Parses 54 colors either labeled (`"U:WWWWWWWWW F:GGGGGGGGG ..."`) or unlabeled (`U L F R B D`).
    pub fn parseColors(input: []const u8) ConfigError!Cube3x3 {
        var net: Facelets3x3 = undefined;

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

                var colors: [9]Color = undefined;
                var count: usize = 0;
                while (count < 9) {
                    while (i < input.len and std.ascii.isWhitespace(input[i])) : (i += 1) {}
                    if (i >= input.len) return error.WrongStickerCount;
                    colors[count] = try Color.fromChar(input[i]);
                    count += 1;
                    i += 1;
                }

                const target: struct { bit: u8, ptr: *[9]Color } = switch (face_ch) {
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
            var all: [54]Color = undefined;
            var count: usize = 0;
            for (input) |ch| {
                if (std.ascii.isWhitespace(ch) or ch == ',') continue;
                if (count >= 54) return error.WrongStickerCount;
                all[count] = try Color.fromChar(ch);
                count += 1;
            }
            if (count != 54) return error.WrongStickerCount;
            net.u = all[0..9].*;
            net.l = all[9..18].*;
            net.f = all[18..27].*;
            net.r = all[27..36].*;
            net.b = all[36..45].*;
            net.d = all[45..54].*;
        }

        return fromFacelets(net);
    }

    /// Renders a TrueColor ANSI 3x3 unfolded net + dual 64-bit register breakdown.
    pub fn renderTerminal(self: Cube3x3, writer: *Io.Writer) Io.Writer.Error!void {
        const net = self.toFacelets();
        const c_raw = self.corners.toRaw();
        const e_raw = self.edges.toRaw();

        try writer.print("  corners u64 : 0x{X:0>4}_{X:0>4}_{X:0>4}_{X:0>4}\n", .{
            @as(u16, @truncate(c_raw >> 48)),
            @as(u16, @truncate(c_raw >> 32)),
            @as(u16, @truncate(c_raw >> 16)),
            @as(u16, @truncate(c_raw)),
        });
        try writer.print("  edges   u64 : 0x{X:0>4}_{X:0>4}_{X:0>4}_{X:0>4}\n\n", .{
            @as(u16, @truncate(e_raw >> 48)),
            @as(u16, @truncate(e_raw >> 32)),
            @as(u16, @truncate(e_raw >> 16)),
            @as(u16, @truncate(e_raw)),
        });

        // U face (3 rows)
        inline for (0..3) |r| {
            try writer.print("              {s}{s}{s}\n", .{
                net.u[r * 3 + 0].ansiTile(),
                net.u[r * 3 + 1].ansiTile(),
                net.u[r * 3 + 2].ansiTile(),
            });
        }
        try writer.writeByte('\n');

        // Middle band: L  F  R  B (3 rows)
        inline for (0..3) |r| {
            const b = r * 3;
            try writer.print("   {s}{s}{s}  {s}{s}{s}  {s}{s}{s}  {s}{s}{s}\n", .{
                net.l[b + 0].ansiTile(), net.l[b + 1].ansiTile(), net.l[b + 2].ansiTile(),
                net.f[b + 0].ansiTile(), net.f[b + 1].ansiTile(), net.f[b + 2].ansiTile(),
                net.r[b + 0].ansiTile(), net.r[b + 1].ansiTile(), net.r[b + 2].ansiTile(),
                net.b[b + 0].ansiTile(), net.b[b + 1].ansiTile(), net.b[b + 2].ansiTile(),
            });
        }
        try writer.writeByte('\n');

        // D face (3 rows)
        inline for (0..3) |r| {
            try writer.print("              {s}{s}{s}\n", .{
                net.d[r * 3 + 0].ansiTile(),
                net.d[r * 3 + 1].ansiTile(),
                net.d[r * 3 + 2].ansiTile(),
            });
        }
    }
};

// ============================================================================
// Unit Tests
// ============================================================================

test "3x3 move orders, (R U)^105 == solved, and SWAR vs Struct equivalence" {
    // Famous 3x3 group-theory law: (R U) has exact order 105 = lcm(3, 5, 7)
    var c = Cube3x3.solved;
    for (1..105) |_| {
        c = try c.applySequence("R U");
        try std.testing.expect(!c.isSolved());
    }
    c = try c.applySequence("R U");
    try std.testing.expect(c.isSolved());

    // SWAR edge moves match struct moves bit-for-bit across 500 random states
    const all_moves = std.enums.values(Move);
    var prng = std.Random.DefaultPrng.init(0x3333_2026);
    const rand = prng.random();

    var state = Cube3x3.solved;
    for (0..500) |_| {
        for (all_moves) |m| {
            try std.testing.expectEqual(state.applyStruct(m), state.apply(m));
        }
        state = state.apply(all_moves[rand.uintLessThan(usize, all_moves.len)]);
        try state.validate();
    }
}

fn rotateFace3x3CW(f: [9]Color) [9]Color {
    return .{
        f[6], f[3], f[0],
        f[7], f[4], f[1],
        f[8], f[5], f[2],
    };
}

test "3x3 54-sticker facelets match direct 2D net rotations on all 6 faces and round-trip" {
    const base = try Cube3x3.solved.applySequence("R U F' L D' B");
    const n = base.toFacelets();

    // Round-trip fromFacelets(toFacelets)
    try std.testing.expectEqual(base, try Cube3x3.fromFacelets(n));

    // U
    {
        var exp = n;
        exp.u = rotateFace3x3CW(n.u);
        for (0..3) |i| {
            exp.l[i] = n.f[i];
            exp.b[i] = n.l[i];
            exp.r[i] = n.b[i];
            exp.f[i] = n.r[i];
        }
        try std.testing.expectEqual(exp, base.apply(.U).toFacelets());
    }
    // D
    {
        var exp = n;
        exp.d = rotateFace3x3CW(n.d);
        for (6..9) |i| {
            exp.r[i] = n.f[i];
            exp.b[i] = n.r[i];
            exp.l[i] = n.b[i];
            exp.f[i] = n.l[i];
        }
        try std.testing.expectEqual(exp, base.apply(.D).toFacelets());
    }
    // R
    {
        var exp = n;
        exp.r = rotateFace3x3CW(n.r);
        exp.u[2] = n.f[2];
        exp.u[5] = n.f[5];
        exp.u[8] = n.f[8];
        exp.b[0] = n.u[8];
        exp.b[3] = n.u[5];
        exp.b[6] = n.u[2];
        exp.d[2] = n.b[6];
        exp.d[5] = n.b[3];
        exp.d[8] = n.b[0];
        exp.f[2] = n.d[2];
        exp.f[5] = n.d[5];
        exp.f[8] = n.d[8];
        try std.testing.expectEqual(exp, base.apply(.R).toFacelets());
    }
    // L
    {
        var exp = n;
        exp.l = rotateFace3x3CW(n.l);
        exp.f[0] = n.u[0];
        exp.f[3] = n.u[3];
        exp.f[6] = n.u[6];
        exp.d[0] = n.f[0];
        exp.d[3] = n.f[3];
        exp.d[6] = n.f[6];
        exp.b[8] = n.d[0];
        exp.b[5] = n.d[3];
        exp.b[2] = n.d[6];
        exp.u[0] = n.b[8];
        exp.u[3] = n.b[5];
        exp.u[6] = n.b[2];
        try std.testing.expectEqual(exp, base.apply(.L).toFacelets());
    }
    // F
    {
        var exp = n;
        exp.f = rotateFace3x3CW(n.f);
        exp.r[0] = n.u[6];
        exp.r[3] = n.u[7];
        exp.r[6] = n.u[8];
        exp.d[2] = n.r[0];
        exp.d[1] = n.r[3];
        exp.d[0] = n.r[6];
        exp.l[2] = n.d[0];
        exp.l[5] = n.d[1];
        exp.l[8] = n.d[2];
        exp.u[8] = n.l[2];
        exp.u[7] = n.l[5];
        exp.u[6] = n.l[8];
        try std.testing.expectEqual(exp, base.apply(.F).toFacelets());
    }
    // B
    {
        var exp = n;
        exp.b = rotateFace3x3CW(n.b);
        exp.l[0] = n.u[2];
        exp.l[3] = n.u[1];
        exp.l[6] = n.u[0];
        exp.d[6] = n.l[0];
        exp.d[7] = n.l[3];
        exp.d[8] = n.l[6];
        exp.r[8] = n.d[6];
        exp.r[5] = n.d[7];
        exp.r[2] = n.d[8];
        exp.u[2] = n.r[8];
        exp.u[1] = n.r[5];
        exp.u[0] = n.r[2];
        try std.testing.expectEqual(exp, base.apply(.B).toFacelets());
    }

    // Swapping two edges alone violates permutation parity!
    var illegal = Cube3x3.solved;
    illegal.edges.ur = .{ .id = .uf, .flip = 0 };
    illegal.edges.uf = .{ .id = .ur, .flip = 0 };
    try std.testing.expectError(error.UnsolvablePermutationParity, illegal.validate());
}
