//! Kociemba Two-Phase IDA* 3x3 Rubik's Cube Solver.
//!
//! Solves the 4.32 * 10^19 state space of a 3x3 cube in milliseconds (~19-21 moves)
//! using ~5.6 MB of move & pruning tables:
//!
//!   - Phase 1: IDA* over all 18 moves to reach subgroup G1 = <U, D, R2, L2, F2, B2>,
//!     where `corner_twist == 0`, `edge_flip == 0`, and all 4 middle E-slice edges
//!     sit in the E-slice (`slice == 0`). Max Phase 1 depth = 12.
//!   - Phase 2: IDA* using only the 10 moves of G1 (which preserve twist, flip, and
//!     E-slice membership) until `corner_perm == 0`, `ud_edge_perm == 0`, and
//!     `slice_edge_perm == 0`. Max Phase 2 depth = 18.

const std = @import("std");
const Io = std.Io;
const root = @import("root.zig");
const c3 = @import("cube3x3.zig");
const Cube2x2 = root.Cube2x2;
const Corner = root.Corner;
const Move = root.Move;
const Cube3x3 = c3.Cube3x3;
const Edges64 = c3.Edges64;
const Edge = c3.Edge;
const EdgeId = c3.EdgeId;

const N_TWIST: usize = 2187; // 3^7
const N_FLIP: usize = 2048; // 2^11
const N_SLICE: usize = 495; // C(12, 4)
const N_PERM8: usize = 40320; // 8!
const N_PERM4: usize = 24; // 4!

const ALL_MOVES = std.enums.values(Move); // 18 moves

/// The 10 moves generating subgroup G1 = <U, D, R2, L2, F2, B2>.
pub const G1_MOVES = [10]Move{
    .U,  .U_prime, .U2,
    .D,  .D_prime, .D2,
    .R2, .L2,      .F2,
    .B2,
};

inline fn isG1Move(m: Move) bool {
    return switch (m) {
        .U, .U_prime, .U2, .D, .D_prime, .D2, .R2, .L2, .F2, .B2 => true,
        else => false,
    };
}

inline fn moveFace(m: Move) u8 {
    return @intFromEnum(m) / 3; // 0=U, 1=D, 2=R, 3=L, 4=F, 5=B
}

/// Prunes redundant same-face turns and non-canonical commuting opposite-face turns
/// (e.g. allows `U D` [0->1] while skipping `D U` [1->0]).
inline fn pruneWithinPhase(last_face: u8, next_face: u8) bool {
    if (next_face == last_face) return true;
    return (last_face ^ 1) == next_face and next_face < last_face;
}

const BINOM: [12][5]u16 = blk: {
    var b: [12][5]u16 = @splat(@splat(0));
    for (0..12) |n| {
        b[n][0] = 1;
        for (1..5) |k| {
            if (k <= n) {
                b[n][k] = b[n - 1][k - 1] + b[n - 1][k];
            }
        }
    }
    break :blk b;
};

// ============================================================================
// Coordinate Encoders & Decoders
// ============================================================================

fn encodeTwist(c: Cube2x2) u16 {
    const twists = [7]u16{
        c.urf.twist, c.ufl.twist, c.ulb.twist, c.ubr.twist,
        c.dfr.twist, c.drb.twist, c.dbl.twist,
    };
    var val: u16 = 0;
    for (twists) |t| val = val * 3 + t;
    return val;
}

fn decodeTwist(val_in: u16) Cube2x2 {
    var val = val_in;
    var twists: [8]u2 = @splat(0);
    var sum: u16 = 0;
    var i: usize = 7;
    while (i > 0) {
        i -= 1;
        const t: u2 = @intCast(val % 3);
        twists[i] = t;
        sum += t;
        val /= 3;
    }
    twists[7] = @intCast((3 - (sum % 3)) % 3);

    var c = Cube2x2.solved;
    c.urf.twist = twists[0];
    c.ufl.twist = twists[1];
    c.ulb.twist = twists[2];
    c.ubr.twist = twists[3];
    c.dfr.twist = twists[4];
    c.drb.twist = twists[5];
    c.dbl.twist = twists[6];
    c.dlf.twist = twists[7];
    return c;
}

