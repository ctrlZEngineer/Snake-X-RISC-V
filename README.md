# Snake X RISC-V

**Snake X RISC-V** is a Computer Organization & Assembly Language (**CSC-241** Theory & **CSC-241 L** Lab) semester project from **Namal University Mianwali** (Fall 2026). It implements a console Snake game in **pure RV32I RISC-V assembly** for RARS 1.6—optimized with an O(1) circular ring buffer and a 128-byte occupancy grid—benchmarked against an unoptimized RV32IM O(L) baseline, and accompanied by a **separate Arduino/C++ handheld demonstration** on an **ESP32-C3 (RISC-V) Super Mini**.

**Instructors:**
- **Theory (CSC-241):** Dr. Muzamil Ahmed
- **Lab (CSC-241 L):** Shah Haseeb Ahmed Khan

**Authors:**
- Adeel Ahmad Subhani (`NUM-BSCS-2025-02`)
- Atayyib Hassan (`NUM-BSCS-2025-12`)

---

## Key Features
- **16×8 Playable Grid** with 3 level modes: **Wrap** (bitmask wrap-around), **Box** (border walls), and **Maze** (border + interior barriers at `y=2, x=3..6` and `x=11, y=3..5`).
- **3 Speed Modes:** Slow (`250 ms`), Normal (`150 ms`), and Fast (`90 ms`).
- **O(1) Data Structures:**
  - Circular ring buffer indexed with `andi 127` (`RING_MASK`) — zero array shifting.
  - 128-byte occupancy grid (`occ_grid`) indexed via `(y << 4) | x` — zero multiplication.
  - Constant-time self-collision detection and food-overlap checking.
- **Deterministic Benchmarking:** RARS builds seed the PRNG with `42` (`ecall 40`) so food coordinates, scores, and dynamic instruction counts are 100% reproducible.
- **Standalone Hardware Demo:** Separate Arduino/C++ port running on an **ESP32-C3 Super Mini** (32-bit RISC-V MCU) with a `128×64` I2C OLED (8×8 px per grid cell) and a dual-axis analog joystick.

---

## Repository Structure
| Path | Description |
| :--- | :--- |
| `Snake_X_RISCV.asm` | Optimized pure RV32I assembly implementation for RARS 1.6 (16×8 grid, ring buffer, `occ_grid`, input validation, deterministic seed `42`). |
| `Snake_Baseline.asm` | Unoptimized RV32IM O(L) baseline (linear array shift, linear collision/overlap scan, `mul` indexing, `rem` wrap-around, seed `42`). |
| `hardware/Snake_X_RISCV_ESP32C3/Snake_X_RISCV_ESP32C3.ino` | Standalone Arduino/C++ port for the ESP32-C3 Super Mini matching the grid, enum, speed, level, and barrier logic of `Snake_X_RISCV.asm`. |
| `NUM-BSCS-2025-02_AdeelAhmadSubhani_COAL_DesignProjectReport.pdf` | Final IEEE two-column Semester Design Project Report covering CCP analysis (C1–C9), design, RARS 1.6 benchmarks, hardware demonstration, and execution evidence. |

---

## Summary of RARS 1.6 Benchmark Results
Measured in **RARS 1.6** with fixed PRNG seed `42`:

| Workload | Dynamic Instr. (Opt. / Base) | Full Reduction | Kernel Instr. Saved | Kernel L+S Saved |
| :--- | :---: | :---: | :---: | :---: |
| **Small (10 moves, L=4)** | 63,217 / 65,496 | +3.48% | +16.08% | +24.33% |
| **Medium (35 moves, L=4)** | 205,875 / 215,183 | +4.33% | +22.19% | +30.38% |
| **Large (100 moves, L=6)** | 578,012 / 606,574 | +4.71% | +29.04% | +36.09% |

- **Static code size:** 567 basic RV32I instructions (2,268 B) optimized vs. 538 RV32IM instructions (2,152 B) baseline.
- **Peak stack depth:** 52 B (optimized) vs. 56 B (baseline).
- **Display dominance:** `draw_board` accounts for **96.2%–97.2%** of total dynamic instructions.

Full tables, charts, and analytical timing derivations are available in `NUM-BSCS-2025-02_AdeelAhmadSubhani_COAL_DesignProjectReport.pdf`.

---

## Part 1: Running the Assembly Simulator (RARS 1.6)
1. Open **RARS 1.6** (`rars1_6.jar`).
2. Load `Snake_X_RISCV.asm` (or `Snake_Baseline.asm`) via **File → Open**.
3. Assemble (**Run → Assemble** or `F3`).
4. Run (**Run → Go** or `F5`) and interact via the **Run I/O** console:
   - **Menu:** `1` (Start Game), `2` (Select Speed), `3` (Select Level), `4` (Exit)
   - **Gameplay:** `w` (Up), `a` (Left), `s` (Down), `d` (Right), `q` (Quit to Menu)

