# 64-Bit 2x2 Cube: Bit Layout, Color Mapping & SWAR Register Tricks

This document serves as a visual reference for how the entire 2x2 Rubik's Cube fits inside a single `u64` CPU register, how sticker colors project onto the 2D/3D faces, and how **SWAR (SIMD Within A Register)** bit tricks execute face turns without branches or division.

---

## 1. Binary & Hexadecimal Quick Reference

- **Binary (`0b`)**: Each digit is **1 bit** (`0` or `1`). Bits are numbered **right-to-left**, starting at `bit 0` (Least Significant Bit).
- **Hexadecimal (`0x`)**: Each hex digit (`0..9`, `A..F`) equals **4 bits** (a nibble), so **2 hex digits = 1 byte (8 bits)**:

```text
Hex :   0x0     0x1     0x2     0x3     0x7     0x8     0xF     0x10     0xFF
Bin :  0b0000  0b0001  0b0010  0b0011  0b0111  0b1000  0b1111  0b1_0000 0b1111_1111
Dec :    0       1       2       3       7       8       15       16       255
```

### The 4 Core Bitwise Operators
1. **Shift Left (`x << n`) / Shift Right (`x >> n`)**: Slides bits left or right by `n` positions (`n = 8` slides by **1 whole corner byte**).
2. **Bitwise AND (`x & mask`) — Cookie Cutter**: Keeps bits where `mask` has `1`, zeroes bits where `mask` has `0`.
3. **Bitwise OR (`x | y`) — Glue**: Merges non-overlapping bit lanes together.
4. **Rotate Left (`rotl`) / Rotate Right (`rotr`)**: Like shift, except bits pushed off one end wrap around to the opposite end!

---

## 2. Inside 1 Byte: The `Corner` Layout (`packed struct(u8)`)

A 2x2 cube consists purely of **8 corner pieces**. Each corner slot occupies **1 byte (8 bits)**:

```text
Bit index :    7   6   5  |  4   3  |  2   1   0
Field     :  [   _pad    ]|[ twist ]|[    id     ]
Zig type  :       u3      |   u2    |     u3
Value     :    always 0   |  0..2   |    0..7
```

- **`id` (`bits 0..2`, mask `0x07`)**: Which physical piece (`0..7`) is currently in this slot.
- **`twist` (`bits 3..4`, mask `0x18`)**: Orientation relative to the Up/Down reference sticker:
  - `0` (`0b00`, `+0x00`): White/Yellow sticker faces **Up (`U`)** or **Down (`D`)**.
  - `1` (`0b01`, `+0x08`): Rotated **120° clockwise** around the corner vertex.
  - `2` (`0b10`, `+0x10`): Rotated **120° counter-clockwise** (`240°` CW) around the corner vertex.
- **`_pad` (`bits 5..7`, mask `0xE0`)**: Always `000` at rest. During SWAR twist math, `bit 5` acts as temporary carry headroom so 8 corners can add twists simultaneously without overflowing into adjacent bytes!

**Example Byte**: Piece `dlf` (`id = 7 = 0b111`) with `twist = 2` (`0b10`):
```text
Binary : 0b000_10_111  =  0b0001_0111
Hex    : 0x17          (2 * 8 + 7 = 23)
```

---

## 3. Inside 64 Bits: The `Cube2x2` Register (`packed struct(u64)`)

We order the 4 `U`-layer slots clockwise in the **lower 32 bits** (`Bytes 0..3`), and the 4 `D`-layer slots clockwise in the **upper 32 bits** (`Bytes 4..7`):

```text
         |<----------- D Layer (Upper 32 bits) ----------->|<----------- U Layer (Lower 32 bits) ----------->|
Byte   :   Byte 7     Byte 6     Byte 5     Byte 4         |  Byte 3     Byte 2     Byte 1     Byte 0
Bits   :   63..56     55..48     47..40     39..32         |  31..24     23..16     15..8       7..0
Slot   :    dlf        dbl        drb        dfr           |   ubr        ulb        ufl        urf
Solved :    0x07   _   0x06   _   0x05   _   0x04          _   0x03   _   0x02   _   0x01   _   0x00
```

