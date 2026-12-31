// Shared BE6502 VIC, ACIA and 4-bit PORTB LCD support for the arcade games.
// Included in RAM programs; calls the default ROM only for no routines.
// $20-$21 are used as a text pointer and restored on exit.
// LCD: PB0-PB3 = D4-D7, PB4 = RS, PB5 = RW, PB6 = E.
// Delays are conservative at 1-4 MHz; taken branches may cross pages.

#importonce
#import "../asm/be6502_kernal.asm"

.label G_PTR = $20
.const G_BBC = $490F

// Saves machine state and selects the standard VIC and 4-bit LCD.
// Clobbers A, X, Y, flags C/Z/N/V.
g_start:
    php
    pla
    sta g_saved_p
    cld
    lda G_PTR
    sta g_saved_zp
    lda G_PTR+1
    sta g_saved_zp+1
    lda VIC_CTRL
    sta g_saved_ctrl
    lda VIC_BORDER
    sta g_saved_border
    lda VIC_BGCOL
    sta g_saved_bg
    lda VIC_FGCOL
    sta g_saved_fg
    lda G_BBC
    sta g_saved_mode
    lda VIA_DDRB
    sta g_saved_ddrb
    lda VIA_ORB
    sta g_saved_orb
    and #$80
    sta g_pb7
    lda g_saved_ddrb
    ora #$7F
    sta VIA_DDRB
    stz G_BBC
    lda #1
    sta VIC_CTRL
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_BLUE
    sta VIC_BORDER
    lda #COL_WHITE
    sta VIC_FGCOL
    ldx #0
g_save_sprites:
    lda VIC_SPRITES+5,x
    sta g_sprite_save,x
    stz VIC_SPRITES+5,x
    txa
    clc
    adc #8
    tax
    cpx #64
    bne g_save_sprites
    lda VIC_FRAME
    eor VIA_T1CL
    ora #1
    sta g_rng
    jsr g_lcd_init
    rts

// Restores shared machine state. Clobbers A, X, flags C/Z/N/V.
g_stop:
    ldx #0
g_restore_sprites:
    lda g_sprite_save,x
    sta VIC_SPRITES+5,x
    txa
    clc
    adc #8
    tax
    cpx #64
    bne g_restore_sprites
    lda g_pb7
    sta VIA_ORB
    lda g_saved_ddrb
    sta VIA_DDRB
    lda g_saved_orb
    sta VIA_ORB
    lda g_saved_mode
    sta G_BBC
    lda g_saved_ctrl
    sta VIC_CTRL
    lda g_saved_border
    sta VIC_BORDER
    lda g_saved_bg
    sta VIC_BGCOL
    lda g_saved_fg
    sta VIC_FGCOL
    lda #VIC_CMD_CLS
    sta VIC_CMD
    lda g_saved_zp
    sta G_PTR
    lda g_saved_zp+1
    sta G_PTR+1
    lda g_saved_p
    pha
    plp
    rts

// Returns A=key (lowercase converted), or zero if none. Clobbers flags C/Z/N.
g_poll:
    lda ACIA_STATUS
    and #ACIA_RDRF
    beq g_no_key
    lda ACIA_DATA
    cmp #'a'
    bcc g_key_done
    cmp #'z'+1
    bcs g_key_done
    and #$DF
g_key_done:
    rts
g_no_key:
    lda #0
    rts

// Waits for a key. Clobbers A and flags C/Z/N.
g_wait:
    jsr g_poll
    beq g_wait
    rts

// X/Y point to a zero-terminated VIC string. Clobbers A, Y, flags Z/N.
g_print:
    stx G_PTR
    sty G_PTR+1
    ldy #0
g_print_loop:
    lda (G_PTR),y
    beq g_print_done
    sta VIC_PUTCH
    iny
    bne g_print_loop
    inc G_PTR+1
    bra g_print_loop
g_print_done:
    rts

// A is a value 0..99; prints two decimal digits to VIC.
// Clobbers A, X, flags C/Z/N/V.
g_print_number:
    ldx #'0'
g_num_tens:
    cmp #10
    bcc g_num_units
    sec
    sbc #10
    inx
    bra g_num_tens
g_num_units:
    pha
    txa
    sta VIC_PUTCH
    pla
    clc
    adc #'0'
    sta VIC_PUTCH
    rts

// Clears VIC and prints each game's title/instructions.
// Clobbers A, X, Y, flags C/Z/N.
g_header:
    lda #COL_WHITE
    sta VIC_FGCOL
    lda #VIC_CMD_CLS
    sta VIC_CMD
    lda #1
    sta VIC_CUR_X
    stz VIC_CUR_Y
    ldx #<game_title
    ldy #>game_title
    jsr g_print
    lda #1
    sta VIC_CUR_X
    sta VIC_CUR_Y
    ldx #<game_help
    ldy #>game_help
    jmp g_print