fn edgesToArray(e: Edges64) [12]Edge {
    return .{
        e.ur, e.uf, e.ul, e.ub,
        e.dr, e.db, e.dl, e.df,
        e.fr, e.fl, e.bl, e.br,
    };
}

fn arrayToEdges(a: [12]Edge) Edges64 {
    return .{
        .ur = a[0],  .uf = a[1],  .ul = a[2],  .ub = a[3],
        .dr = a[4],  .db = a[5],  .dl = a[6],  .df = a[7],
        .fr = a[8],  .fl = a[9],  .bl = a[10], .br = a[11],
    };
}

fn encodeFlip(e: Edges64) u16 {
    const arr = edgesToArray(e);
    var val: u16 = 0;
    for (0..11) |i| {
        val = (val << 1) | arr[i].flip;
    }
    return val;
}

fn decodeFlip(val_in: u16) Edges64 {
    var val = val_in;
    var arr = edgesToArray(Edges64.solved);
    var parity: u1 = 0;
    var i: usize = 11;
    while (i > 0) {
        i -= 1;
        const f: u1 = @intCast(val & 1);
        arr[i].flip = f;
        parity ^= f;
        val >>= 1;
    }
    arr[11].flip = parity;
    return arrayToEdges(arr);
}

/// Combinatorial rank of which 4 slots hold E-slice edges (`id >= 8`). Solved `{8,9,10,11}` -> `0`.
fn encodeSlice(e: Edges64) u16 {
    const arr = edgesToArray(e);
    var rank: u16 = 0;
    var k: usize = 0;
    for (0..12) |i| {
        if (@intFromEnum(arr[i].id) >= 8) {
            k += 1;
            rank += BINOM[i][k];
        }
    }
    return 494 - rank;
}

fn decodeSlice(slice: u16) Edges64 {
    var rem: u16 = 494 - slice;
    var is_slice: [12]bool = @splat(false);
    var k: usize = 4;
    var i: usize = 12;
    while (i > 0) {
        i -= 1;
        if (k > 0 and rem >= BINOM[i][k]) {
            is_slice[i] = true;
            rem -= BINOM[i][k];
            k -= 1;
        }
    }
    var arr: [12]Edge = undefined;
    var slice_id: u4 = 8;
    var other_id: u4 = 0;
    for (0..12) |slot| {
        if (is_slice[slot]) {
            arr[slot] = .{ .id = @enumFromInt(slice_id), .flip = 0 };
            slice_id += 1;
        } else {
            arr[slot] = .{ .id = @enumFromInt(other_id), .flip = 0 };
            other_id += 1;
        }
    }
    return arrayToEdges(arr);
}

fn encodePerm(comptime N: usize, p: [N]u8) u16 {
    var idx: u32 = 0;
    for (0..N) |i| {
        var smaller_right: u32 = 0;
        for ((i + 1)..N) |j| {
            if (p[j] < p[i]) smaller_right += 1;
        }
        idx = idx * @as(u32, @intCast(N - i)) + smaller_right;
    }
    return @intCast(idx);
}

fn decodePerm(comptime N: usize, idx_in: u16) [N]u8 {
    var rem: u32 = idx_in;
    var lehmer: [N]u8 = undefined;
    var step: usize = 1;
    while (step <= N) : (step += 1) {
        const i = N - step;
        lehmer[i] = @intCast(rem % step);
        rem /= @intCast(step);
    }
    var avail: [N]u8 = undefined;
    for (0..N) |i| avail[i] = @intCast(i);
    var avail_len: usize = N;

    var out: [N]u8 = undefined;
    for (0..N) |i| {
        const pick = lehmer[i];
        out[i] = avail[pick];
        var k: usize = pick;
        while (k + 1 < avail_len) : (k += 1) avail[k] = avail[k + 1];
        avail_len -= 1;
    }
    return out;
}

fn encodeCornerPerm(c: Cube2x2) u16 {
    return encodePerm(8, .{
        @intFromEnum(c.urf.id), @intFromEnum(c.ufl.id), @intFromEnum(c.ulb.id), @intFromEnum(c.ubr.id),
        @intFromEnum(c.dfr.id), @intFromEnum(c.drb.id), @intFromEnum(c.dbl.id), @intFromEnum(c.dlf.id),
    });
}

