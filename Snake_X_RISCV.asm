# ============================================================================
# File: snake_x_riscv.asm
# Project: Snake X RISC-V (CSC-241 Assignment 3 - Task 1)
# Authors: Adeel Ahmad Subhani (NUM-BSCS-2025-02), Atayyib Hassan (NUM-BSCS-2025-12)
# Simulator: RARS 1.6 (RV32I)
#
# Design Alignment with Assignment 1 & Assignment 2:
#   - 16x8 logical grid (128 cells), matching Assignment 1 Section 7.
#   - Two byte arrays snake_x[128], snake_y[128] managed as an O(1) circular
#     ring buffer using bitmask `andi 127` (RING_MASK), adopted from Assignment 2.
#   - 128-byte occupancy lookup grid `occ_grid` indexed via `(y << 4) | x`
#     (`slli` + `or`, zero multiply instructions) for O(1) self-collision checks.
#   - Direction enum: 0 = UP, 1 = RIGHT, 2 = DOWN, 3 = LEFT (Assignment 1 Sec. 7).
#   - Menu + Speed + Level modes (1 = No Boundary wrap-around, 2 = Box Walls,
#     3 = Maze Barriers) + full 16x8 ASCII board rendering in RARS Run I/O.
#   - Uses standard RARS ecalls (4, 5, 1, 11, 12, 32, 42) so no separate MMIO
#     window setup is required; documented as RARS simulation adaptation of A1's
#     ESP32-C3 hardware ADC/I2C target.
# ============================================================================

.eqv GRID_W,      16          # 16 columns (matches 128x64 OLED / 8px cell)
.eqv GRID_H,      8           # 8 rows
.eqv MAX_CELLS,   128         # 16 * 8 = 128 cells
.eqv RING_MASK,   127         # Power-of-two mask (2^7 - 1) for O(1) wrap

.eqv DIR_UP,      0           # Direction enum matching Assignment 1 Sec. 7
.eqv DIR_RIGHT,   1
.eqv DIR_DOWN,    2
.eqv DIR_LEFT,    3

.data
.align 2
snake_x:        .space 128    # Circular ring buffer of X coordinates (0..15)
.align 2
snake_y:        .space 128    # Circular ring buffer of Y coordinates (0..7)
.align 2
occ_grid:       .space 128    # O(1) occupancy map indexed by (y << 4) | x
.align 2
board_buf:      .space 128    # 16x8 ASCII render buffer ('#', 'O', 'o', '*', ' ')

.align 2
head_idx:       .word 2       # Ring-buffer index of snake head
tail_idx:       .word 0       # Ring-buffer index of snake tail
snake_len:      .word 3       # Current number of body segments (1..128)
curr_dir:       .word 1       # Current direction (default DIR_RIGHT = 1)
score:          .word 0       # Player score (+1 per food item eaten)
food_x:         .word 10      # Food X coordinate (0..15)
food_y:         .word 4       # Food Y coordinate (0..7)
level:          .word 1       # 1 = No Boundary (wrap), 2 = Box, 3 = Maze
delay_ms:       .word 150     # Frame delay in ms for ecall 32

menu_msg:       .asciz "\n===== SNAKE X RISC-V (16x8) =====\n1. Start Game\n2. Select Speed\n3. Select Level\n4. Exit\nChoice: "
speed_msg:      .asciz "\n1. Slow (250 ms)\n2. Normal (150 ms)\n3. Fast (90 ms)\nChoice: "
level_msg:      .asciz "\n1. No Boundary (Wrap-around)\n2. Box Walls\n3. Maze Barriers\nChoice: "
prompt_msg:     .asciz "Move (w/a/s/d, q=quit): "
err_choice_msg: .asciz "Invalid choice! Try again.\n"
err_key_msg:    .asciz "Invalid key! Enter w, a, s, d, or q.\n"
err_rev_msg:    .asciz "Reverse 180-deg turn ignored.\n"
food_msg:       .asciz "Food eaten! +1 Score.\n"
stat_score:     .asciz "\nScore: "
stat_len:       .asciz " | Length: "
stat_level:     .asciz " | Level: "
legend_msg:     .asciz "\nHead=O  Body=o  Food=*  Wall=#\n"
quit_msg:       .asciz "\nGame ended by user.\n"
over_msg:       .asciz "\nGAME OVER | Final Score: "
nl_str:         .asciz "\n"