// 8-bit LFSR; returns A. Clobbers flags C/Z/N.
g_random:
    lda g_rng
    lsr
    bcc g_rng_store
    eor #$B8
g_rng_store:
    sta g_rng
    rts

// Sends a nibble in A using g_lcd_rs. Preserves X/Y; clobbers A, flags Z/N.
g_lcd_nibble:
    and #$0F
    ora g_lcd_rs
    ora g_pb7
    sta VIA_ORB
    ora #$40
    sta VIA_ORB
    eor #$40
    sta VIA_ORB
    phx
    ldx #$70
g_lcd_delay:
    dex
    bne g_lcd_delay
    plx
    rts

// Sends A as an LCD byte with g_lcd_rs selecting data/command.
// Preserves X/Y; clobbers A, flags C/Z/N.
g_lcd_byte:
    pha
    lsr
    lsr
    lsr
    lsr
    jsr g_lcd_nibble
    pla
    jmp g_lcd_nibble

// A=command. Preserves X/Y; clobbers A, flags C/Z/N.
g_lcd_cmd:
    stz g_lcd_rs
    jmp g_lcd_byte

// A=data. Preserves X/Y; clobbers A, flags C/Z/N.
g_lcd_char:
    pha
    lda #$10
    sta g_lcd_rs
    pla
    jmp g_lcd_byte

// Long LCD delay for power-on and clear. Preserves X/Y; clobbers flags Z/N.
g_lcd_long_delay:
    phx
    phy
    ldy #32
g_lcd_outer:
    ldx #255
g_lcd_inner:
    dex
    bne g_lcd_inner
    dey
    bne g_lcd_outer
    ply
    plx
    rts

// Initializes LCD from 8- or 4-bit state. Clobbers A, flags C/Z/N.
g_lcd_init:
    stz g_lcd_rs
    jsr g_lcd_long_delay
    lda #3
    jsr g_lcd_nibble
    jsr g_lcd_long_delay
    lda #3
    jsr g_lcd_nibble
    lda #3
    jsr g_lcd_nibble
    lda #2
    jsr g_lcd_nibble
    lda #$28
    jsr g_lcd_cmd
    lda #$0C
    jsr g_lcd_cmd
    lda #$06
    jsr g_lcd_cmd
    lda #$01
    jsr g_lcd_cmd
    jmp g_lcd_long_delay

// X/Y point to a zero-terminated LCD string. Clobbers A, Y, flags C/Z/N.
g_lcd_text:
    stx G_PTR
    sty G_PTR+1
    ldy #0
g_lcd_text_loop:
    lda (G_PTR),y
    beq g_lcd_text_done
    jsr g_lcd_char
    iny
    bne g_lcd_text_loop
    inc G_PTR+1
    bra g_lcd_text_loop
g_lcd_text_done:
    rts

// A is 0..99; prints two LCD digits. Clobbers A, X, flags C/Z/N/V.
g_lcd_number:
    ldx #'0'
g_lcd_tens:
    cmp #10
    bcc g_lcd_units
    sec
    sbc #10
    inx
    bra g_lcd_tens
g_lcd_units:
    pha
    txa
    jsr g_lcd_char
    pla
    clc
    adc #'0'
    jmp g_lcd_char

// Refreshes both LCD lines from game_title, game_lcd_line, g_a and g_b.
// LCD line text has two digits at columns 3 and 12.
// Clobbers A, X, Y, flags C/Z/N/V.
g_lcd_update:
    lda #$80
    jsr g_lcd_cmd
    ldx #<game_lcd_title
    ldy #>game_lcd_title
    jsr g_lcd_text
    lda #$C0
    jsr g_lcd_cmd
    ldx #<game_lcd_line
    ldy #>game_lcd_line
    jsr g_lcd_text
    lda #$C3
    jsr g_lcd_cmd
    lda g_a
    jsr g_lcd_number
    lda #$CC
    jsr g_lcd_cmd
    lda g_b
    jmp g_lcd_number

g_saved_p:      .byte 0
g_saved_zp:     .fill 2,0
g_saved_ctrl:   .byte 0
g_saved_border: .byte 0
g_saved_bg:     .byte 0
g_saved_fg:     .byte 0
g_saved_mode:   .byte 0
g_saved_ddrb:   .byte 0
g_saved_orb:    .byte 0
g_pb7:          .byte 0
g_lcd_rs:       .byte 0
g_rng:          .byte 1
g_a:            .byte 0
g_b:            .byte 0
g_sprite_save:  .fill 64,0
