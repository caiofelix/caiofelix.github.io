const std = @import("std");
const Io = std.Io;
const cube_lib = @import("cube");
const Color = cube_lib.Color;
const Cube2x2 = cube_lib.Cube2x2;
const Facelets = cube_lib.Facelets;
const Move = cube_lib.Move;
const Solver = cube_lib.solver.Solver;

const Cube3x3 = cube_lib.cube3x3.Cube3x3;
const Facelets3x3 = cube_lib.cube3x3.Facelets3x3;
const Solver3x3 = cube_lib.solver3x3.Solver3x3;

fn printUsage(out: *Io.Writer) !void {
    try out.writeAll(
        \\Usage (2x2 is default; pass --3x3 as first flag for 3x3 mode!):
        \\  zig build run                                       2x2 showcase & benchmark
        \\  zig build run -- --input                            2x2 interactive 24-sticker input
        \\  zig build run -- --colors "U:WWWW F:GGGG ..."       2x2 solve 24-sticker configuration
        \\  zig build run -- --hex 0x0A01_0813_0706_0415        2x2 solve raw 64-bit integer
        \\  zig build run -- "R U2 F' D' L B2"                  2x2 scramble & optimal solve
        \\
        \\  zig build run -- --3x3                              3x3 showcase (Superflip!) & benchmark
        \\  zig build run -- --3x3 "R U R' U' F2 L D' B2"       3x3 scramble & Kociemba Two-Phase solve
        \\  zig build run -- --3x3 --input                      3x3 interactive 54-sticker input
        \\  zig build run -- --3x3 --colors "U:WWWWWWWWW ..."   3x3 solve 54-sticker configuration
        \\
        \\  zig build serve                                     Launch 3D WebGL UI (both 2x2 & 3x3!)
        \\
    );
}

fn describeConfigError(err: Cube3x3.ConfigError) []const u8 {
    return switch (err) {
        error.InvalidColor => "Invalid color letter (expected only W, Y, G, B, R, O).",
        error.InvalidFaceLabel => "Invalid face label (expected U:, D:, F:, B:, R:, or L:).",
        error.DuplicateFace => "A face was specified more than once.",
        error.MissingFace => "Missing one or more of the 6 faces (U, D, F, B, R, L).",
        error.WrongStickerCount => "Wrong number of stickers per face (4/face for 2x2; 9/face for 3x3).",
        error.InvalidCenterColor => "3x3 center stickers must match WCA orientation (U=W, D=Y, F=G, B=B, R=R, L=O).",
        error.InvalidCornerColors => "One of the 8 corners has an impossible color combination.",
        error.InvalidEdgeColors => "One of the 12 edges has an impossible color combination.",
        error.DuplicateCornerPiece => "The same physical corner piece appears twice (check for a color typo!).",
        error.DuplicateEdgePiece => "The same physical edge piece appears twice (check for a color typo!).",
        error.UnsolvableCornerTwist => "Physically unsolvable corner twist parity (a corner is twisted in place!).",
        error.UnsolvableEdgeFlip => "Physically unsolvable edge flip parity (an odd number of edges are flipped!).",
        error.UnsolvablePermutationParity => "Physically unsolvable permutation parity (2 pieces swapped alone!).",
        error.InvalidHexFormat => "Invalid 64-bit hexadecimal number.",
        error.InvalidRawCubeState => "Raw integer has non-zero padding bits or out-of-range fields.",
    };
}

