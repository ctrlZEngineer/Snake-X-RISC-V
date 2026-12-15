# ============================================================================
# File: Snake_Baseline.asm
# Project: Snake X RISC-V (CSC-241 Assignment 3 - Task 2 Baseline)
# Authors: Adeel Ahmad Subhani (NUM-BSCS-2025-02), Atayyib Hassan (NUM-BSCS-2025-12)
# Simulator: RARS 1.6 (RV32IM)
#
# Baseline Description (Unoptimized Assignment 1 Approach):
#   - Implements the exact same 16x8 Snake game, menu, speed, levels, and
#     deterministic PRNG seed (ecall 40) as Snake_X_RISCV.asm.
#   - Does NOT use Assignment 2 optimizations:
#       1. No circular ring buffer: shifts all L segments in snake_x/snake_y
#          every frame in an O(L) loop (2*L memory accesses per frame).
#       2. No 128-byte occ_grid occupancy table: checks self-collision and
#          food overlap by scanning all L body segments in an O(L) loop.
#       3. No shift/OR strength reduction: computes flat board index as
#          (y * 16 + x) using `mul` instead of `(y << 4) | x`.
#       4. Uses `rem` for Level 1 wrap-around instead of `andi` bitmasking.
# ============================================================================

.eqv GRID_W,      16
.eqv GRID_H,      8
.eqv MAX_CELLS,   128

.eqv DIR_UP,      0
.eqv DIR_RIGHT,   1
.eqv DIR_DOWN,    2
.eqv DIR_LEFT,    3

.data
.align 2
snake_x:        .space 128    # Linear array: index 0 = head, index L-1 = tail
.align 2
snake_y:        .space 128    # Linear array: index 0 = head, index L-1 = tail
.align 2
board_buf:      .space 128    # 16x8 ASCII render buffer

.align 2
snake_len:      .word 3
curr_dir:       .word 1
score:          .word 0
food_x:         .word 10
food_y:         .word 4
level:          .word 1
delay_ms:       .word 150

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

main:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0, 8(sp)
    sw   s1, 4(sp)

menu_loop:
    li   a7, 4
    la   a0, menu_msg
    ecall

    li   a7, 5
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

run_session:
    jal  ra, init_game

game_loop:
    jal  ra, draw_board

    li   a7, 4
    la   a0, prompt_msg
    ecall

    li   a7, 12
    ecall

    jal  ra, validate_input
    bltz a0, game_loop
    beqz a0, session_quit

    addi a0, a0, -1
    la   t0, curr_dir
    sw   a0, 0(t0)

    jal  ra, step_frame
    bnez a0, session_over

    lw   a0, delay_ms
    li   a7, 32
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
# init_game: Places head at [0]=(5,4), body [1]=(4,4), tail [2]=(3,4)
# ----------------------------------------------------------------------------
init_game:
    addi sp, sp, -4
    sw   ra, 0(sp)

    li   a0, 0
    li   a1, 42
    li   a7, 40
    ecall

    la   t4, snake_x
    la   t5, snake_y

    # Head [0] at (5, 4)
    li   t0, 5
    li   t1, 4
    sb   t0, 0(t4)
    sb   t1, 0(t5)

    # Middle [1] at (4, 4)
    li   t0, 4
    li   t1, 4
    sb   t0, 1(t4)
    sb   t1, 1(t5)

    # Tail [2] at (3, 4)
    li   t0, 3
    li   t1, 4
    sb   t0, 2(t4)
    sb   t1, 2(t5)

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
# cell_index_mul: Computes flat index (y * 16 + x) using hardware multiply
# ----------------------------------------------------------------------------
cell_index_mul:
    li   t0, GRID_W
    mul  t1, a1, t0
    add  a0, t1, a0
    ret