- **Solved Cube `u64` constant**: **`0x0706_0504_0302_0100`**
- **Fast equality (`cube_a == cube_b`)**: Compiles to a single 64-bit `CMP` CPU instruction.

---

## 4. Standard WCA Color Mapping & Unfolded 2D Net

Colors are **not** stored inside the `u64`—they are permanent stickers on each piece `0..7` (WCA orientation: **U=White, D=Yellow, F=Green, B=Blue, R=Red, L=Orange**).

For every corner vertex, we index its 3 face directions `[0, 1, 2]` **clockwise looking from outside the cube**, always starting with `U` or `D` at index `0`:

```text
  id | Home Slot | Slot Directions [0, 1, 2] | Permanent Piece Stickers [0, 1, 2]
 ----+-----------+---------------------------+------------------------------------
   0 |    urf    |        [ U, R, F ]        |       [ White,  Red,    Green  ]
   1 |    ufl    |        [ U, F, L ]        |       [ White,  Green,  Orange ]
   2 |    ulb    |        [ U, L, B ]        |       [ White,  Orange, Blue   ]
   3 |    ubr    |        [ U, B, R ]        |       [ White,  Blue,   Red    ]
   4 |    dfr    |        [ D, F, R ]        |       [ Yellow, Green,  Red    ]
   5 |    drb    |        [ D, R, B ]        |       [ Yellow, Red,    Blue   ]
   6 |    dbl    |        [ D, B, L ]        |       [ Yellow, Blue,   Orange ]
   7 |    dlf    |        [ D, L, F ]        |       [ Yellow, Orange, Green  ]
```

### How `twist` Maps Piece Stickers to Slot Directions
When a corner has `twist = 1` (CW), sticker `0` shifts to direction `1`, sticker `1` shifts to direction `2`, and sticker `2` wraps to direction `0`:

```text
sticker_index = (slot_dir + 3 - corner.twist) % 3
color         = CORNER_COLORS[corner.id][sticker_index]
```

### Unfolded 2D Terminal Net Map (` slot.dir `)
```text
                    +-----------------+
                    | ulb.0    ubr.0  |
                    |      U (W)      |
                    | ufl.0    urf.0  |
  +-----------------+-----------------+-----------------+-----------------+
  | ulb.1    ufl.2  | ufl.1    urf.2  | urf.1    ubr.2  | ubr.1    ulb.2  |
  |      L (O)      |      F (G)      |      R (R)      |      B (B)      |
  | dbl.2    dlf.1  | dlf.2    dfr.1  | dfr.2    drb.1  | drb.2    dbl.1  |
  +-----------------+-----------------+-----------------+-----------------+
                    | dlf.0    dfr.0  |
                    |      D (Y)      |
                    | dbl.0    drb.0  |
                    +-----------------+
```

---

## 5. SWAR & Register Bit Tricks (`src/swar.zig`)

**SWAR** (*SIMD Within A Register*) treats a single 64-bit integer as **8 parallel 8-bit lanes**, manipulating multiple corners at once with zero `if` branches or loops.

### Trick 1: Single-Instruction `U` and `D` Turns via 32-Bit Hardware Rotate (`ROL` / `ROR`)
Because `urf, ufl, ulb, ubr` occupy Bytes `0, 1, 2, 3` in clockwise order and `U` turns never change corner twist:
- `U` (90° CW) moves `Byte 0 -> Byte 1 -> Byte 2 -> Byte 3 -> Byte 0`.
- That is a single 32-bit **Rotate Left by 8 bits** (`std.math.rotl(u32, lo, 8)`):

```text
Before U :  0x0706_0504 _ 03_02_01_00
                          ^^ ^^ ^^ ^^
                          rotl(u32, 8)
                          vv vv vv vv
After  U :  0x0706_0504 _ 02_01_00_03
```
- **`U`**  = `rotl(lo, 8)`
- **`U2`** = `rotl(lo, 16)`
- **`U'`** = `rotr(lo, 8)`
- **`D`, `D2`, `D'`** = exact same 32-bit `rotl`/`rotr` on the upper 32 bits (`raw >> 32`)!

