//! Meet-in-the-Middle (Bidirectional BFS) Optimal 2x2 Solver.
//!
//! Expands two search trees simultaneously over `u64` cube states:
//!   1. Forward frontier starting from the `scrambled` cube.
//!   2. Backward frontier starting from the matching `target_solved` orientation.
//!
//! By anchoring the `dbl` corner and branching only on `<U, R, F>` (9 moves in
//! Half-Turn Metric; 6 branches per node after same-face pruning):
//!   - Total reachable state space drops 24x (from 88,179,840 to 3,674,160).
//!   - God's Number is 11 moves, so forward searches at most depth 6 (<= 62,360 states)
//!     and backward searches at most depth 5 (<= 12,224 states).
//!   - Every solve is mathematically guaranteed to return a shortest-possible solution.

const std = @import("std");
const Io = std.Io;
const root = @import("root.zig");
const swar = @import("swar.zig");
const Cube2x2 = root.Cube2x2;
const Move = root.Move;

/// The 9 Half-Turn Metric moves on `<U, R, F>` that leave the `dbl` corner untouched.
/// Grouped by face (`move_idx / 3`: 0 = U, 1 = R, 2 = F) for 1-instruction same-face pruning.
pub const SEARCH_MOVES = [9]Move{
    .U, .U_prime, .U2,
    .R, .R_prime, .R2,
    .F, .F_prime, .F2,
};

const ROOT_MOVE_SENTINEL: u8 = 0xFF;

// Whole-cube 90-degree 3D rotations used at `comptime` to build all 24 solved orientations.
fn rotY(c: Cube2x2) Cube2x2 {
    // U + D'
    return c.moveUStruct().moveDStruct().moveDStruct().moveDStruct();
}

fn rotX(c: Cube2x2) Cube2x2 {
    // R + L'
    return c.moveRStruct().moveLStruct().moveLStruct().moveLStruct();
}

fn rotZ(c: Cube2x2) Cube2x2 {
    // F + B'
    return c.moveFStruct().moveBStruct().moveBStruct().moveBStruct();
}

inline fn dblIndex(c: Cube2x2) usize {
    return @as(usize, @intFromEnum(c.dbl.id)) * 3 + @as(usize, c.dbl.twist);
}

fn computeSolvedOrientations() [24]Cube2x2 {
    @setEvalBranchQuota(20_000);
    var table: [24]Cube2x2 = undefined;
    var seen: [24]bool = @splat(false);
    var queue: [24]Cube2x2 = undefined;

    const start = Cube2x2.solved;
    const start_idx = dblIndex(start);
    table[start_idx] = start;
    seen[start_idx] = true;
    queue[0] = start;

    var head: usize = 0;
    var tail: usize = 1;
    while (head < tail) : (head += 1) {
        const cur = queue[head];
        const rots = [3]Cube2x2{ rotX(cur), rotY(cur), rotZ(cur) };
        for (rots) |next| {
            const idx = dblIndex(next);
            if (!seen[idx]) {
                seen[idx] = true;
                table[idx] = next;
                queue[tail] = next;
                tail += 1;
            }
        }
    }
    std.debug.assert(tail == 24);
    return table;
}

/// Compile-time table of all 24 whole-cube 3D orientations of a solved 2x2 cube,
/// indexed by `dbl.id * 3 + dbl.twist`.
pub const SOLVED_BY_DBL: [24]Cube2x2 = computeSolvedOrientations();

/// Returns the solved `Cube2x2` state whose `dbl` corner matches `cube.dbl`.
pub inline fn targetSolvedFor(cube: Cube2x2) Cube2x2 {
    return SOLVED_BY_DBL[dblIndex(cube)];
}

/// Returns `true` if all 6 faces of `cube` are solid uniform colors (in any 3D orientation).
pub inline fn isSolvedAnyOrientation(cube: Cube2x2) bool {
    return cube.eql(targetSolvedFor(cube));
}

