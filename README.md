# Snake X RISC-V — CSC-241 Assignment 3

**Course:** CSC 241 — Computer Organization & Assembly Language (Fall 2026)  
**Instructor:** Dr. Muzamil Ahmed  
**Authors:**
- Adeel Ahmad Subhani (`NUM-BSCS-2025-02`)
- Atayyib Hassan (`NUM-BSCS-2025-12`)

## Simulator
- **RARS 1.6** (RISC-V Assembler and Runtime Simulator, RV32IM)

## Files Included
- `Snake_X_RISCV.asm` — Complete optimized RISC-V assembly implementation (16×8 grid, circular ring buffer with `andi 127`, 128-byte `occ_grid` indexed via `(y << 4) | x`, input validation, 3 speed modes, 3 level modes, deterministic PRNG seed `42` via `ecall 40`).
- `Snake_Baseline.asm` — Unoptimized baseline implementation (Assignment 1 linear array-shift $O(L)$, linear self-collision & food-overlap scan $O(L)$, `mul`-based indexing, `rem`-based wrap-around, deterministic seed `42` via `ecall 40`) used for Task 2 comparison.

## Deterministic Seed Note
Both programs call `ecall 40` (`a0 = 0`, `a1 = 42`) inside `init_game` so random food placement (`ecall 42`) is 100% deterministic across runs. Test cases **T7** (`Food & Growth`) and **T10** (`Self-Collision`) as well as all Task 2 benchmarks rely on this fixed seed (`42`) to reproduce the exact food coordinates, scores, and instruction counts.

## How to Run in RARS 1.6
1. Open **RARS 1.6** (`rars1_6.jar`).
2. Load `Snake_X_RISCV.asm` (or `Snake_Baseline.asm`) via **File → Open**.
3. Assemble the program (**Run → Assemble** or `F3`).
4. Run the program (**Run → Go** or `F5`) and interact via the **Run I/O** console:
   - Menu: `1` (Start Game), `2` (Select Speed), `3` (Select Level), `4` (Exit)
   - Controls during gameplay: `w` (Up), `a` (Left), `s` (Down), `d` (Right), `q` (Quit to Menu)

## Reproducing Task 2 Measurements
To reproduce the exact dynamic instruction counts in RARS 1.6:
1. Open **Tools → Instruction Counter** and **Tools → Instruction Statistics**, click **Connect to Program**.
2. Assemble and run `Snake_X_RISCV.asm` and `Snake_Baseline.asm` using the exact newline-separated input sequences below (one character per line in `Run I/O`):
   - **Small (10 moves, Final Length = 4, Score = 1):**
     Menu `1`, then `d d d d d d w w w w q`, then `4`
   - **Medium (35 moves, Final Length = 4, Score = 1):**
     Menu `1`, then `d d d d d d w w w w d d d d s s s s a a a w w w w d d d d s s s s a a q`, then `4`
   - **Large (100 moves, Final Length = 6, Score = 3):**
     Menu `1`, then `4 × (d d d d d d w w w w d d d d s s s s a a a w w w w)` followed by `q`, then `4`