fn decodeCornerPerm(idx: u16) Cube2x2 {
    const p = decodePerm(8, idx);
    return .{
        .urf = .{ .id = @enumFromInt(@as(u3, @intCast(p[0]))) },
        .ufl = .{ .id = @enumFromInt(@as(u3, @intCast(p[1]))) },
        .ulb = .{ .id = @enumFromInt(@as(u3, @intCast(p[2]))) },
        .ubr = .{ .id = @enumFromInt(@as(u3, @intCast(p[3]))) },
        .dfr = .{ .id = @enumFromInt(@as(u3, @intCast(p[4]))) },
        .drb = .{ .id = @enumFromInt(@as(u3, @intCast(p[5]))) },
        .dbl = .{ .id = @enumFromInt(@as(u3, @intCast(p[6]))) },
        .dlf = .{ .id = @enumFromInt(@as(u3, @intCast(p[7]))) },
    };
}

fn encodeUdEdgePerm(e: Edges64) u16 {
    return encodePerm(8, .{
        @intFromEnum(e.ur.id), @intFromEnum(e.uf.id), @intFromEnum(e.ul.id), @intFromEnum(e.ub.id),
        @intFromEnum(e.dr.id), @intFromEnum(e.db.id), @intFromEnum(e.dl.id), @intFromEnum(e.df.id),
    });
}

fn decodeUdEdgePerm(idx: u16) Edges64 {
    const p = decodePerm(8, idx);
    var arr = edgesToArray(Edges64.solved);
    for (0..8) |i| arr[i] = .{ .id = @enumFromInt(@as(u4, @intCast(p[i]))) };
    return arrayToEdges(arr);
}

fn encodeSliceEdgePerm(e: Edges64) u8 {
    return @intCast(encodePerm(4, .{
        @intFromEnum(e.fr.id) - 8,
        @intFromEnum(e.fl.id) - 8,
        @intFromEnum(e.bl.id) - 8,
        @intFromEnum(e.br.id) - 8,
    }));
}

fn decodeSliceEdgePerm(idx: u8) Edges64 {
    const p = decodePerm(4, idx);
    var arr = edgesToArray(Edges64.solved);
    for (0..4) |i| arr[8 + i] = .{ .id = @enumFromInt(@as(u4, @intCast(p[i] + 8))) };
    return arrayToEdges(arr);
}

// ============================================================================
// Solution & Solver3x3 Engine
// ============================================================================

pub const Solution3x3 = struct {
    moves_buf: [32]Move = undefined,
    len: u8 = 0,
    phase1_len: u8 = 0,
    nodes_explored: u32 = 0,

    pub fn moves(self: *const Solution3x3) []const Move {
        return self.moves_buf[0..self.len];
    }

    pub fn formatNotation(self: *const Solution3x3, writer: *Io.Writer) Io.Writer.Error!void {
        if (self.len == 0) {
            try writer.writeAll("(already solved)");
            return;
        }
        for (self.moves(), 0..) |m, i| {
            if (i > 0) try writer.writeByte(' ');
            try writer.writeAll(m.notation());
        }
    }
};

const Tables = struct {
    // Phase 1 move tables (18 moves)
    twist_move: [N_TWIST][18]u16,
    flip_move: [N_FLIP][18]u16,
    slice_move: [N_SLICE][18]u16,

    // Phase 2 move tables (10 G1 moves)
    cp_move: [N_PERM8][10]u16,
    ud_ep_move: [N_PERM8][10]u16,
    slice_ep_move: [N_PERM4][10]u8,

    // Exact BFS pruning tables (1 byte per entry)
    prune_twist_slice: [N_TWIST * N_SLICE]u8,
    prune_flip_slice: [N_FLIP * N_SLICE]u8,
    prune_cp_slice: [N_PERM8 * N_PERM4]u8,
    prune_udep_slice: [N_PERM8 * N_PERM4]u8,
};