.text
.globl main

# ----------------------------------------------------------------------------
# main: Entry point; preserves ra and s0-s1 across menu & game loop
# ----------------------------------------------------------------------------
main:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0, 8(sp)
    sw   s1, 4(sp)

menu_loop:
    li   a7, 4
    la   a0, menu_msg
    ecall

    li   a7, 5                  # Read integer menu choice
    ecall

    li   t0, 1
    beq  a0, t0, run_session
    li   t0, 2
    beq  a0, t0, select_speed
    li   t0, 3
    beq  a0, t0, select_level
    li   t0, 4
    beq  a0, t0, program_exit

    li   a7, 4
    la   a0, err_choice_msg
    ecall
    j    menu_loop

# ----------------------------------------------------------------------------
# select_speed: Sets delay_ms (250, 150, or 90 ms) with input validation
# ----------------------------------------------------------------------------
select_speed:
    li   a7, 4
    la   a0, speed_msg
    ecall

    li   a7, 5
    ecall

    li   t0, 1
    beq  a0, t0, set_spd_250
    li   t0, 2
    beq  a0, t0, set_spd_150
    li   t0, 3
    beq  a0, t0, set_spd_90

    li   a7, 4
    la   a0, err_choice_msg
    ecall
    j    menu_loop

set_spd_250:
    li   t0, 250
    la   t1, delay_ms
    sw   t0, 0(t1)
    j    menu_loop

set_spd_150:
    li   t0, 150
    la   t1, delay_ms
    sw   t0, 0(t1)
    j    menu_loop

set_spd_90:
    li   t0, 90
    la   t1, delay_ms
    sw   t0, 0(t1)
    j    menu_loop

# ----------------------------------------------------------------------------
# select_level: Validates level in [1..3] and stores into `level`
# ----------------------------------------------------------------------------
select_level:
    li   a7, 4
    la   a0, level_msg
    ecall

    li   a7, 5
    ecall

    li   t0, 1
    blt  a0, t0, bad_level
    li   t0, 3
    bgt  a0, t0, bad_level

    la   t1, level
    sw   a0, 0(t1)
    j    menu_loop

bad_level:
    li   a7, 4
    la   a0, err_choice_msg
    ecall
    j    menu_loop

# ----------------------------------------------------------------------------
# run_session: Initializes game state and executes main frame loop
# ----------------------------------------------------------------------------
run_session:
    jal  ra, init_game

game_loop:
    jal  ra, draw_board

    li   a7, 4
    la   a0, prompt_msg
    ecall

    li   a7, 12                 # Read single character key in RARS Run I/O
    ecall

    jal  ra, validate_input
    bltz a0, game_loop          # Negative = invalid key or 180-deg reverse
    beqz a0, session_quit       # 0 = user pressed 'q'

    addi a0, a0, -1             # Convert 1..4 back to DIR enum 0..3
    la   t0, curr_dir
    sw   a0, 0(t0)

    jal  ra, step_frame         # Advances snake, checks barriers/self/food
    bnez a0, session_over       # Non-zero return indicates collision

    lw   a0, delay_ms
    li   a7, 32                 # Frame timing delay (ecall 32)
    ecall
    j    game_loop

session_quit:
    li   a7, 4
    la   a0, quit_msg
    ecall
    j    menu_loop

session_over:
    jal  ra, draw_board
    li   a7, 4
    la   a0, over_msg
    ecall
    li   a7, 1
    lw   a0, score
    ecall
    li   a7, 4
    la   a0, nl_str
    ecall
    j    menu_loop

program_exit:
    lw   ra, 12(sp)
    lw   s0, 8(sp)
    lw   s1, 4(sp)
    addi sp, sp, 16
    li   a7, 10
    ecall

