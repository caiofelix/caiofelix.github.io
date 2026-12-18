//! C-ABI / WebAssembly (`wasm32-freestanding`) Bridge for BOTH 2x2 (`u64`) & 3x3 (`2 x u64`).
//!
//! Exposes pure integer / fixed-buffer entry points so external languages
//! (JavaScript/Three.js via WASM, Python `ctypes`, C/C++, Godot) can drive both
//! the 64-bit 2x2 Meet-in-the-Middle engine and the 128-bit 3x3 Kociemba Two-Phase engine.

const std = @import("std");
const cube_lib = @import("cube");
const Color = cube_lib.Color;
const Cube2x2 = cube_lib.Cube2x2;
const Facelets = cube_lib.Facelets;
const Move = cube_lib.Move;
const Solver = cube_lib.solver.Solver;

const c3 = cube_lib.cube3x3;
const Cube3x3 = c3.Cube3x3;
const Edges64 = c3.Edges64;
const Facelets3x3 = c3.Facelets3x3;
const Solver3x3 = cube_lib.solver3x3.Solver3x3;

// Static 16 MB scratch arena in WASM linear memory (holds both 2x2 and 3x3 solver tables).
var solver_memory: [16 * 1024 * 1024]u8 align(16) = undefined;
var fba = std.heap.FixedBufferAllocator.init(&solver_memory);
var global_solver: ?Solver = null;
var global_solver3: ?Solver3x3 = null;

// Shared fixed buffers for zero-allocation JS <-> WASM data exchange (2x2).
var facelets_out_buf: [24]u8 = undefined;
var paint_in_buf: [24]u8 = undefined;
var paint_status_byte: u8 = 0;
var solution_moves_buf: [16]u8 = undefined;
var last_nodes_explored: u32 = 0;
var last_target_solved: u64 = Cube2x2.solved.toRaw();

// Shared fixed buffers for zero-allocation JS <-> WASM data exchange (3x3).
var facelets3_out_buf: [54]u8 = undefined;
var paint3_in_buf: [54]u8 = undefined;
var decoded3_corners: u64 = Cube2x2.solved.toRaw();
var decoded3_edges: u64 = Edges64.solved.toRaw();
var solution3_moves_buf: [32]u8 = undefined;
var last3_phase1_len: u8 = 0;
var last3_nodes_explored: u32 = 0;

// ============================================================================
// 2x2 Exports (`u64`)
// ============================================================================

export fn cube_init() bool {
    if (global_solver != null) return true;
    global_solver = Solver.init(fba.allocator()) catch return false;
    return true;
}

export fn cube_solved() u64 {
    return Cube2x2.solved.toRaw();
}

export fn cube_apply_move(raw: u64, move_id: u8) u64 {
    if (move_id >= 18) return raw;
    const move: Move = @enumFromInt(@as(u5, @intCast(move_id)));
    return cube_lib.swar.apply(raw, move);
}

export fn cube_is_solved(raw: u64) bool {
    return cube_lib.solver.isSolvedAnyOrientation(Cube2x2.fromRaw(raw));
}

export fn cube_to_facelets(raw: u64) *const [24]u8 {
    const net = Cube2x2.fromRaw(raw).toFacelets();
    inline for (.{ net.u, net.d, net.f, net.b, net.r, net.l }, 0..) |face, f_idx| {
        inline for (0..4) |s_idx| {
            facelets_out_buf[f_idx * 4 + s_idx] = @intFromEnum(face[s_idx]);
        }
    }
    return &facelets_out_buf;
}

export fn cube_paint_buf() *[24]u8 {
    return &paint_in_buf;
}

export fn cube_status_ptr() *u8 {
    return &paint_status_byte;
}

export fn cube_from_paint_buf(out_status: *u8) u64 {
    var net: Facelets = undefined;
    const faces = [6]*[4]Color{ &net.u, &net.d, &net.f, &net.b, &net.r, &net.l };

    for (faces, 0..) |face_ptr, f_idx| {
        for (0..4) |s_idx| {
            const val = paint_in_buf[f_idx * 4 + s_idx];
            if (val > 5) {
                out_status.* = 1;
                return 0;
            }
            face_ptr[s_idx] = @enumFromInt(@as(u3, @intCast(val)));
        }
    }

    const decoded = Cube2x2.fromFacelets(net) catch |err| {
        out_status.* = switch (err) {
            error.InvalidCornerColors => 2,
            error.DuplicateCornerPiece => 3,
            error.UnsolvableCornerTwist => 4,
            else => 2,
        };
        return 0;
    };

    out_status.* = 0;
    return decoded.toRaw();
}

export fn cube_solve(raw: u64) i32 {
    if (global_solver == null) {
        if (!cube_init()) return -2;
    }
    var solver = &(global_solver.?);
    const sol = solver.solve(Cube2x2.fromRaw(raw)) catch return -1;

    for (sol.moves(), 0..) |m, i| {
        solution_moves_buf[i] = @intFromEnum(m);
    }
    last_nodes_explored = sol.nodes_explored;
    last_target_solved = sol.target_solved.toRaw();
    return @intCast(sol.len);
}