---

### Trick 2: Multi-Corner Parallel Shifts on Half-Turns (`L2` & `B2`)
Half-turns (`180°`) have **zero twist change** (`+1 + +2 = +3 ≡ 0 mod 3`), so they only swap two pairs of bytes.

Look at the byte distances for **`L2`** (swaps `ufl <-> dbl` and `ulb <-> dlf`):
- `ufl` (`Byte 1`) ↔ `dbl` (`Byte 6`): distance = `(6 - 1) * 8` = **40 bits**
- `ulb` (`Byte 2`) ↔ `dlf` (`Byte 7`): distance = `(7 - 2) * 8` = **40 bits**

Because **both** pairs sit adjacent and share the exact same 40-bit distance, **one shift moves two corners simultaneously**:

```text
raw             :  [Byte7:dlf][Byte6:dbl] [05][04][03] [Byte2:ulb][Byte1:ufl] [00]
                        |          |                        ^          ^
                        +----------+------- ( >> 40 ) ------+----------+
                        v          v                        |          |
                        +------------------ ( << 40 ) ------+----------+
```

```zig
pub inline fn moveL2(raw: u64) u64 {
    return (raw & 0x0000_FFFF_FF00_00FF) |
        ((raw & 0x0000_0000_00FF_FF00) << 40) | // moves ufl->dbl AND ulb->dlf at once!
        ((raw & 0xFFFF_0000_0000_0000) >> 40);  // moves dbl->ufl AND dlf->ulb at once!
}
```
*(Similarly, in **`B2`**, `Bytes 2,3` and `Bytes 5,6` are both **24 bits** apart, swapping 4 corners in two shifts!)*

---

### Trick 3: 8-Way Parallel Modulo-3 Twist Addition (Zero `% 3` Division, Zero Branches!)
Side quarter-turns (`R, R', L, L', F, F', B, B'`) add `+1` (`1 << 3 = 0x08`) to two corners and `+2` (`2 << 3 = 0x10`) to two corners, wrapping modulo 3 (`0, 1, 2`).

Normally, `% 3` requires extracting each corner individually and dividing by 3. Instead, we exploit **`bit 5`** (from `_pad`) as a carry bit across all 8 bytes at once!

1. Add a 64-bit `delta_mask` (containing `0x08` or `0x10` in the 4 moved bytes) directly to `raw`:
   `const sum = raw + delta_mask;`
   - Because `bits 0..2` of `delta_mask` are `000`, `id` is completely untouched.
   - In each byte, `bits 5..3` (`b5 b4 b3`) now hold `twist + delta`, which can only be `0..4`:

```text
  twist + delta | Binary (b5 b4 b3) | Needs `- 3` wrap? | Notice when >= 3:
 ---------------+-------------------+-------------------+------------------------------
        0       |       0  0  0     |        No         | b5=0, (b4 & b3)=0  --> 0
        1       |       0  0  1     |        No         | b5=0, (b4 & b3)=0  --> 0
        2       |       0  1  0     |        No         | b5=0, (b4 & b3)=0  --> 0
        3       |       0  1  1     |   Yes (3 -> 0)    | b5=0, (b4 & b3)=1  --> 1 !
        4       |       1  0  0     |   Yes (4 -> 1)    | b5=1, (b4 & b3)=0  --> 1 !
```

2. Look at that boolean formula: a lane is `>= 3` if and only if **`b5 | (b4 & b3)` is `1`**!
   We align `b5` (via `sum >> 2`) and `b4` (via `sum >> 1`) onto `bit 3` (`0x08`), mask all 8 bytes at `bit 3` (`0x0808_0808_0808_0808`), multiply that flag by `3` (`0x08 * 3 = 0x18 = 3 << 3`), and subtract:

```zig
pub inline fn addTwistSwar(raw: u64, delta_mask: u64) u64 {
    const sum = raw + delta_mask;
    const overflow = ((sum >> 2) | ((sum >> 1) & sum)) & 0x0808_0808_0808_0808;
    return sum - (overflow * 3);
}
```
All 4 twisted corners wrap modulo 3 **simultaneously in ~6 CPU instructions**, leaving `_pad` clean (`000`) so `cube_a == cube_b` remains valid!

---

### Trick 4: Why `R` and `R'` Share the Exact Same Twist Mask!
In `src/swar.zig`, notice `moveR` and `moveRPrime` permute bytes in opposite directions, yet pass the **exact same `R_TWIST_MASK` (`0x0000_1008_0800_0010`)** after permuting!

Why? Look at where the `R` face sits (`dir 1` vs `dir 2`) in the 4 `R`-layer slots:
- `urf`: `[U, R, F]` (`R` is `dir 1`)
- `ubr`: `[U, B, R]` (`R` is `dir 2`)
- `drb`: `[D, R, B]` (`R` is `dir 1`)
- `dfr`: `[D, F, R]` (`R` is `dir 2`)

Whether you turn `R` clockwise **or** `R'` counter-clockwise, slots alternate `1 <-> 2`:
- Any piece landing in `ubr` or `dfr` (`dir 2`) came from a `dir 1` slot → delta is `2 - 1 = +1` (`0x08`).
- Any piece landing in `urf` or `drb` (`dir 1`) came from a `dir 2` slot → delta is `1 - 2 ≡ +2 (mod 3)` (`0x10`).

The exact same symmetry holds for `L/L'`, `F/F'`, and `B/B'`.

---

### Trick 5: 2-Instruction `u64` Fibonacci Hashing (for Meet-in-the-Middle Search)
When our bidirectional search stores visited `u64` cube states in a hash table of size $2^k$, multiplying by $2^{64} / \varphi$ (`0x9E37_79B9_7F4A_7C15`, the golden ratio constant) scatters single-bit differences evenly across the upper bits:

```zig
const bucket_index = (raw *% 0x9E37_79B9_7F4A_7C15) >> (64 - k);
```

---

## 6. Meet-in-the-Middle Search & `O(1)` Generation Hash Table (`src/solver.zig`)

### Anchoring `dbl` Across All 24 3D Cube Orientations
Because a 2x2 has no center pieces, rotating a solved cube in 3D space produces **24 distinct `u64` numbers** that are all physically solved.

1. At **compile time (`comptime`)**, we run a 24-state BFS using whole-cube rotations (`x = R L'`, `y = U D'`, `z = F B'`) to build `SOLVED_BY_DBL: [24]Cube2x2`, indexed by `dbl.id * 3 + dbl.twist`.
2. Given any scrambled cube (even one scrambled with `L`, `D`, and `B`), we read its `dbl` byte, look up the matching solved orientation `goal = SOLVED_BY_DBL[dbl_index]`, and search using **only `<U, R, F>`** (`9` moves; `6` branches after skipping consecutive turns on the same face).
3. Since `U`, `R`, and `F` never touch `dbl`, the search space drops 24x (from `88,179,840` to **`3,674,160`** states) and `cube_a == cube_b` matches uniquely!

### Why Meet-in-the-Middle Crushes One-Way Search
God's Number for a 2x2 is **11 moves**. Instead of growing one tree to depth 11 ($6^{11} \approx 362\text{M}$ branches), we alternate growing **two flat array frontiers** until a `u64` state generated on one side hits the opposite side's hash table:

```text
  Scrambled (`start_raw`)                               Target Solved (`goal_raw`)
           |                                                        |
         (d=1)   9 states                                9 states (d=1)
          / \                                                      / \
       (d=2)     54 states                              54 states   (d=2)
        ...                                                        ...
     (d<=6)  <= 62,360 states  ---> [ COLLISION! ] <---  <= 12,224 states (d<=5)
                                   `next_raw == key`
```