# ----------------------------------------------------------------------------
# init_game: Clears occ_grid, places 3 initial segments at (3,4),(4,4),(5,4),
#            and spawns initial food on an unoccupied, non-barrier cell.
# ----------------------------------------------------------------------------
init_game:
    addi sp, sp, -4
    sw   ra, 0(sp)

    # Seed RARS PRNG stream 0 deterministically for reproducible testing
    li   a0, 0
    li   a1, 42
    li   a7, 40
    ecall

    la   t0, occ_grid
    li   t1, 0
    li   t2, MAX_CELLS
init_zero_loop:
    bge  t1, t2, init_segments
    add  t3, t0, t1
    sb   zero, 0(t3)
    addi t1, t1, 1
    j    init_zero_loop

init_segments:
    la   t4, snake_x
    la   t5, snake_y

    # Tail segment [0] at (3, 4)
    li   t0, 3
    li   t1, 4
    sb   t0, 0(t4)
    sb   t1, 0(t5)
    mv   a0, t0
    mv   a1, t1
    jal  ra, cell_index
    la   t2, occ_grid
    add  t2, t2, a0
    li   t3, 1
    sb   t3, 0(t2)

    # Middle segment [1] at (4, 4)
    li   t0, 4
    li   t1, 4
    sb   t0, 1(t4)
    sb   t1, 1(t5)
    mv   a0, t0
    mv   a1, t1
    jal  ra, cell_index
    la   t2, occ_grid
    add  t2, t2, a0
    li   t3, 1
    sb   t3, 0(t2)

    # Head segment [2] at (5, 4)
    li   t0, 5
    li   t1, 4
    sb   t0, 2(t4)
    sb   t1, 2(t5)
    mv   a0, t0
    mv   a1, t1
    jal  ra, cell_index
    la   t2, occ_grid
    add  t2, t2, a0
    li   t3, 1
    sb   t3, 0(t2)

    li   t0, 0
    la   t1, tail_idx
    sw   t0, 0(t1)
    li   t0, 2
    la   t1, head_idx
    sw   t0, 0(t1)
    li   t0, 3
    la   t1, snake_len
    sw   t0, 0(t1)
    li   t0, DIR_RIGHT
    la   t1, curr_dir
    sw   t0, 0(t1)
    li   t0, 0
    la   t1, score
    sw   t0, 0(t1)

    jal  ra, spawn_food

    lw   ra, 0(sp)
    addi sp, sp, 4
    ret

# ----------------------------------------------------------------------------
# cell_index: Leaf routine computing flat 16x8 index `(y << 4) | x` in O(1)
# Arguments: a0 = x (0..15), a1 = y (0..7) | Return: a0 = 0..127
# ----------------------------------------------------------------------------
cell_index:
    slli t0, a1, 4              # Multiply y by 16 using shift left logical
    or   a0, t0, a0             # Combine row offset and column x via bitwise OR
    ret

# ----------------------------------------------------------------------------
# validate_input: Validates 'w','a','s','d','q' and rejects 180-deg reversals
# Argument: a0 = ASCII key | Return: 0 = quit, 1..4 = (DIR + 1), -1 = invalid
# ----------------------------------------------------------------------------
validate_input:
    addi sp, sp, -4
    sw   ra, 0(sp)

    li   t0, 'q'
    beq  a0, t0, val_quit
    li   t0, 'w'
    beq  a0, t0, val_up
    li   t0, 'd'
    beq  a0, t0, val_right
    li   t0, 's'
    beq  a0, t0, val_down
    li   t0, 'a'
    beq  a0, t0, val_left

    li   a7, 4
    la   a0, err_key_msg
    ecall
    li   a0, -1
    j    val_exit

val_up:
    li   t1, DIR_UP
    j    check_reverse
val_right:
    li   t1, DIR_RIGHT
    j    check_reverse
val_down:
    li   t1, DIR_DOWN
    j    check_reverse
val_left:
    li   t1, DIR_LEFT