### Reproducing Dynamic Instruction Benchmarks
1. Open **Tools → Instruction Counter** and **Tools → Instruction Statistics**, then click **Connect to Program**.
2. Assemble and run both `Snake_X_RISCV.asm` and `Snake_Baseline.asm` using the newline-separated input sequences below (one character per line in **Run I/O**):
   - **Small (10 moves, Final Length = 4, Score = 1):**  
     Menu `1`, then `d d d d d d w w w w q`, then `4`
   - **Medium (35 moves, Final Length = 4, Score = 1):**  
     Menu `1`, then `d d d d d d w w w w d d d d s s s s a a a w w w w d d d d s s s s a a q`, then `4`
   - **Large (100 moves, Final Length = 6, Score = 3):**  
     Menu `1`, then `4 × (d d d d d d w w w w d d d d s s s s a a a w w w w)` followed by `q`, then `4`

> **Deterministic Seed Note:** Both `.asm` files call `ecall 40` (`a0 = 0`, `a1 = 42`) inside `init_game` so `ecall 42` yields identical food spawns across runs. This is required to reproduce test cases **T7** (`Food & Growth`), **T10** (`Self-Collision`), and all benchmark counts.

---

## Part 2: Hardware Demonstration (ESP32-C3 Super Mini — Arduino/C++ Port)

> **Scope Note:** The ESP32-C3 prototype runs a separate Arduino/C++ port to demonstrate the handheld hardware concept. All assembly performance benchmarks in the report are measured exclusively in RARS 1.6.

### Bill of Materials
- **ESP32-C3 Super Mini** (RISC-V microcontroller, USB-C powered)
- **SSD1306 128×64 I2C OLED Display** (0.96", 3.3V)
- **KY-023 5-Pin Dual-Axis Joystick Module** (strictly powered at 3.3V so ADC pins stay within range)
- **Female-to-Female Jumper Wires** (direct wiring, no breadboard required)

### Wiring / Pinout Table

| Component | Pin | ESP32-C3 Pin | Notes |
| :--- | :--- | :--- | :--- |
| **SSD1306 OLED** | `VCC` | `3V3` | 3.3V power |
| **SSD1306 OLED** | `GND` | `GND` | Ground |
| **SSD1306 OLED** | `SCK` / `SCL` | `GPIO 6` | Auto-detected by `findOLED()` |
| **SSD1306 OLED** | `SDA` | `GPIO 7` | Auto-detected (`{7,6}` / `{6,7}`, `0x3C` / `0x3D`) |
| **KY-023 Joystick** | `+5V` / `VCC` | `3V3` | **Strictly 3.3V** (do not use 5V on ESP32-C3 ADC) |
| **KY-023 Joystick** | `GND` | `GND` | Ground |
| **KY-023 Joystick** | `VRx` | `GPIO 0` | `ADC1_CH0` |
| **KY-023 Joystick** | `VRy` | `GPIO 1` | `ADC1_CH1` |
| **KY-023 Joystick** | `SW` | `GPIO 3` | Active LOW push button (`INPUT_PULLUP`) |

### Software Setup & Flashing (Arduino IDE)
1. **Install ESP32 Board Support:**  
   In Arduino IDE, open **File → Preferences**, add the Espressif board manager URL, then go to **Tools → Board → Boards Manager** and install **esp32** by Espressif Systems.
2. **Select Board & Port:**  
   Choose **ESP32C3 Dev Module** and select the connected USB-C COM port. (Enable **USB CDC On Boot** if you want Serial Monitor output such as `"OLED NOT FOUND!"`.)
3. **Install Libraries** (**Sketch → Include Library → Manage Libraries**):
   - **Adafruit GFX Library**
   - **Adafruit SSD1306**  
   *(Built-in `Wire.h` is already included.)*
4. **Open & Upload:**  
   Open `hardware/Snake_X_RISCV_ESP32C3/Snake_X_RISCV_ESP32C3.ino` and click **Upload**.

### Hardware Controls
- **Menu Navigation:** Move joystick **Up / Down** to select (`Start Game`, `Speed`, `Level`). Move **Left / Right** or press **SW** to cycle Speed/Level; press **SW** on `Start Game` to launch.
- **Gameplay:** Tilt joystick in any cardinal direction (calibrated thresholds: `LOW_THRESH = 1300`, `HIGH_THRESH = 3200`). 180° reversals are blocked just like in the assembly version.
- **Game Over Screen:** Shows final `Score`, `Len`, and `Lvl`. Press **SW** to return to the menu.

> **Randomness Note:** Unlike RARS 1.6 (which uses deterministic seed `42` for benchmarking), the hardware build calls `randomSeed(analogRead(VRX_PIN) + micros())` for fresh food spawns on every boot.

---

## Known Limitations (Documented in Final Report)
- **T10 final-board display defect:** On self-collision in `Snake_X_RISCV.asm`, `tail_idx` advances before `self_check` exits, causing `draw_board` to display a phantom head `O` at `(0,0)` even though collision detection and final score are accurate.
- **Full-grid edge case:** If `snake_len` reaches `128`, `spawn_food` has no empty cell and loops indefinitely.
- **Stack alignment:** Stack frames (`-4`, `-12`, `-24`, `-28` B) are 4-byte aligned (accepted by RARS) rather than strictly 16-byte aligned per the RISC-V `ilp32` psABI.