export fn cube_solution_moves() *const [16]u8 {
    return &solution_moves_buf;
}

export fn cube_last_nodes_explored() u32 {
    return last_nodes_explored;
}

export fn cube_last_target_solved() u64 {
    return last_target_solved;
}

// ============================================================================
// 3x3 Exports (`corners: u64` + `edges: u64` = 128 bits)
// ============================================================================

export fn cube3_init() bool {
    if (global_solver3 != null) return true;
    global_solver3 = Solver3x3.init(fba.allocator()) catch return false;
    return true;
}

export fn cube3_solved_corners() u64 {
    return Cube2x2.solved.toRaw();
}

export fn cube3_solved_edges() u64 {
    return Edges64.solved.toRaw();
}

export fn cube3_apply_move_corners(corners: u64, move_id: u8) u64 {
    return cube_apply_move(corners, move_id);
}

export fn cube3_apply_move_edges(edges: u64, move_id: u8) u64 {
    if (move_id >= 18) return edges;
    const move: Move = @enumFromInt(@as(u5, @intCast(move_id)));
    return Edges64.applySwar(edges, move);
}

export fn cube3_is_solved(corners: u64, edges: u64) bool {
    const c = Cube3x3{
        .corners = Cube2x2.fromRaw(corners),
        .edges = Edges64.fromRaw(edges),
    };
    return c.isSolved();
}

/// Projects `(corners, edges)` into 54 color IDs (`[U(0..8), D(0..8), F(0..8), B(0..8), R(0..8), L(0..8)]`).
export fn cube3_to_facelets(corners: u64, edges: u64) *const [54]u8 {
    const c = Cube3x3{
        .corners = Cube2x2.fromRaw(corners),
        .edges = Edges64.fromRaw(edges),
    };
    const net = c.toFacelets();
    inline for (.{ net.u, net.d, net.f, net.b, net.r, net.l }, 0..) |face, f_idx| {
        inline for (0..9) |s_idx| {
            facelets3_out_buf[f_idx * 9 + s_idx] = @intFromEnum(face[s_idx]);
        }
    }
    return &facelets3_out_buf;
}

export fn cube3_paint_buf() *[54]u8 {
    return &paint3_in_buf;
}

/// Validates and decodes the 54 stickers in `cube3_paint_buf()`.
/// Returns `0` on success (read results via `cube3_decoded_corners()` / `cube3_decoded_edges()`),
/// or an error code `1..5`.
export fn cube3_decode_paint_buf() u8 {
    var net: Facelets3x3 = undefined;
    const faces = [6]*[9]Color{ &net.u, &net.d, &net.f, &net.b, &net.r, &net.l };

    for (faces, 0..) |face_ptr, f_idx| {
        for (0..9) |s_idx| {
            const val = paint3_in_buf[f_idx * 9 + s_idx];
            if (val > 5) return 1;
            face_ptr[s_idx] = @enumFromInt(@as(u3, @intCast(val)));
        }
    }

    const decoded = Cube3x3.fromFacelets(net) catch |err| {
        return switch (err) {
            error.InvalidCenterColor => 1,
            error.InvalidCornerColors, error.InvalidEdgeColors => 2,
            error.DuplicateCornerPiece, error.DuplicateEdgePiece => 3,
            error.UnsolvableCornerTwist, error.UnsolvableEdgeFlip => 4,
            error.UnsolvablePermutationParity => 5,
            else => 2,
        };
    };

    decoded3_corners = decoded.corners.toRaw();
    decoded3_edges = decoded.edges.toRaw();
    return 0;
}

export fn cube3_decoded_corners() u64 {
    return decoded3_corners;
}

export fn cube3_decoded_edges() u64 {
    return decoded3_edges;
}

/// Runs Kociemba's Two-Phase IDA* 3x3 solver. Returns total move count (`0..22`), or `< 0` on error.
export fn cube3_solve(corners: u64, edges: u64) i32 {
    if (global_solver3 == null) {
        if (!cube3_init()) return -2;
    }
    const solver = &(global_solver3.?);
    const cube = Cube3x3{
        .corners = Cube2x2.fromRaw(corners),
        .edges = Edges64.fromRaw(edges),
    };
    const sol = solver.solve(cube) catch return -1;

    for (sol.moves(), 0..) |m, i| {
        solution3_moves_buf[i] = @intFromEnum(m);
    }
    last3_phase1_len = sol.phase1_len;
    last3_nodes_explored = sol.nodes_explored;
    return @intCast(sol.len);
}

export fn cube3_solution_moves() *const [32]u8 {
    return &solution3_moves_buf;
}

export fn cube3_last_phase1_len() u8 {
    return last3_phase1_len;
}

export fn cube3_last_nodes_explored() u32 {
    return last3_nodes_explored;
}