check_reverse:
    lw   t2, snake_len
    li   t3, 1
    ble  t2, t3, val_accept

    # Opposite directions in enum (0=UP,1=RIGHT,2=DOWN,3=LEFT) differ by +/-2
    lw   t4, curr_dir
    sub  t5, t1, t4
    li   t6, 2
    beq  t5, t6, val_reverse
    li   t6, -2
    beq  t5, t6, val_reverse

val_accept:
    addi a0, t1, 1
    j    val_exit

val_reverse:
    li   a7, 4
    la   a0, err_rev_msg
    ecall
    li   a0, -1
    j    val_exit

val_quit:
    li   a0, 0

val_exit:
    lw   ra, 0(sp)
    addi sp, sp, 4
    ret

# ----------------------------------------------------------------------------
# is_barrier: Checks wall/maze barriers for (x=a0, y=a1) according to `level`
#   Level 1: No barriers (wrap-around handles edges)
#   Level 2: Outer 16x8 border walls
#   Level 3: Outer border + two internal barriers on 16x8 grid
# Return: a0 = 1 if blocked, 0 if open
# ----------------------------------------------------------------------------
is_barrier:
    lw   t0, level
    li   t1, 1
    beq  t0, t1, cell_open

    # Outer border check for Level 2 and Level 3
    beqz a0, cell_blocked
    li   t1, 15                 # GRID_W - 1
    beq  a0, t1, cell_blocked
    beqz a1, cell_blocked
    li   t1, 7                  # GRID_H - 1
    beq  a1, t1, cell_blocked

    li   t1, 2
    beq  t0, t1, cell_open      # Level 2 has only outer border walls

    # Level 3 internal barrier 1: horizontal wall at y = 2, x = 3..6
    li   t1, 2
    bne  a1, t1, chk_inner_2
    li   t1, 3
    blt  a0, t1, chk_inner_2
    li   t1, 6
    ble  a0, t1, cell_blocked

chk_inner_2:
    # Level 3 internal barrier 2: vertical wall at x = 11, y = 3..5
    li   t1, 11
    bne  a0, t1, cell_open
    li   t1, 3
    blt  a1, t1, cell_open
    li   t1, 5
    ble  a1, t1, cell_blocked

cell_open:
    li   a0, 0
    ret

cell_blocked:
    li   a0, 1
    ret

# ----------------------------------------------------------------------------
# step_frame: Computes next head cell, handles Level 1 wrap-around vs Level 2/3
#             boundaries, checks O(1) occ_grid self-collision, updates ring
#             buffer in O(1), and grows snake or pops tail.
# Return: a0 = 0 if alive, 1 if collision (Game Over)
# ----------------------------------------------------------------------------
step_frame:
    addi sp, sp, -24
    sw   ra, 20(sp)
    sw   s0, 16(sp)             # next_x
    sw   s1, 12(sp)             # next_y
    sw   s2, 8(sp)              # ate_food flag (1 = ate, 0 = normal step)

    lw   t0, head_idx
    la   t1, snake_x
    la   t2, snake_y
    add  t1, t1, t0
    add  t2, t2, t0
    lbu  s0, 0(t1)              # Current head X
    lbu  s1, 0(t2)              # Current head Y

    lw   t3, curr_dir
    li   t4, DIR_UP
    beq  t3, t4, move_up
    li   t4, DIR_RIGHT
    beq  t3, t4, move_right
    li   t4, DIR_DOWN
    beq  t3, t4, move_down
    addi s0, s0, -1             # DIR_LEFT: x - 1
    j    edge_check

move_up:
    addi s1, s1, -1             # DIR_UP: y - 1
    j    edge_check

move_right:
    addi s0, s0, 1              # DIR_RIGHT: x + 1
    j    edge_check

move_down:
    addi s1, s1, 1              # DIR_DOWN: y + 1

edge_check:
    lw   t0, level
    li   t1, 1
    beq  t0, t1, wrap_edges     # Level 1 wraps edges via bitmask (0..15, 0..7)

    # Levels 2 & 3: stepping outside 16x8 ends the game
    bltz s0, step_dead
    li   t0, GRID_W
    bge  s0, t0, step_dead
    bltz s1, step_dead
    li   t0, GRID_H
    bge  s1, t0, step_dead
    j    barrier_check