pub const Solver3x3 = struct {
    tables: *Tables,

    pub fn init(allocator: std.mem.Allocator) !Solver3x3 {
        const t = try allocator.create(Tables);
        errdefer allocator.destroy(t);

        // 1. Build Phase 1 move tables
        for (0..N_TWIST) |tw| {
            const base = decodeTwist(@intCast(tw));
            for (ALL_MOVES, 0..) |m, mi| {
                t.twist_move[tw][mi] = encodeTwist(base.apply(m));
            }
        }
        for (0..N_FLIP) |fl| {
            const base = decodeFlip(@intCast(fl));
            for (ALL_MOVES, 0..) |m, mi| {
                t.flip_move[fl][mi] = encodeFlip(base.apply(m));
            }
        }
        for (0..N_SLICE) |sl| {
            const base = decodeSlice(@intCast(sl));
            for (ALL_MOVES, 0..) |m, mi| {
                t.slice_move[sl][mi] = encodeSlice(base.apply(m));
            }
        }

        // 2. Build Phase 2 move tables (G1 moves only)
        for (0..N_PERM8) |p| {
            const base_c = decodeCornerPerm(@intCast(p));
            const base_e = decodeUdEdgePerm(@intCast(p));
            for (G1_MOVES, 0..) |m, mi| {
                t.cp_move[p][mi] = encodeCornerPerm(base_c.apply(m));
                t.ud_ep_move[p][mi] = encodeUdEdgePerm(base_e.apply(m));
            }
        }
        for (0..N_PERM4) |p| {
            const base_s = decodeSliceEdgePerm(@intCast(p));
            for (G1_MOVES, 0..) |m, mi| {
                t.slice_ep_move[p][mi] = encodeSliceEdgePerm(base_s.apply(m));
            }
        }

        // 3. Build Phase 1 BFS Pruning Tables
        buildPruneTable18(N_TWIST, N_SLICE, &t.twist_move, &t.slice_move, &t.prune_twist_slice);
        buildPruneTable18(N_FLIP, N_SLICE, &t.flip_move, &t.slice_move, &t.prune_flip_slice);

        // 4. Build Phase 2 BFS Pruning Tables
        buildPruneTable10(N_PERM8, &t.cp_move, &t.slice_ep_move, &t.prune_cp_slice);
        buildPruneTable10(N_PERM8, &t.ud_ep_move, &t.slice_ep_move, &t.prune_udep_slice);

        return .{ .tables = t };
    }

    pub fn deinit(self: *Solver3x3, allocator: std.mem.Allocator) void {
        allocator.destroy(self.tables);
    }

    fn buildPruneTable18(
        comptime NA: usize,
        comptime NB: usize,
        move_a: *const [NA][18]u16,
        move_b: *const [NB][18]u16,
        out: *[NA * NB]u8,
    ) void {
        @memset(out, 0xFF);
        out[0] = 0;
        var visited: usize = 1;
        var depth: u8 = 0;
        while (visited < NA * NB) : (depth += 1) {
            for (0..NA) |a| {
                const row_offset = a * NB;
                for (0..NB) |b| {
                    if (out[row_offset + b] == depth) {
                        for (0..18) |m| {
                            const na: usize = move_a[a][m];
                            const nb: usize = move_b[b][m];
                            const idx = na * NB + nb;
                            if (out[idx] == 0xFF) {
                                out[idx] = depth + 1;
                                visited += 1;
                            }
                        }
                    }
                }
            }
        }
    }

    fn buildPruneTable10(
        comptime NA: usize,
        move_a: *const [NA][10]u16,
        move_b: *const [N_PERM4][10]u8,
        out: *[NA * N_PERM4]u8,
    ) void {
        @memset(out, 0xFF);
        out[0] = 0;
        var visited: usize = 1;
        var depth: u8 = 0;
        while (visited < NA * N_PERM4) : (depth += 1) {
            for (0..NA) |a| {
                const row_offset = a * N_PERM4;
                for (0..N_PERM4) |b| {
                    if (out[row_offset + b] == depth) {
                        for (0..10) |m| {
                            const na: usize = move_a[a][m];
                            const nb: usize = move_b[b][m];
                            const idx = na * N_PERM4 + nb;
                            if (out[idx] == 0xFF) {
                                out[idx] = depth + 1;
                                visited += 1;
                            }
                        }
                    }
                }
            }
        }
    }

    const SearchCtx = struct {
        tables: *const Tables,
        start_cube: Cube3x3,
        p1_path: [13]Move = undefined,
        p1_len: u8 = 0,
        p2_path: [19]Move = undefined,
        best_sol: Solution3x3 = .{ .len = 255 },
        max_total_len: u8 = 22,
        nodes: u32 = 0,
        g1_probes: u32 = 0,
        stop: bool = false,
    };

    /// Solves any valid `Cube3x3` in <= 22 moves (typically 19-21 moves).
    pub fn solve(self: *const Solver3x3, scrambled: Cube3x3) error{UnsolvableCube}!Solution3x3 {
        scrambled.validate() catch return error.UnsolvableCube;

        if (scrambled.isSolved()) {
            return .{ .len = 0, .phase1_len = 0, .nodes_explored = 1 };
        }

        const tw0 = encodeTwist(scrambled.corners);
        const fl0 = encodeFlip(scrambled.edges);
        const sl0 = encodeSlice(scrambled.edges);

        var ctx = SearchCtx{
            .tables = self.tables,
            .start_cube = scrambled,
        };

        const h1_start = @max(
            self.tables.prune_twist_slice[@as(usize, tw0) * N_SLICE + sl0],
            self.tables.prune_flip_slice[@as(usize, fl0) * N_SLICE + sl0],
        );

        var d1: u8 = h1_start;
        while (d1 <= 12 and !ctx.stop) : (d1 += 1) {
            if (ctx.best_sol.len != 255 and d1 >= ctx.best_sol.len) break;
            ctx.p1_len = d1;
            searchPhase1(&ctx, tw0, fl0, sl0, 0, d1, 0xFF);
            // Once we have a <= 21-move solution and finished a depth level, stop early!
            if (ctx.best_sol.len <= 21) break;
        }

        if (ctx.best_sol.len == 255) return error.UnsolvableCube;
        ctx.best_sol.nodes_explored = ctx.nodes;
        return ctx.best_sol;
    }

    fn searchPhase1(
        ctx: *SearchCtx,
        tw: u16,
        fl: u16,
        sl: u16,
        depth: u8,
        rem: u8,
        last_face: u8,
    ) void {
        if (ctx.stop) return;

        if (rem == 0) {
            if (tw == 0 and fl == 0 and sl == 0) {
                enterPhase2(ctx, last_face);
            }
            return;
        }

        const t = ctx.tables;
        for (ALL_MOVES, 0..) |m, mi| {
            const face = moveFace(m);
            if (last_face != 0xFF and pruneWithinPhase(last_face, face)) continue;
            // Final step of Phase 1 must exit non-G1 (a G1 move cannot enter G1 from outside G1)
            if (rem == 1 and isG1Move(m)) continue;

            ctx.nodes += 1;
            const ntw = t.twist_move[tw][mi];
            const nsl = t.slice_move[sl][mi];
            const h_tw = t.prune_twist_slice[@as(usize, ntw) * N_SLICE + nsl];
            if (h_tw > rem - 1) continue;

            const nfl = t.flip_move[fl][mi];
            const h_fl = t.prune_flip_slice[@as(usize, nfl) * N_SLICE + nsl];
            if (h_fl > rem - 1) continue;

            ctx.p1_path[depth] = m;
            searchPhase1(ctx, ntw, nfl, nsl, depth + 1, rem - 1, face);
            if (ctx.stop) return;
        }
    }

    fn enterPhase2(ctx: *SearchCtx, p1_last_face: u8) void {
        // Apply Phase 1 moves directly to the 128-bit Cube3x3 via SWAR!
        var g1_cube = ctx.start_cube;
        for (ctx.p1_path[0..ctx.p1_len]) |m| {
            g1_cube = g1_cube.apply(m);
        }

        const cp0 = encodeCornerPerm(g1_cube.corners);
        const udep0 = encodeUdEdgePerm(g1_cube.edges);
        const slep0 = encodeSliceEdgePerm(g1_cube.edges);

        const t = ctx.tables;
        const h2_start = @max(
            t.prune_cp_slice[@as(usize, cp0) * N_PERM4 + slep0],
            t.prune_udep_slice[@as(usize, udep0) * N_PERM4 + slep0],
        );

        const limit_total: u8 = if (ctx.best_sol.len == 255) ctx.max_total_len else ctx.best_sol.len - 1;
        if (ctx.p1_len + h2_start > limit_total) return;
        const max_d2: u8 = @min(@as(u8, 18), limit_total - ctx.p1_len);

        ctx.g1_probes += 1;

        var d2: u8 = h2_start;
        while (d2 <= max_d2) : (d2 += 1) {
            if (searchPhase2(ctx, cp0, udep0, slep0, 0, d2, p1_last_face, true)) {
                // Found an improved complete 3x3 solution!
                var sol = Solution3x3{
                    .len = ctx.p1_len + d2,
                    .phase1_len = ctx.p1_len,
                };
                for (0..ctx.p1_len) |i| sol.moves_buf[i] = ctx.p1_path[i];
                for (0..d2) |i| sol.moves_buf[ctx.p1_len + i] = ctx.p2_path[i];
                ctx.best_sol = sol;

                if (sol.len <= 20 or ctx.g1_probes >= 12) {
                    ctx.stop = true;
                }
                return;
            }
        }

        if (ctx.best_sol.len != 255 and ctx.g1_probes >= 16) {
            ctx.stop = true;
        }
    }

    fn searchPhase2(
        ctx: *SearchCtx,
        cp: u16,
        udep: u16,
        slep: u8,
        depth: u8,
        rem: u8,
        last_face: u8,
        at_boundary: bool,
    ) bool {
        if (rem == 0) {
            return cp == 0 and udep == 0 and slep == 0;
        }

        const t = ctx.tables;
        for (G1_MOVES, 0..) |m, mi| {
            const face = moveFace(m);
            if (last_face != 0xFF) {
                if (at_boundary) {
                    if (face == last_face) continue;
                } else {
                    if (pruneWithinPhase(last_face, face)) continue;
                }
            }

            ctx.nodes += 1;
            const nslep = t.slice_ep_move[slep][mi];
            const ncp = t.cp_move[cp][mi];
            if (t.prune_cp_slice[@as(usize, ncp) * N_PERM4 + nslep] > rem - 1) continue;

            const nudep = t.ud_ep_move[udep][mi];
            if (t.prune_udep_slice[@as(usize, nudep) * N_PERM4 + nslep] > rem - 1) continue;

            ctx.p2_path[depth] = m;
            if (searchPhase2(ctx, ncp, nudep, nslep, depth + 1, rem - 1, face, false)) {
                return true;
            }
        }
        return false;
    }
};