# ----------------------------------------------------------------------------
# validate_input: Same input validation as Snake_X_RISCV.asm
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
# is_barrier: Checks wall/maze barriers for (x=a0, y=a1)
# ----------------------------------------------------------------------------
is_barrier:
    lw   t0, level
    li   t1, 1
    beq  t0, t1, cell_open

    beqz a0, cell_blocked
    li   t1, 15
    beq  a0, t1, cell_blocked
    beqz a1, cell_blocked
    li   t1, 7
    beq  a1, t1, cell_blocked

    li   t1, 2
    beq  t0, t1, cell_open

    li   t1, 2
    bne  a1, t1, chk_inner_2
    li   t1, 3
    blt  a0, t1, chk_inner_2
    li   t1, 6
    ble  a0, t1, cell_blocked

chk_inner_2:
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
# step_frame: Unoptimized O(L) array-shift and O(L) self-collision loop
# ----------------------------------------------------------------------------
step_frame:
    addi sp, sp, -28
    sw   ra, 24(sp)
    sw   s0, 20(sp)             # next_x
    sw   s1, 16(sp)             # next_y
    sw   s2, 12(sp)             # ate_food
    sw   s3, 8(sp)              # saved old tail x
    sw   s4, 4(sp)              # saved old tail y

    la   t1, snake_x
    la   t2, snake_y
    lbu  s0, 0(t1)              # Current head X at index 0
    lbu  s1, 0(t2)              # Current head Y at index 0

    lw   t3, curr_dir
    li   t4, DIR_UP
    beq  t3, t4, move_up
    li   t4, DIR_RIGHT
    beq  t3, t4, move_right
    li   t4, DIR_DOWN
    beq  t3, t4, move_down
    addi s0, s0, -1
    j    edge_check

move_up:
    addi s1, s1, -1
    j    edge_check

move_right:
    addi s0, s0, 1
    j    edge_check

move_down:
    addi s1, s1, 1

edge_check:
    lw   t0, level
    li   t1, 1
    beq  t0, t1, wrap_edges

    bltz s0, step_dead
    li   t0, GRID_W
    bge  s0, t0, step_dead
    bltz s1, step_dead
    li   t0, GRID_H
    bge  s1, t0, step_dead
    j    barrier_check

wrap_edges:
    # Unoptimized modulo using rem instead of bitmasking
    addi s0, s0, GRID_W
    li   t0, GRID_W
    rem  s0, s0, t0
    addi s1, s1, GRID_H
    li   t0, GRID_H
    rem  s1, s1, t0

barrier_check:
    mv   a0, s0
    mv   a1, s1
    jal  ra, is_barrier
    bnez a0, step_dead

    # Check if food is eaten
    li   s2, 0
    lw   t0, food_x
    bne  s0, t0, check_self_loop_prep
    lw   t0, food_y
    bne  s1, t0, check_self_loop_prep
    li   s2, 1

check_self_loop_prep:
    # O(L) linear scan over body segments 0..(limit-1)
    # If food not eaten, exclude the last segment (tail) since it vacates
    lw   t0, snake_len
    bnez s2, self_scan_start
    addi t0, t0, -1

self_scan_start:
    li   t1, 0
    la   t2, snake_x
    la   t3, snake_y

self_scan_loop:
    bge  t1, t0, do_shift_prep
    add  t4, t2, t1
    add  t5, t3, t1
    lbu  t6, 0(t4)
    bne  t6, s0, self_scan_next
    lbu  t6, 0(t5)
    beq  t6, s1, step_dead

self_scan_next:
    addi t1, t1, 1
    j    self_scan_loop

do_shift_prep:
    # Save old tail coordinates in case snake grows
    lw   t0, snake_len
    addi t1, t0, -1
    la   t2, snake_x
    la   t3, snake_y
    add  t4, t2, t1
    add  t5, t3, t1
    lbu  s3, 0(t4)
    lbu  s4, 0(t5)

    # O(L) backward shift: snake[i] = snake[i - 1] for i = L-1 down to 1
shift_loop:
    blez t1, shift_done
    addi t6, t1, -1
    add  t4, t2, t6
    lbu  a2, 0(t4)
    add  t4, t2, t1
    sb   a2, 0(t4)

    add  t5, t3, t6
    lbu  a2, 0(t5)
    add  t5, t3, t1
    sb   a2, 0(t5)

    addi t1, t1, -1
    j    shift_loop