wrap_edges:
    andi s0, s0, 15             # Fast power-of-two wrap for 16 columns (-1 -> 15, 16 -> 0)
    andi s1, s1, 7              # Fast power-of-two wrap for 8 rows (-1 -> 7, 8 -> 0)

barrier_check:
    mv   a0, s0
    mv   a1, s1
    jal  ra, is_barrier
    bnez a0, step_dead

    # Determine whether next cell holds food
    li   s2, 0
    lw   t0, food_x
    bne  s0, t0, tail_update
    lw   t0, food_y
    bne  s1, t0, tail_update
    li   s2, 1

tail_update:
    # If food was NOT eaten, free current tail cell in occ_grid BEFORE checking
    # self-collision so moving into the vacating tail cell is legal.
    bnez s2, self_check

    la   t0, tail_idx
    lw   t1, 0(t0)
    la   t2, snake_x
    la   t3, snake_y
    add  t2, t2, t1
    add  t3, t3, t1
    lbu  a0, 0(t2)
    lbu  a1, 0(t3)
    jal  ra, cell_index

    la   t4, occ_grid
    add  t4, t4, a0
    sb   zero, 0(t4)            # Clear old tail occupancy in O(1)

    la   t0, tail_idx
    lw   t1, 0(t0)
    addi t1, t1, 1
    andi t1, t1, RING_MASK      # Advance tail pointer modulo 128
    sw   t1, 0(t0)

self_check:
    # O(1) self-collision check using occ_grid[(next_y << 4) | next_x]
    mv   a0, s0
    mv   a1, s1
    jal  ra, cell_index
    la   t0, occ_grid
    add  t0, t0, a0
    lbu  t1, 0(t0)
    bnez t1, step_dead          # Occupied cell -> self-collision

    li   t1, 1
    sb   t1, 0(t0)              # Mark new head cell occupied in O(1)

    # Push new head into circular ring buffer in O(1)
    la   t0, head_idx
    lw   t1, 0(t0)
    addi t1, t1, 1
    andi t1, t1, RING_MASK      # Wrap index modulo 128 via bitmask
    sw   t1, 0(t0)

    la   t2, snake_x
    la   t3, snake_y
    add  t2, t2, t1
    add  t3, t3, t1
    sb   s0, 0(t2)
    sb   s1, 0(t3)

    beqz s2, step_alive

    # Food eaten: increment score, grow snake_len (up to 128), spawn new food
    la   t0, score
    lw   t1, 0(t0)
    addi t1, t1, 1
    sw   t1, 0(t0)

    la   t0, snake_len
    lw   t1, 0(t0)
    li   t2, MAX_CELLS
    bge  t1, t2, skip_grow
    addi t1, t1, 1
    sw   t1, 0(t0)

skip_grow:
    li   a7, 4
    la   a0, food_msg
    ecall
    jal  ra, spawn_food

step_alive:
    li   a0, 0
    j    step_exit

step_dead:
    li   a0, 1

step_exit:
    lw   ra, 20(sp)
    lw   s0, 16(sp)
    lw   s1, 12(sp)
    lw   s2, 8(sp)
    addi sp, sp, 24
    ret

# ----------------------------------------------------------------------------
# spawn_food: Generates random (x in 0..15, y in 0..7) via ecall 42 until an
#             unoccupied, non-barrier cell is found.
# ----------------------------------------------------------------------------
spawn_food:
    addi sp, sp, -12
    sw   ra, 8(sp)
    sw   s0, 4(sp)
    sw   s1, 0(sp)

