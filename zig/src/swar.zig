//! SWAR (SIMD Within A Register) & Bitwise Register Operations for `Cube2x2`.
//!
//! Every function here operates directly on the raw `u64` representation of a
//! 2x2 cube, using zero branches and zero modulo/division instructions.
//!
//! Byte layout inside `u64` (little-endian bit order, Byte 0 = bits 0..7):
//!   Byte 7 | Byte 6 | Byte 5 | Byte 4 || Byte 3 | Byte 2 | Byte 1 | Byte 0
//!    dlf   |  dbl   |  drb   |  dfr   ||  ubr   |  ulb   |  ufl   |  urf
//!   [---------- D Layer -------------]  [---------- U Layer -------------]
//!
//! Inside each byte:
//!   bits 0..2 = piece id (0..7)
//!   bits 3..4 = twist    (0..2)
//!   bits 5..7 = padding  (always 000; used as SWAR arithmetic headroom!)

const std = @import("std");
const root = @import("root.zig");
const Move = root.Move;

/// Parallel SWAR Modulo-3 Twist Addition across all 8 corner bytes at once!
///
/// `delta_mask` places `1 << 3` (0x08) in bytes needing +1 twist,
/// `2 << 3` (0x10) in bytes needing +2 twist, and `0x00` elsewhere.
///
/// Why this works without `% 3` or `if` branches:
///   Because bits 5..7 of every byte are `000`, adding `delta` (1 or 2) at bit 3
///   produces a 3-bit sum in bits 3..5 in the range `0..4`:
///     0 (000), 1 (001), 2 (010) -> < 3, keep as-is
///     3 (011), 4 (100)          -> >= 3, subtract 3!
///
///   Notice a 3-bit value (b5 b4 b3) in 0..4 is >= 3 iff:
///     `b5 == 1` OR `(b4 == 1 AND b3 == 1)`
///   We compute that single flag bit at position 3 (0x08) for all 8 bytes in parallel,
///   multiply it by 3 (0x08 * 3 = 0x18 = 3 << 3), and subtract!
pub inline fn addTwistSwar(raw: u64, delta_mask: u64) u64 {
    const sum = raw + delta_mask;
    const overflow = ((sum >> 2) | ((sum >> 1) & sum)) & 0x0808_0808_0808_0808;
    return sum - (overflow * 3);
}

// ============================================================================
// U & D Layer Moves: Single 32-bit Hardware Bit-Rotations (`ROL` / `ROR`)
// ============================================================================

pub inline fn moveU(raw: u64) u64 {
    const lo: u32 = @truncate(raw);
    return (raw & 0xFFFF_FFFF_0000_0000) | std.math.rotl(u32, lo, 8);
}

pub inline fn moveUPrime(raw: u64) u64 {
    const lo: u32 = @truncate(raw);
    return (raw & 0xFFFF_FFFF_0000_0000) | std.math.rotr(u32, lo, 8);
}

pub inline fn moveU2(raw: u64) u64 {
    const lo: u32 = @truncate(raw);
    return (raw & 0xFFFF_FFFF_0000_0000) | std.math.rotl(u32, lo, 16);
}

pub inline fn moveD(raw: u64) u64 {
    const hi: u32 = @intCast(raw >> 32);
    return (raw & 0x0000_0000_FFFF_FFFF) | (@as(u64, std.math.rotl(u32, hi, 8)) << 32);
}

pub inline fn moveDPrime(raw: u64) u64 {
    const hi: u32 = @intCast(raw >> 32);
    return (raw & 0x0000_0000_FFFF_FFFF) | (@as(u64, std.math.rotr(u32, hi, 8)) << 32);
}

pub inline fn moveD2(raw: u64) u64 {
    const hi: u32 = @intCast(raw >> 32);
    return (raw & 0x0000_0000_FFFF_FFFF) | (@as(u64, std.math.rotl(u32, hi, 16)) << 32);
}

// ============================================================================
// R Face Moves (Bytes 0 -> 3 -> 5 -> 4 -> 0)
// ============================================================================

/// Destination twist deltas for R and R':
/// Byte 5 (drb): +2 (0x10), Byte 4 (dfr): +1 (0x08), Byte 3 (ubr): +1 (0x08), Byte 0 (urf): +2 (0x10)
const R_TWIST_MASK: u64 = 0x0000_1008_0800_0010;
const R_KEEP_MASK: u64 = 0xFFFF_0000_00FF_FF00;