// ============================================================================
// Unit Tests
// ============================================================================

test "Lehmer permutation encoding/decoding is exact bijection" {
    for (0..N_PERM4) |i| {
        const idx: u16 = @intCast(i);
        try std.testing.expectEqual(idx, encodePerm(4, decodePerm(4, idx)));
    }
    var step: usize = 0;
    while (step < N_PERM8) : (step += 137) {
        const idx: u16 = @intCast(step);
        try std.testing.expectEqual(idx, encodePerm(8, decodePerm(8, idx)));
    }
}

test "Kociemba Two-Phase 3x3 solver solves Superflip (20-move antipode) and random scrambles" {
    const gpa = std.testing.allocator;
    var solver = try Solver3x3.init(gpa);
    defer solver.deinit(gpa);

    // 0 moves
    {
        const sol = try solver.solve(Cube3x3.solved);
        try std.testing.expectEqual(@as(u8, 0), sol.len);
    }

    // Superflip: famous 20-move God's Number antipode where every piece is in its home slot
    // and all 12 edges are flipped!
    {
        const superflip = try Cube3x3.solved.applySequence(
            "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2",
        );
        try std.testing.expect(!superflip.isSolved());
        const sol = try solver.solve(superflip);
        try std.testing.expect(sol.len <= 22);

        var verify = superflip;
        for (sol.moves()) |m| verify = verify.apply(m);
        try std.testing.expect(verify.isSolved());
    }

    // 25 random 40-move scrambles
    var prng = std.Random.DefaultPrng.init(0x3333_CAFE);
    const rand = prng.random();
    for (0..25) |_| {
        var c = Cube3x3.solved;
        for (0..40) |_| c = c.apply(ALL_MOVES[rand.uintLessThan(usize, ALL_MOVES.len)]);

        const sol = try solver.solve(c);
        try std.testing.expect(sol.len <= 22);

        var verify = c;
        for (sol.moves()) |m| verify = verify.apply(m);
        try std.testing.expect(verify.isSolved());
    }
}