food_retry:
    li   a0, 0
    li   a1, GRID_W
    li   a7, 42                 # Uniform random int in [0, 16)
    ecall
    mv   s0, a0

    li   a0, 0
    li   a1, GRID_H
    li   a7, 42                 # Uniform random int in [0, 8)
    ecall
    mv   s1, a0

    mv   a0, s0
    mv   a1, s1
    jal  ra, is_barrier
    bnez a0, food_retry

    mv   a0, s0
    mv   a1, s1
    jal  ra, cell_index
    la   t0, occ_grid
    add  t0, t0, a0
    lbu  t1, 0(t0)
    bnez t1, food_retry         # Reject cells currently occupied by snake

    la   t0, food_x
    sw   s0, 0(t0)
    la   t0, food_y
    sw   s1, 0(t0)

    lw   ra, 8(sp)
    lw   s0, 4(sp)
    lw   s1, 0(sp)
    addi sp, sp, 12
    ret

# ----------------------------------------------------------------------------
# draw_board: Builds 16x8 ASCII grid in board_buf and prints HUD + board
# ----------------------------------------------------------------------------
draw_board:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0, 8(sp)
    sw   s1, 4(sp)

    # Fill board_buf with spaces (' ') or barrier walls ('#')
    li   s1, 0                  # y = 0..7
fill_y:
    li   t0, GRID_H
    bge  s1, t0, place_food
    li   s0, 0                  # x = 0..15

fill_x:
    li   t0, GRID_W
    bge  s0, t0, next_fill_y

    mv   a0, s0
    mv   a1, s1
    jal  ra, is_barrier
    li   t2, 32                 # ' '
    beqz a0, store_bg
    li   t2, 35                 # '#'

store_bg:
    mv   a0, s0
    mv   a1, s1
    jal  ra, cell_index
    la   t3, board_buf
    add  t3, t3, a0
    sb   t2, 0(t3)

    addi s0, s0, 1
    j    fill_x

next_fill_y:
    addi s1, s1, 1
    j    fill_y

place_food:
    lw   a0, food_x
    lw   a1, food_y
    jal  ra, cell_index
    la   t0, board_buf
    add  t0, t0, a0
    li   t1, 42                 # '*'
    sb   t1, 0(t0)

place_snake:
    # Walk ring buffer from tail_idx for snake_len segments
    lw   s0, tail_idx
    lw   s1, snake_len
    li   t4, 0                  # segment counter 0 .. snake_len - 1

draw_seg_loop:
    bge  t4, s1, print_hud
    la   t0, snake_x
    la   t1, snake_y
    add  t0, t0, s0
    add  t1, t1, s0
    lbu  a0, 0(t0)
    lbu  a1, 0(t1)
    jal  ra, cell_index

    la   t2, board_buf
    add  t2, t2, a0
    addi t5, s1, -1
    beq  t4, t5, draw_head_char
    li   t3, 111                # 'o' body
    sb   t3, 0(t2)
    j    adv_seg

draw_head_char:
    li   t3, 79                 # 'O' head
    sb   t3, 0(t2)

adv_seg:
    addi s0, s0, 1
    andi s0, s0, RING_MASK
    addi t4, t4, 1
    j    draw_seg_loop

print_hud:
    li   a7, 4
    la   a0, stat_score
    ecall
    li   a7, 1
    lw   a0, score
    ecall

    li   a7, 4
    la   a0, stat_len
    ecall
    li   a7, 1
    lw   a0, snake_len
    ecall

    li   a7, 4
    la   a0, stat_level
    ecall
    li   a7, 1
    lw   a0, level
    ecall

    li   a7, 4
    la   a0, legend_msg
    ecall

    # Print 8 rows of 16 characters
    li   s1, 0
print_y:
    li   t0, GRID_H
    bge  s1, t0, draw_done
    li   s0, 0

print_x:
    li   t0, GRID_W
    bge  s0, t0, print_row_nl
    mv   a0, s0
    mv   a1, s1
    jal  ra, cell_index
    la   t1, board_buf
    add  t1, t1, a0
    lbu  a0, 0(t1)
    li   a7, 11                 # print character
    ecall
    addi s0, s0, 1
    j    print_x

print_row_nl:
    li   a7, 4
    la   a0, nl_str
    ecall
    addi s1, s1, 1
    j    print_y

draw_done:
    lw   ra, 12(sp)
    lw   s0, 8(sp)
    lw   s1, 4(sp)
    addi sp, sp, 16
    ret