/// Stack-allocated optimal solution result (God's Number = 11, so 16 slots never overflows).
pub const Solution = struct {
    moves_buf: [16]Move = undefined,
    len: u8 = 0,
    nodes_explored: u32 = 0,
    target_solved: Cube2x2 = Cube2x2.solved,

    pub fn moves(self: *const Solution) []const Move {
        return self.moves_buf[0..self.len];
    }

    pub fn formatNotation(self: *const Solution, writer: *Io.Writer) Io.Writer.Error!void {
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

/// Compact 16-byte flat BFS tree node.
const SearchNode = struct {
    state: u64,
    parent: u32,
    move_idx: u8, // index into `SEARCH_MOVES` (0..8), or `ROOT_MOVE_SENTINEL` for root
};

/// Cache-friendly open-addressing hash table using Fibonacci hashing and
/// O(1) generation-stamped clearing (uses the 4 alignment-padding bytes after `u32`!).
const StateTable = struct {
    const Entry = struct {
        key: u64,
        node_idx: u32,
        gen: u32, // matches `current_gen` when occupied; avoids 2MB memset per solve!
    };

    entries: []Entry,
    log2_size: u6,
    mask: usize,
    current_gen: u32 = 1,

    fn init(allocator: std.mem.Allocator, log2_size: u6) !StateTable {
        const size = @as(usize, 1) << @intCast(log2_size);
        const entries = try allocator.alloc(Entry, size);
        @memset(entries, .{ .key = 0, .node_idx = 0, .gen = 0 });
        return .{
            .entries = entries,
            .log2_size = log2_size,
            .mask = size - 1,
            .current_gen = 1,
        };
    }

    fn deinit(self: *StateTable, allocator: std.mem.Allocator) void {
        allocator.free(self.entries);
    }

    /// O(1) reset between solves without zeroing megabytes of RAM.
    inline fn reset(self: *StateTable) void {
        self.current_gen +%= 1;
        if (self.current_gen == 0) {
            @memset(self.entries, .{ .key = 0, .node_idx = 0, .gen = 0 });
            self.current_gen = 1;
        }
    }

    inline fn get(self: *const StateTable, key: u64) ?u32 {
        var slot = swar.fibonacciHash(key, self.log2_size);
        while (true) : (slot = (slot + 1) & self.mask) {
            const entry = self.entries[slot];
            if (entry.gen != self.current_gen) return null;
            if (entry.key == key) return entry.node_idx;
        }
    }

    /// Inserts `key -> node_idx` if `key` is not already present. Returns `true` if inserted.
    inline fn putIfAbsent(self: *StateTable, key: u64, node_idx: u32) bool {
        var slot = swar.fibonacciHash(key, self.log2_size);
        while (true) : (slot = (slot + 1) & self.mask) {
            const entry = &self.entries[slot];
            if (entry.gen != self.current_gen) {
                entry.* = .{
                    .key = key,
                    .node_idx = node_idx,
                    .gen = self.current_gen,
                };
                return true;
            }
            if (entry.key == key) return false;
        }
    }
};

/// Reusable Meet-in-the-Middle Solver workspace (~6.1 MB allocated once, zero allocations per solve).
pub const Solver = struct {
    // Capacities exceed even cycle-free pure tree bounds (83,980 for depth 6; 13,996 for depth 5).
    const FWD_MAX_NODES: usize = 90_000;
    const BWD_MAX_NODES: usize = 16_384;
    const FWD_LOG2_BUCKETS: u6 = 18; // 262,144 slots (<25% load factor)
    const BWD_LOG2_BUCKETS: u6 = 15; // 32,768 slots  (<38% load factor)

    fwd_nodes: []SearchNode,
    bwd_nodes: []SearchNode,
    fwd_table: StateTable,
    bwd_table: StateTable,

    pub fn init(allocator: std.mem.Allocator) !Solver {
        const fwd_nodes = try allocator.alloc(SearchNode, FWD_MAX_NODES);
        errdefer allocator.free(fwd_nodes);

        const bwd_nodes = try allocator.alloc(SearchNode, BWD_MAX_NODES);
        errdefer allocator.free(bwd_nodes);

        var fwd_table = try StateTable.init(allocator, FWD_LOG2_BUCKETS);
        errdefer fwd_table.deinit(allocator);

        const bwd_table = try StateTable.init(allocator, BWD_LOG2_BUCKETS);

        return .{
            .fwd_nodes = fwd_nodes,
            .bwd_nodes = bwd_nodes,
            .fwd_table = fwd_table,
            .bwd_table = bwd_table,
        };
    }

    pub fn deinit(self: *Solver, allocator: std.mem.Allocator) void {
        self.bwd_table.deinit(allocator);
        self.fwd_table.deinit(allocator);
        allocator.free(self.bwd_nodes);
        allocator.free(self.fwd_nodes);
    }

    /// Finds a shortest-possible `<U, R, F>` solution for `scrambled` (at most 11 moves).
    /// Returns `error.UnsolvableCube` if `scrambled` has an impossible physical corner twist.
    pub fn solve(self: *Solver, scrambled: Cube2x2) error{UnsolvableCube}!Solution {
        const goal_cube = targetSolvedFor(scrambled);
        const start_raw = scrambled.toRaw();
        const goal_raw = goal_cube.toRaw();

        if (start_raw == goal_raw) {
            return .{
                .len = 0,
                .nodes_explored = 1,
                .target_solved = goal_cube,
            };
        }

        self.fwd_table.reset();
        self.bwd_table.reset();

        // Seed forward root (scrambled)
        self.fwd_nodes[0] = .{ .state = start_raw, .parent = 0, .move_idx = ROOT_MOVE_SENTINEL };
        _ = self.fwd_table.putIfAbsent(start_raw, 0);
        var fwd_level_start: u32 = 0;
        var fwd_level_end: u32 = 1;
        var fwd_count: u32 = 1;

        // Seed backward root (target_solved)
        self.bwd_nodes[0] = .{ .state = goal_raw, .parent = 0, .move_idx = ROOT_MOVE_SENTINEL };
        _ = self.bwd_table.putIfAbsent(goal_raw, 0);
        var bwd_level_start: u32 = 0;
        var bwd_level_end: u32 = 1;
        var bwd_count: u32 = 1;

        // Alternate expanding 1 depth level at a time up to God's Number = 11
        // Odd steps expand Forward (depths 1..6); Even steps expand Backward (depths 1..5).
        var step: u8 = 1;
        while (step <= 11) : (step += 1) {
            if (step % 2 == 1) {
                if (self.expandLevel(
                    self.fwd_nodes,
                    &fwd_count,
                    fwd_level_start,
                    fwd_level_end,
                    &self.fwd_table,
                    &self.bwd_table,
                )) |hit| {
                    return self.reconstructPath(
                        hit.this_idx,
                        hit.other_idx,
                        fwd_count + bwd_count,
                        goal_cube,
                    );
                }
                fwd_level_start = fwd_level_end;
                fwd_level_end = fwd_count;
            } else {
                if (self.expandLevel(
                    self.bwd_nodes,
                    &bwd_count,
                    bwd_level_start,
                    bwd_level_end,
                    &self.bwd_table,
                    &self.fwd_table,
                )) |hit| {
                    return self.reconstructPath(
                        hit.other_idx,
                        hit.this_idx,
                        fwd_count + bwd_count,
                        goal_cube,
                    );
                }
                bwd_level_start = bwd_level_end;
                bwd_level_end = bwd_count;
            }
        }

        return error.UnsolvableCube;
    }

    const Collision = struct {
        this_idx: u32,
        other_idx: u32,
    };

    fn expandLevel(
        self: *Solver,
        nodes: []SearchNode,
        count_ptr: *u32,
        level_start: u32,
        level_end: u32,
        own_table: *StateTable,
        opposite_table: *const StateTable,
    ) ?Collision {
        _ = self;
        var count = count_ptr.*;
        var idx = level_start;
        while (idx < level_end) : (idx += 1) {
            const node = nodes[idx];
            const skip_face: u8 = if (node.move_idx == ROOT_MOVE_SENTINEL) 0xFF else node.move_idx / 3;

            for (SEARCH_MOVES, 0..) |move, m_usize| {
                const m_idx: u8 = @intCast(m_usize);
                if (m_idx / 3 == skip_face) continue; // prune redundant same-face turns

                const next_raw = swar.apply(node.state, move);

                // Did we collide with the opposite search tree (`cube_a == cube_b`)?
                if (opposite_table.get(next_raw)) |opp_idx| {
                    nodes[count] = .{
                        .state = next_raw,
                        .parent = idx,
                        .move_idx = m_idx,
                    };
                    count_ptr.* = count + 1;
                    return .{
                        .this_idx = count,
                        .other_idx = opp_idx,
                    };
                }

                if (own_table.putIfAbsent(next_raw, count)) {
                    nodes[count] = .{
                        .state = next_raw,
                        .parent = idx,
                        .move_idx = m_idx,
                    };
                    count += 1;
                }
            }
        }
        count_ptr.* = count;
        return null;
    }

    fn reconstructPath(
        self: *const Solver,
        fwd_hit_idx: u32,
        bwd_hit_idx: u32,
        nodes_explored: u32,
        goal_cube: Cube2x2,
    ) Solution {
        var sol = Solution{
            .nodes_explored = nodes_explored,
            .target_solved = goal_cube,
        };

        // 1. Walk forward tree from meeting point back to `scrambled`, then reverse.
        var fwd_rev: [8]Move = undefined;
        var fwd_len: u8 = 0;
        var cur = fwd_hit_idx;
        while (self.fwd_nodes[cur].move_idx != ROOT_MOVE_SENTINEL) {
            fwd_rev[fwd_len] = SEARCH_MOVES[self.fwd_nodes[cur].move_idx];
            fwd_len += 1;
            cur = self.fwd_nodes[cur].parent;
        }
        var out_idx: u8 = 0;
        while (fwd_len > 0) {
            fwd_len -= 1;
            sol.moves_buf[out_idx] = fwd_rev[fwd_len];
            out_idx += 1;
        }

        // 2. Walk backward tree from meeting point back to `target_solved`, inverting each move.
        cur = bwd_hit_idx;
        while (self.bwd_nodes[cur].move_idx != ROOT_MOVE_SENTINEL) {
            const bwd_move = SEARCH_MOVES[self.bwd_nodes[cur].move_idx];
            sol.moves_buf[out_idx] = bwd_move.inverse();
            out_idx += 1;
            cur = self.bwd_nodes[cur].parent;
        }

        sol.len = out_idx;
        return sol;
    }
};

/// Convenience one-shot solve helper. For repeated solves, prefer reusing a `Solver` instance.
pub fn solve(allocator: std.mem.Allocator, scrambled: Cube2x2) !Solution {
    var solver = try Solver.init(allocator);
    defer solver.deinit(allocator);
    return solver.solve(scrambled);
}

// ============================================================================
// Unit Tests
// ============================================================================

test "all 24 comptime solved orientations have uniform face colors" {
    for (SOLVED_BY_DBL, 0..) |c, i| {
        try std.testing.expectEqual(i, dblIndex(c));
        try std.testing.expect(isSolvedAnyOrientation(c));

        const net = c.toFacelets();
        inline for (.{ net.u, net.d, net.f, net.b, net.r, net.l }) |face| {
            try std.testing.expectEqual(face[0], face[1]);
            try std.testing.expectEqual(face[0], face[2]);
            try std.testing.expectEqual(face[0], face[3]);
        }
    }
}

test "meet-in-the-middle solves 0-move, 6-face scrambles, and 11-move antipodes optimally" {
    const gpa = std.testing.allocator;
    var solver = try Solver.init(gpa);
    defer solver.deinit(gpa);

    // 0 moves
    {
        const sol = try solver.solve(Cube2x2.solved);
        try std.testing.expectEqual(@as(u8, 0), sol.len);
    }

    // 1 move on L (moves DBL! Should solve in 1 move R' to rotated solved state)
    {
        const c = Cube2x2.solved.apply(.L);
        const sol = try solver.solve(c);
        try std.testing.expectEqual(@as(u8, 1), sol.len);
        var check = c;
        for (sol.moves()) |m| check = check.apply(m);
        try std.testing.expect(isSolvedAnyOrientation(check));
    }

    // Known God's Number = 11 HTM antipode: pure diagonal corner swap (Y-Perm)
    // is one of the 2,644 states at exact maximum distance 11 on a 2x2!
    {
        const y_perm = try Cube2x2.solved.applySequence("F R U' R' U' R U R' F' R U R' U' R' F R F'");
        const sol = try solver.solve(y_perm);
        try std.testing.expectEqual(@as(u8, 11), sol.len);
        var check = y_perm;
        for (sol.moves()) |m| check = check.apply(m);
        try std.testing.expect(isSolvedAnyOrientation(check));
    }

    // 100 random 30-move scrambles across all 18 moves
    const all_moves = std.enums.values(Move);
    var prng = std.Random.DefaultPrng.init(0x2026_C0BE);
    const rand = prng.random();

    for (0..100) |_| {
        var c = Cube2x2.solved;
        for (0..30) |_| {
            c = c.apply(all_moves[rand.uintLessThan(usize, all_moves.len)]);
        }
        const sol = try solver.solve(c);
        try std.testing.expect(sol.len <= 11);

        var verify = c;
        for (sol.moves()) |m| verify = verify.apply(m);
        try std.testing.expectEqual(sol.target_solved, verify);
        try std.testing.expect(isSolvedAnyOrientation(verify));
    }
}

test "unsolvable twisted corner returns error.UnsolvableCube cleanly" {
    const gpa = std.testing.allocator;
    var solver = try Solver.init(gpa);
    defer solver.deinit(gpa);

    var illegal = Cube2x2.solved;
    illegal.urf.twist = 1; // physically impossible single-corner twist!
    try std.testing.expectError(error.UnsolvableCube, solver.solve(illegal));
}
