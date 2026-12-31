// EMBER VAULT - an original 65C02 dungeon game for the BE6502 emulator.
//
// Run: paste ember_vault.mon into the Action Replay monitor. The final G 0300
// starts the game in the VIC window. The serial keyboard supplies input.
// WASD = move, R = restart, Q = return to monitor.
// Collect all three * embers and reach X. M wardens cost 2 hearts, ! traps
// cost 1, and + restores 2 (maximum 9). Blocked moves do not consume hearts.
//
// Requires the existing BE6502 VIC/CRTC device in its standard 40x25 text
// mode, ACIA keyboard input, and writable RAM at $0300-$3fff. This is not for
// the alternative native-register video devices without an adapter.
//
// Build with KickAssembler, then convert the raw binary:
//   java -jar KickAss.jar software/ember_vault.asm -odir <output-directory>
//   python tools/bin2mon.py <output-directory>/ember_vault.bin 0300 --go 0300
//       -o software/mon/ember_vault.mon
//
// Zero page: $20-$21 temporarily hold the text pointer and are restored on
// exit. Stack is balanced, and the incoming processor flags are restored.
// There are no timing-critical loops; indexed reads can cross page boundaries.

.cpu _65c02
.encoding "ascii"

#import "../asm/be6502_kernal.asm"