pub inline fn moveR(raw: u64) u64 {
    const permuted = (raw & R_KEEP_MASK) |
        ((raw & 0x0000_0000_0000_00FF) << 24) | // 0 (urf) -> 3 (ubr)
        ((raw & 0x0000_0000_FF00_0000) << 16) | // 3 (ubr) -> 5 (drb)
        ((raw & 0x0000_FF00_0000_0000) >> 8) | //  5 (drb) -> 4 (dfr)
        ((raw & 0x0000_00FF_0000_0000) >> 32); //  4 (dfr) -> 0 (urf)
    return addTwistSwar(permuted, R_TWIST_MASK);
}

pub inline fn moveRPrime(raw: u64) u64 {
    const permuted = (raw & R_KEEP_MASK) |
        ((raw & 0x0000_0000_FF00_0000) >> 24) | // 3 (ubr) -> 0 (urf)
        ((raw & 0x0000_FF00_0000_0000) >> 16) | // 5 (drb) -> 3 (ubr)
        ((raw & 0x0000_00FF_0000_0000) << 8) | //  4 (dfr) -> 5 (drb)
        ((raw & 0x0000_0000_0000_00FF) << 32); //  0 (urf) -> 4 (dfr)
    return addTwistSwar(permuted, R_TWIST_MASK);
}

pub inline fn moveR2(raw: u64) u64 {
    // Half-turns have zero twist change: swap 0 <-> 5 (40 bits) and 3 <-> 4 (8 bits)
    return (raw & R_KEEP_MASK) |
        ((raw & 0x0000_0000_0000_00FF) << 40) |
        ((raw & 0x0000_FF00_0000_0000) >> 40) |
        ((raw & 0x0000_0000_FF00_0000) << 8) |
        ((raw & 0x0000_00FF_0000_0000) >> 8);
}

// ============================================================================
// L Face Moves (Bytes 2 -> 1 -> 7 -> 6 -> 2)
// ============================================================================

const L_TWIST_MASK: u64 = 0x1008_0000_0010_0800;
const L_KEEP_MASK: u64 = 0x0000_FFFF_FF00_00FF;

pub inline fn moveL(raw: u64) u64 {
    // Notice 2->1 and 7->6 both shift right by 8 bits simultaneously!
    const permuted = (raw & L_KEEP_MASK) |
        ((raw & 0xFF00_0000_00FF_0000) >> 8) | //  2->1 and 7->6 in parallel!
        ((raw & 0x0000_0000_0000_FF00) << 48) | // 1 (ufl) -> 7 (dlf)
        ((raw & 0x00FF_0000_0000_0000) >> 32); //  6 (dbl) -> 2 (ulb)
    return addTwistSwar(permuted, L_TWIST_MASK);
}

pub inline fn moveLPrime(raw: u64) u64 {
    // Notice 1->2 and 6->7 both shift left by 8 bits simultaneously!
    const permuted = (raw & L_KEEP_MASK) |
        ((raw & 0x00FF_0000_0000_FF00) << 8) | //  1->2 and 6->7 in parallel!
        ((raw & 0xFF00_0000_0000_0000) >> 48) | // 7 (dlf) -> 1 (ufl)
        ((raw & 0x0000_0000_00FF_0000) << 32); //  2 (ulb) -> 6 (dbl)
    return addTwistSwar(permuted, L_TWIST_MASK);
}

pub inline fn moveL2(raw: u64) u64 {
    // Pure SWAR: both pairs (1<->6 and 2<->7) are 40 bits apart!
    return (raw & L_KEEP_MASK) |
        ((raw & 0x0000_0000_00FF_FF00) << 40) |
        ((raw & 0xFFFF_0000_0000_0000) >> 40);
}

// ============================================================================
// F Face Moves (Bytes 1 -> 0 -> 4 -> 7 -> 1)
// ============================================================================

const F_TWIST_MASK: u64 = 0x0800_0010_0000_1008;
const F_KEEP_MASK: u64 = 0x00FF_FF00_FFFF_0000;

pub inline fn moveF(raw: u64) u64 {
    const permuted = (raw & F_KEEP_MASK) |
        ((raw & 0x0000_0000_0000_FF00) >> 8) | //  1 (ufl) -> 0 (urf)
        ((raw & 0x0000_0000_0000_00FF) << 32) | // 0 (urf) -> 4 (dfr)
        ((raw & 0x0000_00FF_0000_0000) << 24) | // 4 (dfr) -> 7 (dlf)
        ((raw & 0xFF00_0000_0000_0000) >> 48); //  7 (dlf) -> 1 (ufl)
    return addTwistSwar(permuted, F_TWIST_MASK);
}