fn runAndDisplaySolve2x2(
    out: *Io.Writer,
    io: Io,
    solver: *Solver,
    label: []const u8,
    scrambled: Cube2x2,
    remind_orientation: bool,
) !void {
    try out.writeAll("=========================================================================\n");
    try out.print("  [2x2] {s}\n", .{label});
    try out.writeAll("=========================================================================\n");
    try out.writeAll("[Input 2x2 State]\n");
    try scrambled.renderTerminal(out);

    const t0 = Io.Clock.awake.now(io);
    const sol = solver.solve(scrambled) catch {
        try out.writeAll("\nError: 2x2 cube state is physically unsolvable!\n");
        return;
    };
    const t1 = Io.Clock.awake.now(io);
    const elapsed_us: f64 = @as(f64, @floatFromInt(t0.durationTo(t1).nanoseconds)) / 1000.0;

    try out.writeAll("\n[Meet-in-the-Middle Optimal Solution]\n");
    if (remind_orientation) {
        try out.writeAll("  Hold cube with : U face on TOP, F face facing FRONT\n");
    }
    try out.print("  Moves ({d:>2})     : ", .{sol.len});
    try sol.formatNotation(out);
    try out.writeByte('\n');

    const pct: f64 = (@as(f64, @floatFromInt(sol.nodes_explored)) / 3_674_160.0) * 100.0;
    try out.print("  States visited : {d} / 3,674,160 ({d:.4}%)\n", .{ sol.nodes_explored, pct });
    try out.print("  Solve time     : {d:.1} us ({d:.3} ms)\n\n", .{ elapsed_us, elapsed_us / 1000.0 });

    var verified = scrambled;
    for (sol.moves()) |m| verified = verified.apply(m);
    try out.print("[After Applying Solution -> Solved: {}]\n", .{
        cube_lib.solver.isSolvedAnyOrientation(verified),
    });
    try verified.renderTerminal(out);
    try out.writeByte('\n');
}

fn runAndDisplaySolve3x3(
    out: *Io.Writer,
    io: Io,
    solver: *const Solver3x3,
    label: []const u8,
    scrambled: Cube3x3,
) !void {
    try out.writeAll("=========================================================================\n");
    try out.print("  [3x3] {s}\n", .{label});
    try out.writeAll("=========================================================================\n");
    try out.writeAll("[Input 3x3 State (128-bit = Corners u64 + Edges u64)]\n");
    try scrambled.renderTerminal(out);

    const t0 = Io.Clock.awake.now(io);
    const sol = solver.solve(scrambled) catch {
        try out.writeAll("\nError: 3x3 cube state is physically unsolvable!\n");
        return;
    };
    const t1 = Io.Clock.awake.now(io);
    const elapsed_us: f64 = @as(f64, @floatFromInt(t0.durationTo(t1).nanoseconds)) / 1000.0;

    try out.writeAll("\n[Kociemba Two-Phase IDA* Solution]\n");
    try out.print("  Hold cube with : White center on TOP (U), Green center on FRONT (F)\n", .{});
    try out.print("  Moves ({d:>2})     : ", .{sol.len});
    try sol.formatNotation(out);
    try out.print("   [Phase 1: {d} + Phase 2: {d}]\n", .{ sol.phase1_len, sol.len - sol.phase1_len });
    try out.print("  IDA* nodes     : {d}\n", .{sol.nodes_explored});
    try out.print("  Solve time     : {d:.1} us ({d:.3} ms)\n\n", .{ elapsed_us, elapsed_us / 1000.0 });

    var verified = scrambled;
    for (sol.moves()) |m| verified = verified.apply(m);
    try out.print("[After Applying Solution -> Solved: {}]\n", .{verified.isSolved()});
    try verified.renderTerminal(out);
    try out.writeByte('\n');
}

fn parseFaceColors(comptime N: usize, line: []const u8) error{ BadCount, InvalidColor }![N]Color {
    var colors: [N]Color = undefined;
    var count: usize = 0;
    for (line) |ch| {
        if (std.ascii.isWhitespace(ch) or ch == ',') continue;
        if (count >= N) return error.BadCount;
        colors[count] = try Color.fromChar(ch);
        count += 1;
    }
    if (count != N) return error.BadCount;
    return colors;
}