.file [name="ember_vault.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0300]
.segment CODE

.label TEXT_PTR = $20
.const BBC_MODE = $490F
.const MAP_SIZE = 240
.const MAP_WIDTH = 20
.const START_CELL = 21

* = $0300 "Ember Vault"

main:
    php
    cld
    lda TEXT_PTR
    sta saved_zp
    lda TEXT_PTR+1
    sta saved_zp+1

    lda VIC_CTRL
    sta saved_ctrl
    lda VIC_BORDER
    sta saved_border
    lda VIC_BGCOL
    sta saved_bg
    lda VIC_FGCOL
    sta saved_fg
    lda VIC_CUR_X
    sta saved_x
    lda VIC_CUR_Y
    sta saved_y
    lda BBC_MODE
    sta saved_mode
    ldx #$00
save_sprites:
    lda VIC_SPRITES+5,x
    sta saved_sprites,x
    stz VIC_SPRITES+5,x
    txa
    clc
    adc #8
    tax
    cpx #64
    bne save_sprites

    stz BBC_MODE
    lda #$01                    // Enabled, 40x25, no cursor or serial mirror.
    sta VIC_CTRL
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_BLUE
    sta VIC_BORDER

restart:
    jsr init_game
    jsr draw_screen

game_loop:
    jsr read_key
    and #$DF                    // Accept either upper- or lowercase letters.
    cmp #'Q'
    beq quit_game
    cmp #'R'
    beq restart
    ldx game_state
    bne game_loop               // R or Q after winning or losing.
    cmp #'W'
    beq move_up
    cmp #'S'
    beq move_down
    cmp #'A'
    beq move_left
    cmp #'D'
    beq move_right
    bra game_loop

move_up:
    lda #256-MAP_WIDTH
    bra move_player
move_down:
    lda #MAP_WIDTH
    bra move_player
move_left:
    lda #$FF
    bra move_player
move_right:
    lda #$01
move_player:
    jsr try_move
    jsr draw_screen
    jmp game_loop

quit_game:
    ldx #$00
restore_sprites:
    lda saved_sprites,x
    sta VIC_SPRITES+5,x
    txa
    clc
    adc #8
    tax
    cpx #64
    bne restore_sprites
    lda saved_mode
    sta BBC_MODE
    lda saved_border
    sta VIC_BORDER
    lda saved_bg
    sta VIC_BGCOL
    lda saved_fg
    sta VIC_FGCOL
    lda saved_ctrl
    sta VIC_CTRL
    lda #VIC_CMD_CLS
    sta VIC_CMD
    lda saved_x
    sta VIC_CUR_X
    lda saved_y
    sta VIC_CUR_Y
    lda saved_zp
    sta TEXT_PTR
    lda saved_zp+1
    sta TEXT_PTR+1
    plp
    rts

// Copies the map and resets the game. Clobbers A, X, flags Z/N.
init_game:
    ldx #0
copy_map:
    lda map_template,x
    sta map_cells,x
    inx
    cpx #MAP_SIZE
    bne copy_map
    lda #START_CELL
    sta player_cell
    lda #6
    sta hearts
    stz embers
    stz game_state
    stz message
    rts

// Waits for an ACIA byte. Returns it in A; clobbers flags Z/N.
read_key:
    lda ACIA_STATUS
    and #ACIA_RDRF
    beq read_key
    lda ACIA_DATA
    rts

// A = signed cell offset. Map is enclosed by walls, preventing index wrap.
// Clobbers A, X, flags C/Z/N/V. message: 0=none, 1=blocked exit.
try_move:
    clc
    adc player_cell
    tax
    stz message
    lda map_cells,x
    cmp #'#'
    beq move_done
    cmp #'X'
    bne check_ember
    lda embers
    cmp #3
    beq win_game
    lda #1
    sta message
    rts
win_game:
    lda #1
    sta game_state
    bra enter_cell
check_ember:
    cmp #'*'
    bne check_potion
    inc embers
    bra clear_cell
check_potion:
    cmp #'+'
    bne check_warden
    lda hearts
    clc
    adc #2
    cmp #10
    bcc store_hearts
    lda #9
store_hearts:
    sta hearts
    bra clear_cell
check_warden:
    cmp #'M'
    bne check_trap
    lda #2
    bra take_damage
check_trap:
    cmp #'!'
    bne enter_cell
    lda #1
take_damage:
    sta damage
    lda hearts
    sec
    sbc damage
    bcc fatal
    beq fatal
    sta hearts
    bra clear_cell
fatal:
    stz hearts
    lda #2
    sta game_state
clear_cell:
    lda #'.'
    sta map_cells,x
enter_cell:
    stx player_cell
move_done:
    rts

// X/Y = low/high bytes of zero-terminated text. Clobbers A, Y, flags Z/N.
print_text:
    stx TEXT_PTR
    sty TEXT_PTR+1
    ldy #0
print_next:
    lda (TEXT_PTR),y
    beq print_done
    sta VIC_PUTCH
    iny
    bra print_next
print_done:
    rts

// Draws the entire screen and status. Clobbers A, X, Y, flags C/Z/N/V.
draw_screen:
    lda #COL_WHITE
    sta VIC_FGCOL
    lda #VIC_CMD_CLS
    sta VIC_CMD
    lda #2
    sta VIC_CUR_X
    lda #0
    sta VIC_CUR_Y
    ldx #<title_text
    ldy #>title_text
    jsr print_text
    lda #1
    sta VIC_CUR_X
    sta VIC_CUR_Y
    ldx #<help_text
    ldy #>help_text
    jsr print_text
    lda #1
    sta VIC_CUR_X
    lda #2
    sta VIC_CUR_Y
    ldx #<legend_text
    ldy #>legend_text
    jsr print_text

    stz map_index
    stz map_row
draw_row:
    lda #9
    sta VIC_CUR_X
    lda map_row
    clc
    adc #4
    sta VIC_CUR_Y
    stz map_col
draw_cell:
    ldx map_index
    lda map_cells,x
    cpx player_cell
    bne select_color
    lda #'@'
select_color:
    pha
    lda #COL_LTGREY
    sta VIC_FGCOL
    pla
    cmp #'#'
    bne color_ember
    ldy #COL_LTBLUE
    sty VIC_FGCOL
color_ember:
    cmp #'*'
    bne color_danger
    ldy #COL_YELLOW
    sty VIC_FGCOL
color_danger:
    cmp #'M'
    beq red_cell
    cmp #'!'
    bne color_heal
red_cell:
    ldy #COL_LTRED
    sty VIC_FGCOL
color_heal:
    cmp #'+'
    bne color_player
    ldy #COL_LTGREEN
    sty VIC_FGCOL
color_player:
    cmp #'@'
    bne emit_cell
    ldy #COL_WHITE
    sty VIC_FGCOL
emit_cell:
    sta VIC_PUTCH
    inc map_index
    inc map_col
    lda map_col
    cmp #MAP_WIDTH
    bne draw_cell
    inc map_row
    lda map_row
    cmp #12
    bne draw_row

    lda #COL_WHITE
    sta VIC_FGCOL
    lda #3
    sta VIC_CUR_X
    lda #17
    sta VIC_CUR_Y
    ldx #<hearts_text
    ldy #>hearts_text
    jsr print_text
    lda hearts
    clc
    adc #'0'
    sta VIC_PUTCH
    ldx #<embers_text
    ldy #>embers_text
    jsr print_text
    lda embers
    clc
    adc #'0'
    sta VIC_PUTCH
    ldx #<total_text
    ldy #>total_text
    jsr print_text

    lda #2
    sta VIC_CUR_X
    lda #19
    sta VIC_CUR_Y
    lda game_state
    cmp #1
    beq show_win
    cmp #2
    beq show_loss
    lda message
    beq draw_done
    ldx #<locked_text
    ldy #>locked_text
    bra show_message
show_win:
    ldx #<win_text
    ldy #>win_text
    bra show_message
show_loss:
    ldx #<loss_text
    ldy #>loss_text
show_message:
    jsr print_text
draw_done:
    rts

title_text:  .text "E M B E R   V A U L T" ; .byte 0
help_text:   .text "WASD MOVE   R RESTART   Q QUIT" ; .byte 0
legend_text: .text "* EMBER  + HEAL  M GUARD  ! TRAP" ; .byte 0
hearts_text: .text "HEARTS: " ; .byte 0
embers_text: .text "    EMBERS: " ; .byte 0
total_text:  .text "/3" ; .byte 0
locked_text: .text "THE EXIT NEEDS ALL THREE EMBERS." ; .byte 0
win_text:    .text "VAULT LIT! YOU ESCAPED. R OR Q" ; .byte 0
loss_text:   .text "YOUR LIGHT FADES. R OR Q" ; .byte 0

map_template:
    .text "####################"
    .text "#.....#..M..*......#"
    .text "#..##.#.###.####.#.#"
    .text "#.....#...#......#.#"
    .text "###.#.###.#.####.#.#"
    .text "#*..#.....#..+...#.#"
    .text "#.######.###.###.#.#"
    .text "#...!..#...#..M#...#"
    .text "#.####.###.###.###.#"
    .text "#...M#...*...#..X..#"
    .text "#.....!.+..........#"
    .text "####################"

player_cell: .byte 0
hearts:      .byte 0
embers:      .byte 0
game_state:  .byte 0
message:     .byte 0
damage:      .byte 0
map_index:   .byte 0
map_row:     .byte 0
map_col:     .byte 0
saved_zp:    .fill 2, 0
saved_ctrl:  .byte 0
saved_border:.byte 0
saved_bg:    .byte 0
saved_fg:    .byte 0
saved_x:     .byte 0
saved_y:     .byte 0
saved_mode:  .byte 0
saved_sprites: .fill 64, 0
map_cells:   .fill MAP_SIZE, 0