pub inline fn moveFPrime(raw: u64) u64 {
    const permuted = (raw & F_KEEP_MASK) |
        ((raw & 0x0000_0000_0000_00FF) << 8) | //  0 (urf) -> 1 (ufl)
        ((raw & 0x0000_00FF_0000_0000) >> 32) | // 4 (dfr) -> 0 (urf)
        ((raw & 0xFF00_0000_0000_0000) >> 24) | // 7 (dlf) -> 4 (dfr)
        ((raw & 0x0000_0000_0000_FF00) << 48); //  1 (ufl) -> 7 (dlf)
    return addTwistSwar(permuted, F_TWIST_MASK);
}

pub inline fn moveF2(raw: u64) u64 {
    // Swap 0 <-> 7 (56 bits) and 1 <-> 4 (24 bits)
    return (raw & F_KEEP_MASK) |
        ((raw & 0x0000_0000_0000_00FF) << 56) |
        ((raw & 0xFF00_0000_0000_0000) >> 56) |
        ((raw & 0x0000_0000_0000_FF00) << 24) |
        ((raw & 0x0000_00FF_0000_0000) >> 24);
}

// ============================================================================
// B Face Moves (Bytes 3 -> 2 -> 6 -> 5 -> 3)
// ============================================================================

const B_TWIST_MASK: u64 = 0x0010_0800_1008_0000;
const B_KEEP_MASK: u64 = 0xFF00_00FF_0000_FFFF;

pub inline fn moveB(raw: u64) u64 {
    // 3->2 and 6->5 both shift right by 8 bits simultaneously!
    const permuted = (raw & B_KEEP_MASK) |
        ((raw & 0x00FF_0000_FF00_0000) >> 8) | //  3->2 and 6->5 in parallel!
        ((raw & 0x0000_0000_00FF_0000) << 32) | // 2 (ulb) -> 6 (dbl)
        ((raw & 0x0000_FF00_0000_0000) >> 16); //  5 (drb) -> 3 (ubr)
    return addTwistSwar(permuted, B_TWIST_MASK);
}

pub inline fn moveBPrime(raw: u64) u64 {
    // 2->3 and 5->6 both shift left by 8 bits simultaneously!
    const permuted = (raw & B_KEEP_MASK) |
        ((raw & 0x0000_FF00_00FF_0000) << 8) | //  2->3 and 5->6 in parallel!
        ((raw & 0x00FF_0000_0000_0000) >> 32) | // 6 (dbl) -> 2 (ulb)
        ((raw & 0x0000_0000_FF00_0000) << 16); //  3 (ubr) -> 5 (drb)
    return addTwistSwar(permuted, B_TWIST_MASK);
}

pub inline fn moveB2(raw: u64) u64 {
    // Pure SWAR: both pairs (2<->5 and 3<->6) are 24 bits apart!
    return (raw & B_KEEP_MASK) |
        ((raw & 0x0000_0000_FFFF_0000) << 24) |
        ((raw & 0x00FF_FF00_0000_0000) >> 24);
}

/// Dispatch any `Move` using pure SWAR bitwise operations on a raw `u64`.
pub fn apply(raw: u64, move: Move) u64 {
    return switch (move) {
        .U => moveU(raw),
        .U_prime => moveUPrime(raw),
        .U2 => moveU2(raw),
        .D => moveD(raw),
        .D_prime => moveDPrime(raw),
        .D2 => moveD2(raw),
        .R => moveR(raw),
        .R_prime => moveRPrime(raw),
        .R2 => moveR2(raw),
        .L => moveL(raw),
        .L_prime => moveLPrime(raw),
        .L2 => moveL2(raw),
        .F => moveF(raw),
        .F_prime => moveFPrime(raw),
        .F2 => moveF2(raw),
        .B => moveB(raw),
        .B_prime => moveBPrime(raw),
        .B2 => moveB2(raw),
    };
}

/// Fast 64-bit Fibonacci Hash for Meet-in-the-Middle search tables (`2^log2_buckets` size).
pub inline fn fibonacciHash(raw: u64, log2_buckets: u6) usize {
    const golden_ratio_64: u64 = 0x9E37_79B9_7F4A_7C15;
    const shift: u6 = @intCast(@as(u7, 64) - log2_buckets);
    return @intCast((raw *% golden_ratio_64) >> shift);
}