fn interactiveInputCube2x2(in: *Io.Reader, out: *Io.Writer) !?Cube2x2 {
    try out.writeAll(
        \\=========================================================================
        \\  INTERACTIVE 2x2 CUBE INPUT (4 stickers per face: TL TR BL BR)
        \\=========================================================================
        \\
    );
    var net: Facelets = undefined;
    const prompts = [_]struct { title: []const u8, guide: []const u8, dest: *[4]Color }{
        .{ .title = "F (FRONT)", .guide = "Look straight at FRONT (U is up, D is down)", .dest = &net.f },
        .{ .title = "U (UP)   ", .guide = "Tilt TOP toward you (B is up, F is down)   ", .dest = &net.u },
        .{ .title = "R (RIGHT)", .guide = "Look at RIGHT face (keep U on top!)        ", .dest = &net.r },
        .{ .title = "B (BACK) ", .guide = "Look at BACK face (keep U on top!)         ", .dest = &net.b },
        .{ .title = "L (LEFT) ", .guide = "Look at LEFT face (keep U on top!)         ", .dest = &net.l },
        .{ .title = "D (DOWN) ", .guide = "Tilt BOTTOM toward you (F is up, B is down)", .dest = &net.d },
    };
    for (prompts) |p| {
        while (true) {
            try out.print("  {s} [{s}] > ", .{ p.title, p.guide });
            try out.flush();
            const line = (try in.takeDelimiter('\n')) orelse return null;
            p.dest.* = parseFaceColors(4, line) catch {
                try out.writeAll("    Enter 4 valid colors (W, Y, G, B, R, O), e.g. WGRY\n");
                continue;
            };
            break;
        }
    }
    try out.writeByte('\n');
    return Cube2x2.fromFacelets(net) catch |err| {
        try out.print("Configuration error: {s}\n", .{describeConfigError(err)});
        try out.flush();
        return null;
    };
}

fn interactiveInputCube3x3(in: *Io.Reader, out: *Io.Writer) !?Cube3x3 {
    try out.writeAll(
        \\=========================================================================
        \\  INTERACTIVE 3x3 CUBE INPUT (Hold White center UP, Green center FRONT!)
        \\  Enter 9 colors per face in reading order (1..9: top row, mid row, bot row)
        \\=========================================================================
        \\
    );
    var net: Facelets3x3 = undefined;
    const prompts = [_]struct { title: []const u8, guide: []const u8, dest: *[9]Color }{
        .{ .title = "F (Green center) ", .guide = "White on top, look at Green face ", .dest = &net.f },
        .{ .title = "U (White center) ", .guide = "Tilt White toward you (Blue top) ", .dest = &net.u },
        .{ .title = "R (Red center)   ", .guide = "White on top, look at Red face   ", .dest = &net.r },
        .{ .title = "B (Blue center)  ", .guide = "White on top, look at Blue face  ", .dest = &net.b },
        .{ .title = "L (Orange center)", .guide = "White on top, look at Orange face", .dest = &net.l },
        .{ .title = "D (Yellow center)", .guide = "Tilt Yellow toward you (Green up)", .dest = &net.d },
    };
    for (prompts) |p| {
        while (true) {
            try out.print("  {s} [{s}] > ", .{ p.title, p.guide });
            try out.flush();
            const line = (try in.takeDelimiter('\n')) orelse return null;
            p.dest.* = parseFaceColors(9, line) catch {
                try out.writeAll("    Enter 9 valid colors (W, Y, G, B, R, O), e.g. WGR GWG YBO\n");
                continue;
            };
            break;
        }
    }
    try out.writeByte('\n');
    return Cube3x3.fromFacelets(net) catch |err| {
        try out.print("Configuration error: {s}\n", .{describeConfigError(err)});
        try out.flush();
        return null;
    };
}