shift_done:
    # Write new head at index 0
    sb   s0, 0(t2)
    sb   s1, 0(t3)

    beqz s2, step_alive

    # Food eaten: increment score, append old tail if len < 128, spawn new food
    la   t0, score
    lw   t1, 0(t0)
    addi t1, t1, 1
    sw   t1, 0(t0)

    la   t0, snake_len
    lw   t1, 0(t0)
    li   t2, MAX_CELLS
    bge  t1, t2, skip_grow

    la   t3, snake_x
    la   t4, snake_y
    add  t3, t3, t1
    add  t4, t4, t1
    sb   s3, 0(t3)
    sb   s4, 0(t4)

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
    lw   ra, 24(sp)
    lw   s0, 20(sp)
    lw   s1, 16(sp)
    lw   s2, 12(sp)
    lw   s3, 8(sp)
    lw   s4, 4(sp)
    addi sp, sp, 28
    ret

# ----------------------------------------------------------------------------
# spawn_food: Uses O(L) linear scan to check snake occupancy
# ----------------------------------------------------------------------------
spawn_food:
    addi sp, sp, -12
    sw   ra, 8(sp)
    sw   s0, 4(sp)
    sw   s1, 0(sp)

food_retry:
    li   a0, 0
    li   a1, GRID_W
    li   a7, 42
    ecall
    mv   s0, a0

    li   a0, 0
    li   a1, GRID_H
    li   a7, 42
    ecall
    mv   s1, a0

    mv   a0, s0
    mv   a1, s1
    jal  ra, is_barrier
    bnez a0, food_retry

    # O(L) linear scan over snake_x/snake_y
    lw   t0, snake_len
    li   t1, 0
    la   t2, snake_x
    la   t3, snake_y
food_scan_loop:
    bge  t1, t0, food_ok
    add  t4, t2, t1
    add  t5, t3, t1
    lbu  t6, 0(t4)
    bne  t6, s0, food_scan_next
    lbu  t6, 0(t5)
    beq  t6, s1, food_retry
food_scan_next:
    addi t1, t1, 1
    j    food_scan_loop

food_ok:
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
# draw_board: Builds 16x8 ASCII grid using mul-based indexing
# ----------------------------------------------------------------------------
draw_board:
    addi sp, sp, -16
    sw   ra, 12(sp)
    sw   s0, 8(sp)
    sw   s1, 4(sp)

    li   s1, 0
fill_y:
    li   t0, GRID_H
    bge  s1, t0, place_food
    li   s0, 0

fill_x:
    li   t0, GRID_W
    bge  s0, t0, next_fill_y

    mv   a0, s0
    mv   a1, s1
    jal  ra, is_barrier
    li   t2, 32
    beqz a0, store_bg
    li   t2, 35

store_bg:
    mv   a0, s0
    mv   a1, s1
    jal  ra, cell_index_mul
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
    jal  ra, cell_index_mul
    la   t0, board_buf
    add  t0, t0, a0
    li   t1, 42
    sb   t1, 0(t0)

place_snake:
    # Draw head [0] = 'O' and body [1..L-1] = 'o'
    lw   s1, snake_len
    li   s0, 0

draw_seg_loop:
    bge  s0, s1, print_hud
    la   t0, snake_x
    la   t1, snake_y
    add  t0, t0, s0
    add  t1, t1, s0
    lbu  a0, 0(t0)
    lbu  a1, 0(t1)
    jal  ra, cell_index_mul

    la   t2, board_buf
    add  t2, t2, a0
    beqz s0, draw_head_char
    li   t3, 111
    sb   t3, 0(t2)
    j    adv_seg

draw_head_char:
    li   t3, 79
    sb   t3, 0(t2)

adv_seg:
    addi s0, s0, 1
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
    jal  ra, cell_index_mul
    la   t1, board_buf
    add  t1, t1, a0
    lbu  a0, 0(t1)
    li   a7, 11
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