When `fwd` and `bwd` collide at `meeting_point`:
- Walk `fwd` parent indices back to `start_raw` and **reverse** the moves (`start -> meeting`).
- Walk `bwd` parent indices back to `goal_raw` and **invert** each move (`m.inverse()` gives `meeting -> goal` directly!).

### Bonus Low-Level Trick: `O(1)` Hash Table Reset via Struct Padding (`gen: u32`)
In our open-addressing hash table (`StateTable.Entry`), storing `{ key: u64, node_idx: u32 }` takes 12 bytes, which the CPU automatically pads to **16 bytes** for 8-byte `u64` alignment.

By placing a `gen: u32` counter inside those **4 free padding bytes**:
- An entry is valid for the current solve if and only if `entry.gen == current_gen`.
- Resetting a 4 MB hash table between solves is just `current_gen +%= 1` (**1 CPU instruction instead of zeroing 4 MB of RAM!**).

---

## 7. Scaling to 3x3 in 128 Bits (`src/cube3x3.zig` & `src/solver3x3.zig`)

### Two 64-Bit Registers = One Complete 3x3 Cube (`packed struct(u128)`)
A 3x3 cube has **6 fixed centers**, **8 corners**, and **12 edges**:
1. **Lower 64 bits (`corners: Cube2x2`)**: **100% identical** to the 2x2 engine!
2. **Upper 64 bits (`edges: Edges64`)**: Packs 12 edges × 5 bits = **60 bits** + 4 zero-pad bits:

```text
1 Edge (`u5`)   :  [ bit 4: flip (u1) ] [ bits 3..0: id (u4, 0..11) ]

Edges64 (`u64`) :
  Bits 63..60 : _pad (0000)
  Bits 59..40 : E-Slice  [ br(11) | bl(10) | fl(9)  | fr(8)  ]  <-- u20 (all have id >= 8!)
  Bits 39..20 : D-Layer  [ df(7)  | dl(6)  | db(5)  | dr(4)  ]  <-- u20 clockwise
  Bits 19..0  : U-Layer  [ ub(3)  | ul(2)  | uf(1)  | ur(0)  ]  <-- u20 clockwise
```

### Two New Edge Register Tricks
1. **Arbitrary Bit-Width `u20` Rotates (`U` & `D` layers)**:
   Because Zig natively supports `u20`, rotating all 4 `U`-layer edges (`4 * 5 = 20 bits`) is a single `std.math.rotl(u20, @truncate(raw), 5)`!
2. **Parallel `XOR` (`^`) Edge Flips (`F` & `B` quarter-turns)**:
   Under standard `U/D` + `F/B` edge reference rules, `U, D, R, L` and all half-turns (`F2, B2`) flip **zero** edges! Only `F, F', B, B'` flip their 4 edges—and since edge flip is modulo 2 (`0 <-> 1`), flipping 4 edges simultaneously is a **single 64-bit `XOR` instruction** (`permuted ^ F_FLIP_MASK`) with zero carry bits needed.

### Kociemba's Two-Phase IDA* Algorithm (`src/solver3x3.zig`)
A 3x3 has $4.32 \times 10^{19}$ states (God's Number = 20), which is far too large for plain BFS. Instead, Kociemba splits the search at the subgroup $G_1 = \langle U, D, R2, L2, F2, B2 \rangle$:

```text
  Scrambled 3x3 (4.32 * 10^19 states)
       |
       |  PHASE 1 IDA* (all 18 moves, max depth 12)
       |  Coordinates: twist (2,187) x flip (2,048) x E-slice (495)
       v
  Subgroup G1: twist == 0, flip == 0, E-slice edges in middle layer!
       |
       |  PHASE 2 IDA* (only 10 moves: U, U', U2, D, D', D2, R2, L2, F2, B2)
       |  Coordinates: corner_perm (40,320) x ud_edge_perm (40,320) x slice_perm (24)
       v
  Solved 3x3 (`corners == 0x0706_0504_0302_0100`, `edges == solved`)
```