fn run3x3Cli(
    gpa: std.mem.Allocator,
    arena: std.mem.Allocator,
    io: Io,
    out: *Io.Writer,
    sub_args: []const [:0]const u8,
) !void {
    const init_t0 = Io.Clock.awake.now(io);
    var solver3 = try Solver3x3.init(gpa);
    defer solver3.deinit(gpa);
    const init_ms = @as(f64, @floatFromInt(init_t0.durationTo(Io.Clock.awake.now(io)).nanoseconds)) / 1_000_000.0;

    if (sub_args.len > 0) {
        const flag = sub_args[0];
        if (std.mem.eql(u8, flag, "--input") or std.mem.eql(u8, flag, "-i")) {
            var stdin_buffer: [256]u8 = undefined;
            var stdin_file_reader: Io.File.Reader = .init(.stdin(), io, &stdin_buffer);
            if (try interactiveInputCube3x3(&stdin_file_reader.interface, out)) |cube| {
                try runAndDisplaySolve3x3(out, io, &solver3, "YOUR SCRAMBLED 3x3 CUBE", cube);
            }
            return;
        }

        if (std.mem.eql(u8, flag, "--colors") or std.mem.eql(u8, flag, "-c")) {
            if (sub_args.len < 2) {
                try out.writeAll("Error: --colors requires a 54-sticker color string.\n");
                return;
            }
            const joined = try std.mem.join(arena, " ", sub_args[1..]);
            const cube = Cube3x3.parseColors(joined) catch |err| {
                try out.print("3x3 color configuration error: {s}\n", .{describeConfigError(err)});
                return;
            };
            try runAndDisplaySolve3x3(out, io, &solver3, "CUSTOM 3x3 COLOR CONFIGURATION", cube);
            return;
        }

        var scrambled = Cube3x3.solved;
        var label_buf: [256]u8 = undefined;
        var label_writer: Io.Writer = .fixed(&label_buf);
        try label_writer.writeAll("CUSTOM SCRAMBLE:");
        for (sub_args) |arg| {
            try label_writer.print(" {s}", .{arg});
            scrambled = scrambled.applySequence(arg) catch {
                try out.print("Error: invalid move token or flag '{s}'.\n\n", .{arg});
                try printUsage(out);
                return;
            };
        }
        try runAndDisplaySolve3x3(out, io, &solver3, label_writer.buffered(), scrambled);
        return;
    }

    try out.print("(Kociemba Two-Phase 5.6 MB tables initialized in {d:.1} ms)\n\n", .{init_ms});

    // 1. Standard WCA-style 20-move 3x3 scramble
    const wca_scramble = "R U2 F' D' L B2 U' R2 D F2 L2 U' B D' R' F U2 L'";
    const wca_cube = try Cube3x3.solved.applySequence(wca_scramble);
    try runAndDisplaySolve3x3(out, io, &solver3, "1. WCA SCRAMBLE: \"" ++ wca_scramble ++ "\"", wca_cube);

    // 2. Superflip: the famous 20-move God's Number antipode (all 12 edges flipped in place!)
    const superflip_seq = "U R2 F B R B2 R U2 L B2 R U' D' R2 F R' L B2 U2 F2";
    const superflip = try Cube3x3.solved.applySequence(superflip_seq);
    try runAndDisplaySolve3x3(out, io, &solver3, "2. SUPERFLIP (20-move antipode: all 12 edges flipped in place!)", superflip);

    // 3. 50-cube 3x3 benchmark
    const all_moves = std.enums.values(Move);
    var prng = std.Random.DefaultPrng.init(0x3333_2026);
    const rand = prng.random();
    const bench_count: usize = 50;
    var scrambles: [bench_count]Cube3x3 = undefined;
    for (&scrambles) |*slot| {
        var c = Cube3x3.solved;
        for (0..40) |_| c = c.apply(all_moves[rand.uintLessThan(usize, all_moves.len)]);
        slot.* = c;
    }

    var total_moves: usize = 0;
    var max_moves: u8 = 0;
    const bt0 = Io.Clock.awake.now(io);
    for (scrambles) |c| {
        const sol = try solver3.solve(c);
        total_moves += sol.len;
        if (sol.len > max_moves) max_moves = sol.len;
    }
    const total_ms = @as(f64, @floatFromInt(bt0.durationTo(Io.Clock.awake.now(io)).nanoseconds)) / 1_000_000.0;

    try out.writeAll("=========================================================================\n");
    try out.print("  [3x3] 3. KOCIEMBA BENCHMARK ({d} random 40-move scrambles)\n", .{bench_count});
    try out.writeAll("=========================================================================\n");
    try out.print("  Avg solution length : {d:.2} moves (max observed: {d})\n", .{
        @as(f64, @floatFromInt(total_moves)) / @as(f64, @floatFromInt(bench_count)),
        max_moves,
    });
    try out.print("  Avg time per solve  : {d:.2} ms\n", .{
        total_ms / @as(f64, @floatFromInt(bench_count)),
    });
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    const arena = init.arena.allocator();
    const args = try init.minimal.args.toSlice(arena);
    const io = init.io;

    var stdout_buffer: [8192]u8 = undefined;
    var stdout_file_writer: Io.File.Writer = .init(.stdout(), io, &stdout_buffer);
    const out = &stdout_file_writer.interface;

    if (args.len > 1) {
        const flag = args[1];

        if (std.mem.eql(u8, flag, "--help") or std.mem.eql(u8, flag, "-h")) {
            try printUsage(out);
            try out.flush();
            return;
        }

        if (std.mem.eql(u8, flag, "--3x3") or std.mem.eql(u8, flag, "-3")) {
            try run3x3Cli(gpa, arena, io, out, args[2..]);
            try out.flush();
            return;
        }
    }

    var solver = try Solver.init(gpa);
    defer solver.deinit(gpa);

    if (args.len > 1) {
        const flag = args[1];

        if (std.mem.eql(u8, flag, "--input") or std.mem.eql(u8, flag, "-i")) {
            var stdin_buffer: [256]u8 = undefined;
            var stdin_file_reader: Io.File.Reader = .init(.stdin(), io, &stdin_buffer);
            if (try interactiveInputCube2x2(&stdin_file_reader.interface, out)) |cube| {
                try runAndDisplaySolve2x2(out, io, &solver, "YOUR SCRAMBLED CUBE", cube, true);
            }
            try out.flush();
            return;
        }

        if (std.mem.eql(u8, flag, "--colors") or std.mem.eql(u8, flag, "-c")) {
            if (args.len < 3) {
                try out.writeAll("Error: --colors requires a color string argument.\n\n");
                try printUsage(out);
                try out.flush();
                return;
            }
            const joined = try std.mem.join(arena, " ", args[2..]);
            const cube = Cube2x2.parseColors(joined) catch |err| {
                try out.print("Color configuration error: {s}\n", .{describeConfigError(err)});
                try out.flush();
                return;
            };
            try runAndDisplaySolve2x2(out, io, &solver, "CUSTOM COLOR CONFIGURATION", cube, true);
            try out.flush();
            return;
        }

        if (std.mem.eql(u8, flag, "--hex") or std.mem.eql(u8, flag, "-x")) {
            if (args.len < 3) {
                try out.writeAll("Error: --hex requires a 64-bit hex state (e.g. 0x0A01_0813_0706_0415).\n");
                try out.flush();
                return;
            }
            const cube = Cube2x2.parseHex(args[2]) catch |err| {
                try out.print("Hex state error: {s}\n", .{describeConfigError(err)});
                try out.flush();
                return;
            };
            try runAndDisplaySolve2x2(out, io, &solver, "CUSTOM 64-BIT HEX STATE", cube, false);
            try out.flush();
            return;
        }

        var scrambled = Cube2x2.solved;
        var label_buf: [256]u8 = undefined;
        var label_writer: Io.Writer = .fixed(&label_buf);
        try label_writer.writeAll("CUSTOM SCRAMBLE:");
        for (args[1..]) |arg| {
            try label_writer.print(" {s}", .{arg});
            scrambled = scrambled.applySequence(arg) catch {
                try out.print("Error: invalid move token or flag '{s}'.\n\n", .{arg});
                try printUsage(out);
                try out.flush();
                return;
            };
        }
        try runAndDisplaySolve2x2(out, io, &solver, label_writer.buffered(), scrambled, false);
        try out.flush();
        return;
    }

    // Default 2x2 showcase:
    const scramble_6face = "R U2 F' D' L B2";
    const cube_6face = try Cube2x2.solved.applySequence(scramble_6face);
    try runAndDisplaySolve2x2(
        out,
        io,
        &solver,
        "1. 6-FACE SCRAMBLE: \"R U2 F' D' L B2\" (Anchors moved DBL corner!)",
        cube_6face,
        false,
    );

    const antipode_seq = "F R U' R' U' R U R' F' R U R' U' R' F R F'";
    const antipode_cube = try Cube2x2.solved.applySequence(antipode_seq);
    try runAndDisplaySolve2x2(
        out,
        io,
        &solver,
        "2. GOD'S NUMBER = 11 ANTIPODE (Y-Perm diagonal swap: 17 human moves -> 11 optimal!)",
        antipode_cube,
        false,
    );

    try out.writeAll("Tip: run 3x3 mode with `zig build run -Doptimize=ReleaseFast -- --3x3` or `zig build serve`!\n");
    try out.flush();
}

test "cli 2x2 and 3x3 interactive reader sanity" {
    var fake_in: Io.Reader = .fixed("GYOR\nYYYR\nBGWW\nOORG\nBROW\nBBWG\n");
    var discard_buf: [2048]u8 = undefined;
    var discard_out: Io.Writer = .fixed(&discard_buf);
    const parsed = (try interactiveInputCube2x2(&fake_in, &discard_out)).?;
    const expected = try Cube2x2.solved.applySequence("R U2 F' D' L B2");
    try std.testing.expectEqual(expected, parsed);
}
