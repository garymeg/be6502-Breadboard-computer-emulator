// ============================================================================
// MANIC MINER — 20-Cavern RAM Edition ($0301 + BASIC Loader Stub) for BE6502
// ============================================================================
// 100% ROM-Independent (Zero KERNAL / BASIC / Monitor calls!)
// Target:     be6502 (W65C02S + VIC 40x25 + 8 Sprites + 6581 SID + ACIA + VIA)
// Assembler:  KickAssembler v5.25 (.cpu _65c02)
// Origin:     $0301-$3FFF (RAM binary with `10 CALL 781` BASIC stub)
//
// Features:
//   - All 20 iconic physics-verified Manic Miner caverns (RLE-packed in RAM!)
//   - Authentic 32x16 cavern playfield centered on 40x25 VIC with custom
//     ZX Spectrum bright 16-color palette (zero attribute clash!)
//   - 8 VIC 16x16 Hardware Sprites: animated Miner Willy + up to 7 Guardians
//     (horizontal & vertical patrollers in 4 classic animated styles)
//   - Full Manic Miner mechanics: fixed parabolic jumps, fatal fall-height
//     limit, 4-stage crumbling floors, animated conveyor belts, flashing keys,
//     nasties, unlocking exit portal, shrinking AIR gauge, score & high score
//   - 3-Voice MOS 6581 SID: Blue Danube (Title), In the Hall of the Mountain
//     King (In-Game), + dedicated Voice 3 SFX
//   - Live HD44780 16x2 LCD cavern/air/score readout
//
// Controls (tuned for serial ACIA + VIC):
//   Title:  A/D or LEFT/RIGHT = Select Starting Cavern (01-20)
//           SPACE / ENTER = Play,  M = Toggle Music,  Q = Quit to BASIC/Monitor
//   Play:   A/D or LEFT/RIGHT = Walk Left/Right   S/DOWN = Stop
//           Q = Jump Left   W/UP = Jump Up   E = Jump Right
//           SPACE = Jump (uses recent walk momentum or straight up!)
//           R = Retry Cavern   M = Toggle Music   [ / ] = Prev / Next Cavern
//           ESC = Return to Title
// ============================================================================

.cpu _65c02
.encoding "ascii"
.file [name="bin/manic_miner.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE

// ----------------------------------------------------------------------------
// BE6502 Hardware Registers (Direct Hardware Access — Zero ROM Calls!)
// ----------------------------------------------------------------------------
.const VIC_SCREEN  = $4000      // 40x25 Screen RAM ($4000-$43E7)
.const VIC_COLOR   = $4400      // 40x25 Color RAM  ($4400-$47E7)
.const VIC_CTRL    = $4900      // b0=EN, b1=2x, b2=VBL_IRQ, b3=CUR, b4=BLK, b5=MIR
.const VIC_BORDER  = $4901
.const VIC_BGCOL   = $4902
.const VIC_STATUS  = $4903
.const VIC_FRAME   = $4904
.const VIC_CMD     = $4907
.const VIC_FGCOL   = $4908
.const VIC_BBC_MOD = $490F
.const VIC_PALETTE = $4910      // 16 x 3B RGB888 ($4910-$493F)
.const VIC_SPRITES = $4940      // 8 x 8B sprites ($4940-$497F)
.const VIC_CHARRAM = $4C00      // 128 x 8B custom glyphs ($80-$FF)

.const SPR_X_LO    = 0
.const SPR_X_HI    = 1
.const SPR_Y       = 2
.const SPR_GLYPH   = 3
.const SPR_COLOR   = 4
.const SPR_FLAGS   = 5          // b0=EN, b1=2x(16x16), b2=FLIP_H, b3=FLIP_V

.const SID_V1_FL   = $4800
.const SID_V1_FH   = $4801
.const SID_V1_PWL  = $4802
.const SID_V1_PWH  = $4803
.const SID_V1_CTL  = $4804
.const SID_V1_AD   = $4805
.const SID_V1_SR   = $4806
.const SID_V2_FL   = $4807
.const SID_V2_FH   = $4808
.const SID_V2_PWL  = $4809
.const SID_V2_PWH  = $480A
.const SID_V2_CTL  = $480B
.const SID_V2_AD   = $480C
.const SID_V2_SR   = $480D
.const SID_V3_FL   = $480E
.const SID_V3_FH   = $480F
.const SID_V3_PWL  = $4810
.const SID_V3_PWH  = $4811
.const SID_V3_CTL  = $4812
.const SID_V3_AD   = $4813
.const SID_V3_SR   = $4814
.const SID_VOL     = $4818

.const ACIA_DATA   = $5000
.const ACIA_STATUS = $5001

.const VIA_ORB     = $6000
.const VIA_ORA     = $6001
.const VIA_DDRB    = $6002
.const VIA_DDRA    = $6003
.const VIA_ORA_NH  = $600F
.const LCD_RS      = $20
.const LCD_E       = $80

// Virtual Atari/C64 Joystick Bits on VIA Port A ($600F, active-low in HW)
.const JOY_UP      = $01        // PA0 (N)
.const JOY_DOWN    = $02        // PA1 (S)
.const JOY_LEFT    = $04        // PA2 (W)
.const JOY_RIGHT   = $08        // PA3 (E)
.const JOY_FIRE    = $10        // PA4 (Fire / Jump)

// Palette Indices (ZX Spectrum Bright Palette)
.const COL_BLACK   = 0
.const COL_WHITE   = 1
.const COL_RED     = 2
.const COL_CYAN    = 3
.const COL_MAGENTA = 4
.const COL_GREEN   = 5
.const COL_BLUE    = 6
.const COL_YELLOW  = 7
.const COL_ORANGE  = 8
.const COL_BROWN   = 9
.const COL_LTRED   = 10
.const COL_DKGREY  = 11
.const COL_MDGREY  = 12
.const COL_LTGREEN = 13
.const COL_LTBLUE  = 14
.const COL_LTGREY  = 15

// Game Constants
.const NUM_CAVERNS = 20
.const CAV_W       = 32
.const CAV_H       = 16
.const MAX_GUARDS  = 7
.const CAV_SCR_X0  = 4          // VIC col offset for 32-col cavern (centered in 40)
.const CAV_SCR_Y0  = 1          // VIC row offset for 16-row cavern (rows 1..16)
.const CAV_PX_X0   = 32         // 4 * 8 px
.const CAV_PX_Y0   = 8          // 1 * 8 px

// Tile IDs (stored in low nibble of CAVERN_MAP; high nibble = crumble decay 0..3)
.const T_AIR       = 0
.const T_WALL      = 1
.const T_FLOOR     = 2
.const T_CRUMBLE   = 3
.const T_CONVL     = 4
.const T_CONVR     = 5
.const T_NASTY1    = 6
.const T_NASTY2    = 7
.const T_KEY       = 8
.const T_PORTAL    = 9

// Game States
.const ST_TITLE    = 0
.const ST_PLAY     = 1
.const ST_DEAD     = 2
.const ST_CLEAR    = 3
.const ST_GAMEOVER = 4
.const ST_VICTORY  = 5

// Custom 8x8 Glyph IDs ($80-$9E uploaded to VIC_CHARRAM $4C00+)
.const G_WALL      = $80        // Solid cavern brick
.const G_FLOOR     = $81        // Platform tile
.const G_CRUMB0    = $82        // Crumble stage 0 (intact)
.const G_CRUMB1    = $83        // Crumble stage 1
.const G_CRUMB2    = $84        // Crumble stage 2
.const G_CRUMB3    = $85        // Crumble stage 3 (almost gone)
.const G_CONVL0    = $86        // Conveyor left frame 0
.const G_CONVL1    = $87        // Conveyor left frame 1
.const G_CONVR0    = $88        // Conveyor right frame 0
.const G_CONVR1    = $89        // Conveyor right frame 1
.const G_NASTY1    = $8A        // Poison bush / thorns
.const G_NASTY2    = $8B        // Stalactite / spikes
.const G_KEY0      = $8C        // Key item frame 0
.const G_KEY1      = $8D        // Key item frame 1
.const G_PORTAL0   = $8E        // Exit portal dim / locked
.const G_PORTAL1   = $8F        // Exit portal open bright
.const G_AIRBAR    = $90        // Solid bar block for AIR meter
.const G_WILLY0    = $91        // Miner Willy walk frame 0 (sprite 2x = 16x16)
.const G_WILLY1    = $92        // Miner Willy walk frame 1
.const G_WILLYJ    = $93        // Miner Willy jump pose
.const G_GRD0A     = $94        // Style 0: Robot / Droid frame A
.const G_GRD0B     = $95        // Style 0: Robot / Droid frame B
.const G_GRD1A     = $96        // Style 1: Penguin / Duck frame A
.const G_GRD1B     = $97        // Style 1: Penguin / Duck frame B
.const G_GRD2A     = $98        // Style 2: Spider / Toilet frame A
.const G_GRD2B     = $99        // Style 2: Spider / Toilet frame B
.const G_GRD3A     = $9A        // Style 3: Eugene / Kong / Skylab frame A
.const G_GRD3B     = $9B        // Style 3: Eugene / Kong / Skylab frame B
.const G_PILLAR    = $9C        // Side border pillar brick
.const G_NUM_GLYPHS = 29        // $80..$9C

// SFX IDs
.const SFX_NONE    = 0
.const SFX_JUMP    = 1
.const SFX_KEY     = 2
.const SFX_UNLOCK  = 3
.const SFX_CRUMBLE = 4
.const SFX_DIE     = 5
.const SFX_CLEAR   = 6

// ----------------------------------------------------------------------------
// Zero-Page Variables ($00-$4F; saved/restored around execution!)
// ----------------------------------------------------------------------------
.label ZP_PTR_L    = $00
.label ZP_PTR_H    = $01
.label ZP_SCR_L    = $02
.label ZP_SCR_H    = $03
.label ZP_COL_L    = $04
.label ZP_COL_H    = $05
.label ZP_MAP_L    = $06
.label ZP_MAP_H    = $07

.label ZP_STATE    = $08
.label ZP_ST_TMR   = $09
.label ZP_CAV      = $0A        // Current cavern (0..19)
.label ZP_SEL_CAV  = $0B        // Title selected cavern (0..19)
.label ZP_LIVES    = $0C        // Remaining lives (0..5)
.label ZP_AIR      = $0D        // Air meter (0..224 -> 0..28 chars)
.label ZP_AIR_SUB  = $0E        // Air drain sub-counter
.label ZP_KEYS_L   = $0F        // Keys remaining in cavern
.label ZP_KEYS_T   = $10        // Total keys in cavern
.label ZP_GCNT     = $11        // Active guardians (0..7)
.label ZP_TICK     = $12        // Global 60Hz frame counter
.label ZP_LAST_FR  = $13

// Miner Willy physics state
.label ZP_WX       = $14        // Pixel X inside cavern (0..240)
.label ZP_WY       = $15        // Pixel Y inside cavern (0..112)
.label ZP_WFACE    = $16        // 0=Left, 1=Right
.label ZP_WALK_DIR = $17        // 0=none, 1=left, 2=right
.label ZP_WALK_TMR = $18        // Frames left in walk step
.label ZP_MOM_DIR  = $19        // Recent walk dir for SPACE momentum jump
.label ZP_MOM_TMR  = $1A        // Momentum grace timer
.label ZP_JUMPING  = $1B        // 1 if mid-jump arc
.label ZP_JUMP_IDX = $1C        // 0..17 index in jump_dy
.label ZP_JUMP_DX  = $1D        // Signed dx (-2, 0, +2) during jump
.label ZP_FALLING  = $1E        // 1 if free-falling
.label ZP_FALL_DST = $1F        // Pixels fallen (>38 = fatal!)
.label ZP_WANIM    = $20        // Walk animation step counter

// Score & High Score (16-bit * 10 displayed as 6 digits "000000")
.label ZP_SCR10_L  = $21        // Score / 10 (max 655350!)
.label ZP_SCR10_H  = $22
.label ZP_HISCR_L  = $23
.label ZP_HISCR_H  = $24

// Cavern Theme Colors
.label ZP_C_BDR    = $25
.label ZP_C_FLR    = $26
.label ZP_C_WAL    = $27
.label ZP_C_NST    = $28

// Audio State
.label ZP_MUS_ON   = $29
.label ZP_MUS_STEP = $2A
.label ZP_MUS_TMR  = $2B
.label ZP_SFX_ID   = $2C
.label ZP_SFX_TMR  = $2D

// Scratch & Misc
.label ZP_TMP0     = $2E
.label ZP_TMP1     = $2F
.label ZP_TMP2     = $30
.label ZP_TMP3     = $31
.label ZP_ATTR     = $32
.label ZP_COL      = $33
.label ZP_ROW      = $34
.label ZP_DEC_L    = $35
.label ZP_DEC_H    = $36
.label ZP_QUIT     = $37
.label ZP_CRUMB_TK = $38
.label ZP_KEY_IN   = $39
.label ZP_HIT_X    = $3A
.label ZP_HIT_Y    = $3B
.label ZP_TBAT_X   = $3C
.label ZP_PORT_FL  = $3D        // 1 if portal currently unlocked
.label ZP_JOY      = $3E        // Active-HIGH pressed bits (PA0-PA4 inverted)
.label ZP_JOY_PREV = $3F        // Previous frame's ZP_JOY (for edge detection)
.label ZP_FIRE_LCK = $40        // 1 = wait for Fire release after cavern load

// ============================================================================
// RAM Entry Point ($0301 BASIC Loader Stub -> $030D Machine Code)
// ============================================================================
* = $0301 "Manic Miner RAM (BASIC Stub + Machine Code)"

    basic_stub:
        .word !next_line+
        .word 10
        .byte $C5
        .text " 781"
        .byte $00
    !next_line:
        .word $0000

    jmp main

main:
    sei
    cld

    // Save caller Zero Page ($00-$4F = 80 bytes) for clean RTS to BASIC/Monitor
    ldx #$4F
!szp:
    lda $00,x
    sta sav_zp,x
    dex
    bpl !szp-

    // Zero game Zero Page ($00-$4F)
    lda #$00
    ldx #$4F
!czp:
    sta $00,x
    dex
    bpl !czp-

    // Init VIA: Port B = LCD data out, Port A = PA5-PA7 LCD out + PA0-PA4 Joystick IN!
    lda #$FF
    sta VIA_DDRB
    lda #$E0
    sta VIA_DDRA
    jsr lcd_init

    // Init VIC 40x25 Color Mode (C64/Spectrum mode, no mirror/cursor)
    stz VIC_BBC_MOD
    lda #COL_BLUE
    sta VIC_BORDER
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_WHITE
    sta VIC_FGCOL
    lda #$01
    sta VIC_CTRL
    lda #$01
    sta VIC_CMD

    // Upload ZX Spectrum bright 16-color RGB888 palette
    ldx #47
!pal:
    lda spec_palette,x
    sta VIC_PALETTE,x
    dex
    bpl !pal-

    // Upload custom 8x8 tile & sprite glyphs ($80-$9C)
    jsr load_custom_charset
    jsr hide_all_sprites

    // Init 6581 SID
    lda #$01
    sta ZP_MUS_ON
    jsr sid_init

    // Print serial boot banner
    ldx #<str_ser_boot
    ldy #>str_ser_boot
    jsr ser_putstr

    lda VIC_FRAME
    sta ZP_LAST_FR
    jsr enter_title

// ============================================================================
// Main 60 Hz Game Loop
// ============================================================================
main_loop:
    jsr wait_vsync
    inc ZP_TICK
    jsr read_joystick
    jsr sid_update

    lda ZP_STATE
    cmp #ST_TITLE;    beq !s_ti+
    cmp #ST_PLAY;     beq !s_pl+
    cmp #ST_DEAD;     beq !s_de+
    cmp #ST_CLEAR;    beq !s_cl+
    cmp #ST_GAMEOVER; beq !s_go+
    jmp update_victory

!s_ti:
    jsr update_title
    lda ZP_QUIT
    bne do_quit
    bra main_loop
!s_pl:
    jsr update_play
    bra main_loop
!s_de:
    jsr update_dead
    bra main_loop
!s_cl:
    jsr update_clear
    bra main_loop
!s_go:
    jsr update_gameover
    lda ZP_QUIT
    bne do_quit
    bra main_loop

wait_vsync:
    lda ZP_LAST_FR
!wv:
    cmp VIC_FRAME
    beq !wv-
    lda VIC_FRAME
    sta ZP_LAST_FR
    rts

// Clean Exit back to BASIC / Monitor
do_quit:
    ldx #$18
!dq_s:
    stz SID_V1_FL,x
    dex
    bpl !dq_s-
    jsr hide_all_sprites
    jsr lcd_clear
    lda #$01
    sta VIC_CMD
    ldx #$4F
!dq_z:
    lda sav_zp,x
    sta $00,x
    dex
    bpl !dq_z-
    cli
    rts

// ============================================================================
// Title Screen (ST_TITLE)
// ============================================================================
enter_title:
    lda #ST_TITLE
    sta ZP_STATE
    stz ZP_MUS_STEP
    stz ZP_MUS_TMR
    lda #COL_BLUE
    sta VIC_BORDER
    lda #$01
    sta VIC_CMD
    jsr hide_all_sprites

    // Top & bottom brick bars (rows 0 and 24)
    ldx #39
!tb:
    lda #G_WALL
    sta VIC_SCREEN,x
    sta VIC_SCREEN + 24*40,x
    lda #COL_RED
    sta VIC_COLOR,x
    sta VIC_COLOR + 24*40,x
    dex
    bpl !tb-

    // Big Title Header (Rows 3..6)
    lda #3; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_t1; ldy #>str_t1; lda #0; jsr draw_str_at
    lda #4; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_t2; ldy #>str_t2; lda #0; jsr draw_str_at
    lda #5; jsr set_row_ptrs
    lda #COL_MAGENTA; sta ZP_ATTR
    ldx #<str_t3; ldy #>str_t3; lda #0; jsr draw_str_at

    lda #7; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_t_sub; ldy #>str_t_sub; lda #6; jsr draw_str_at

    // Cavern selector & controls
    jsr draw_title_cav_sel

    lda #15; jsr set_row_ptrs
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_tc1; ldy #>str_tc1; lda #5; jsr draw_str_at
    lda #17; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_tc2; ldy #>str_tc2; lda #5; jsr draw_str_at
    lda #19; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_tc3; ldy #>str_tc3; lda #5; jsr draw_str_at
    lda #22; jsr set_row_ptrs
    lda #COL_MDGREY; sta ZP_ATTR
    ldx #<str_tcred; ldy #>str_tcred; lda #4; jsr draw_str_at

    // LCD Title
    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    ldx #<str_lcd_t0; ldy #>str_lcd_t0; jsr lcd_puts
    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_t1; ldy #>str_lcd_t1; jsr lcd_puts
    rts

draw_title_cav_sel:
    lda #12; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_t_cav; ldy #>str_t_cav; lda #9; jsr draw_str_at
    lda ZP_SEL_CAV
    inc
    ldy #25
    jsr print_dec2_row

    // Selected cavern name on Row 13
    lda #13; jsr set_row_ptrs
    lda #COL_LTBLUE; sta ZP_ATTR
    ldx ZP_SEL_CAV
    lda cav_name_lo,x; pha
    lda cav_name_hi,x; tay
    pla; tax
    lda #4
    jmp draw_str_at

update_title:
    // Animate Willy + Guardian marching across row 9 (py = 72)
    inc ZP_TBAT_X
    lda ZP_TBAT_X
    cmp #248
    bcc !ut_ok+
    lda #24
    sta ZP_TBAT_X
!ut_ok:
    sta VIC_SPRITES + 0*8 + SPR_X_LO
    stz VIC_SPRITES + 0*8 + SPR_X_HI
    lda #74
    sta VIC_SPRITES + 0*8 + SPR_Y
    lda ZP_TICK; and #$08; beq !ut_w0+
    lda #G_WILLY1; bra !ut_wg+
!ut_w0:
    lda #G_WILLY0
!ut_wg:
    sta VIC_SPRITES + 0*8 + SPR_GLYPH
    lda #COL_CYAN; sta VIC_SPRITES + 0*8 + SPR_COLOR
    lda #$03; sta VIC_SPRITES + 0*8 + SPR_FLAGS

    // Chasing Robot behind Willy
    lda ZP_TBAT_X
    sec; sbc #24
    bcs !ut_gx+
    lda #248
!ut_gx:
    sta VIC_SPRITES + 1*8 + SPR_X_LO
    stz VIC_SPRITES + 1*8 + SPR_X_HI
    lda #74; sta VIC_SPRITES + 1*8 + SPR_Y
    lda ZP_TICK; and #$08; beq !ut_g0+
    lda #G_GRD0B; bra !ut_gg+
!ut_g0:
    lda #G_GRD0A
!ut_gg:
    sta VIC_SPRITES + 1*8 + SPR_GLYPH
    lda #COL_YELLOW; sta VIC_SPRITES + 1*8 + SPR_COLOR
    lda #$03; sta VIC_SPRITES + 1*8 + SPR_FLAGS

    // Blink "PRESS SPACE TO PLAY!" on Row 10
    lda #10; jsr set_row_ptrs
    lda ZP_TICK; and #$10; bne !ut_b1+
    lda #COL_MDGREY; bra !ut_bc+
!ut_b1:
    lda #COL_WHITE
!ut_bc:
    sta ZP_ATTR
    ldx #<str_t_go; ldy #>str_t_go; lda #9; jsr draw_str_at

    jsr poll_key
    bcs !ut_has_k+
    // Also allow USB Gamepad / VIA Port A Joystick on Title screen (rising-edge)!
    lda ZP_JOY_PREV
    eor #$FF
    and ZP_JOY
    beq !ut_dn+
    tay
    and #JOY_FIRE;  bne !ut_start+
    tya
    and #JOY_LEFT;  bne !ut_prev+
    tya
    and #JOY_RIGHT; bne !ut_next+
    rts

!ut_has_k:
    cmp #'Q'; bne !ut_nq+
    lda #$01; sta ZP_QUIT; rts
!ut_nq:
    cmp #'M'; bne !ut_nm+
    jmp toggle_music
!ut_nm:
    cmp #' '; beq !ut_start+
    cmp #$0D; beq !ut_start+
    cmp #'A'; beq !ut_prev+
    cmp #'Z'; beq !ut_prev+
    cmp #$83; beq !ut_prev+
    cmp #'['; beq !ut_prev+
    cmp #'D'; beq !ut_next+
    cmp #'X'; beq !ut_next+
    cmp #$84; beq !ut_next+
    cmp #']'; beq !ut_next+
!ut_dn:
    rts

!ut_prev:
    lda ZP_SEL_CAV
    bne !ut_p1+
    lda #NUM_CAVERNS
!ut_p1:
    dec; sta ZP_SEL_CAV
    lda #SFX_KEY; jsr sfx_play
    jmp draw_title_cav_sel

!ut_next:
    inc ZP_SEL_CAV
    lda ZP_SEL_CAV
    cmp #NUM_CAVERNS
    bcc !ut_n1+
    stz ZP_SEL_CAV
!ut_n1:
    lda #SFX_KEY; jsr sfx_play
    jmp draw_title_cav_sel

!ut_start:
    stz ZP_SCR10_L
    stz ZP_SCR10_H
    lda #$03
    sta ZP_LIVES
    lda ZP_SEL_CAV
    sta ZP_CAV
    stz ZP_MUS_STEP
    stz ZP_MUS_TMR
    lda #SFX_UNLOCK; jsr sfx_play
    jmp load_cavern

// ============================================================================
// Load & Unpack RLE Cavern (ZP_CAV = 0..19)
// ============================================================================
load_cavern:
    lda #ST_PLAY
    sta ZP_STATE
    stz ZP_PORT_FL
    stz ZP_WALK_DIR
    stz ZP_WALK_TMR
    stz ZP_MOM_DIR
    stz ZP_MOM_TMR
    stz ZP_JUMPING
    stz ZP_FALLING
    stz ZP_FALL_DST
    stz ZP_WANIM
    stz ZP_AIR_SUB
    lda #$01
    sta ZP_WFACE                // Face right
    sta ZP_FIRE_LCK             // Ignore held Title-screen Fire until released
    lda #224                    // 28 * 8 = full air bar
    sta ZP_AIR

    // Theme colors
    ldx ZP_CAV
    lda cav_bdr_col,x; sta ZP_C_BDR; sta VIC_BORDER
    lda cav_flr_col,x; sta ZP_C_FLR
    lda cav_wal_col,x; sta ZP_C_WAL
    lda cav_nst_col,x; sta ZP_C_NST

    // Willy spawn coordinates
    lda cav_spw_x,x; sta ZP_WX
    lda cav_spw_y,x; sta ZP_WY

    // Clear VIC & hide sprites
    lda #$01
    sta VIC_CMD
    jsr hide_all_sprites

    // Unpack RLE map stream -> 512-byte CAVERN_MAP
    ldx ZP_CAV
    lda cav_rle_lo,x; sta ZP_PTR_L
    lda cav_rle_hi,x; sta ZP_PTR_H
    lda #<CAVERN_MAP; sta ZP_MAP_L
    lda #>CAVERN_MAP; sta ZP_MAP_H
    stz ZP_KEYS_L
    stz ZP_KEYS_T

!rle_lp:
    lda (ZP_PTR_L)
    beq !rle_dn+
    pha
    and #$0F
    sta ZP_TMP0                 // tile ID
    pla
    lsr; lsr; lsr; lsr
    tax                         // run count (1..15)
    inc ZP_PTR_L
    bne !rle_nc+
    inc ZP_PTR_H
!rle_nc:
!rle_wr:
    lda ZP_TMP0
    cmp #T_KEY
    bne !rle_nk+
    inc ZP_KEYS_L
    inc ZP_KEYS_T
!rle_nk:
    sta (ZP_MAP_L)
    inc ZP_MAP_L
    bne !rle_wc+
    inc ZP_MAP_H
!rle_wc:
    dex
    bne !rle_wr-
    bra !rle_lp-
!rle_dn:

    // Unpack Guardians for this cavern
    ldx ZP_CAV
    lda cav_grd_lo,x; sta ZP_PTR_L
    lda cav_grd_hi,x; sta ZP_PTR_H
    ldy #$00
    lda (ZP_PTR_L),y
    sta ZP_GCNT
    iny
    ldx #$00
!ug_lp:
    cpx ZP_GCNT
    bcs !ug_dn+
    lda (ZP_PTR_L),y; sta G_TYPE,x; iny
    lda (ZP_PTR_L),y; sta G_X,x;    iny
    lda (ZP_PTR_L),y; sta G_Y,x;    iny
    lda (ZP_PTR_L),y; sta G_MIN,x;  iny
    lda (ZP_PTR_L),y; sta G_MAX,x;  iny
    lda (ZP_PTR_L),y; sta G_DIR,x;  iny
    lda (ZP_PTR_L),y; sta G_SPD,x;  iny
    lda (ZP_PTR_L),y
    pha
    and #$0F; sta G_COL,x
    pla
    lsr; lsr; lsr; lsr
    asl                         // style * 2 -> glyph offset (0, 2, 4, 6)
    clc; adc #G_GRD0A
    sta G_GLYPH,x
    iny
    inx
    bra !ug_lp-
!ug_dn:

    jsr render_cavern_full
    jsr draw_hud_static
    jsr draw_hud_dynamic
    jsr update_sprites
    jmp update_lcd_game

// ============================================================================
// Render Complete 32x16 Cavern + Side Pillars on 40x25 VIC
// ============================================================================
render_cavern_full:
    // Row 0 top title strip
    lda #0; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_top_bar; ldy #>str_top_bar; lda #4; jsr draw_str_at
    lda ZP_CAV; inc
    ldy #34; jsr print_dec2_row

    // Draw rows 0..15 of cavern into VIC rows 1..16
    stz ZP_ROW
!rc_r:
    lda ZP_ROW
    clc; adc #CAV_SCR_Y0
    jsr set_row_ptrs

    // Left & right decorative cavern pillars (cols 0..3 and 36..39)
    ldy #0
!rc_pl:
    lda #G_PILLAR; sta (ZP_SCR_L),y
    lda #COL_DKGREY; sta (ZP_COL_L),y
    iny; cpy #4; bcc !rc_pl-
    ldy #36
!rc_pr:
    lda #G_PILLAR; sta (ZP_SCR_L),y
    lda #COL_DKGREY; sta (ZP_COL_L),y
    iny; cpy #40; bcc !rc_pr-

    // Compute CAVERN_MAP row pointer (CAVERN_MAP + row * 32)
    ldx ZP_ROW
    lda map_row_lo,x; sta ZP_MAP_L
    lda map_row_hi,x; sta ZP_MAP_H

    stz ZP_COL
!rc_c:
    ldy ZP_COL
    lda (ZP_MAP_L),y
    jsr tile_to_glyph_col       // Returns glyph in A, color in X
    pha
    lda ZP_COL; clc; adc #CAV_SCR_X0; tay
    pla
    sta (ZP_SCR_L),y
    txa
    sta (ZP_COL_L),y

    inc ZP_COL
    lda ZP_COL; cmp #CAV_W; bcc !rc_c-

    inc ZP_ROW
    lda ZP_ROW; cmp #CAV_H; bcc !rc_r-
    rts

// Map CAVERN_MAP byte A -> VIC glyph in A, color in X
tile_to_glyph_col:
    sta ZP_TMP3
    and #$0F
    beq !tg_air+
    cmp #T_WALL;    beq !tg_wal+
    cmp #T_FLOOR;   beq !tg_flr+
    cmp #T_CRUMBLE; beq !tg_crm+
    cmp #T_CONVL;   beq !tg_cvl+
    cmp #T_CONVR;   beq !tg_cvr+
    cmp #T_NASTY1;  beq !tg_n1+
    cmp #T_NASTY2;  beq !tg_n2+
    cmp #T_KEY;     beq !tg_key+
    // T_PORTAL
    lda ZP_PORT_FL
    beq !tg_plk+
    lda ZP_TICK; and #$04; beq !tg_po1+
    lda #G_PORTAL1; ldx #COL_CYAN; rts
!tg_po1:
    lda #G_PORTAL1; ldx #COL_WHITE; rts
!tg_plk:
    lda #G_PORTAL0; ldx #COL_MDGREY; rts
!tg_air: lda #' ';     ldx #COL_BLACK;   rts
!tg_wal: lda #G_WALL;  ldx ZP_C_WAL;     rts
!tg_flr: lda #G_FLOOR; ldx ZP_C_FLR;     rts
!tg_crm:
    lda ZP_TMP3
    lsr; lsr; lsr; lsr          // Decay stage 0..3
    clc; adc #G_CRUMB0
    ldx #COL_ORANGE
    rts
!tg_cvl:
    lda ZP_TICK; and #$04; beq !cl0+
    lda #G_CONVL1; ldx #COL_YELLOW; rts
!cl0:
    lda #G_CONVL0; ldx #COL_YELLOW; rts
!tg_cvr:
    lda ZP_TICK; and #$04; beq !cr0+
    lda #G_CONVR1; ldx #COL_YELLOW; rts
!cr0:
    lda #G_CONVR0; ldx #COL_YELLOW; rts
!tg_n1: lda #G_NASTY1; ldx ZP_C_NST;     rts
!tg_n2: lda #G_NASTY2; ldx #COL_LTRED;   rts
!tg_key:
    lda ZP_TICK; and #$08; beq !tk0+
    lda #G_KEY1; ldx #COL_YELLOW; rts
!tk0:
    lda #G_KEY0; ldx #COL_WHITE;  rts

// Redraw a single tile (X=col 0..31, Y=row 0..15) onto VIC screen
redraw_tile_xy:
    stx ZP_TMP0
    sty ZP_TMP1
    lda map_row_lo,y; sta ZP_MAP_L
    lda map_row_hi,y; sta ZP_MAP_H
    ldy ZP_TMP0
    lda (ZP_MAP_L),y
    jsr tile_to_glyph_col       // A=glyph, X=color
    pha
    phx
    lda ZP_TMP1; clc; adc #CAV_SCR_Y0
    jsr set_row_ptrs
    lda ZP_TMP0; clc; adc #CAV_SCR_X0
    tay
    plx
    pla
    sta (ZP_SCR_L),y
    txa
    sta (ZP_COL_L),y
    rts

// ============================================================================
// Classic Spectrum Bottom HUD (Rows 17..24)
// ============================================================================
draw_hud_static:
    // Row 17: Cavern Name Banner (centered 32 chars in bright Yellow on Black)
    lda #17; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx ZP_CAV
    lda cav_name_lo,x; pha
    lda cav_name_hi,x; tay
    pla; tax
    lda #4; jsr draw_str_at

    // Row 18: "AIR" label
    lda #18; jsr set_row_ptrs
    lda #COL_LTRED; sta ZP_ATTR
    ldx #<str_air; ldy #>str_air; lda #4; jsr draw_str_at

    // Row 20: HIGH SCORE & SCORE labels
    lda #20; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_hiscr; ldy #>str_hiscr; lda #4; jsr draw_str_at
    ldx #<str_score; ldy #>str_score; lda #24; jsr draw_str_at

    // Row 22: KEYS & LIVES labels
    lda #22; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_lives; ldy #>str_lives; lda #4; jsr draw_str_at
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_keys; ldy #>str_keys; lda #24; jsr draw_str_at

    // Row 24: Controls hint
    lda #24; jsr set_row_ptrs
    lda #COL_MDGREY; sta ZP_ATTR
    ldx #<str_play_ctl; ldy #>str_play_ctl; lda #0; jmp draw_str_at

draw_hud_dynamic:
    // Update AIR bar (Row 18, cols 8..35 = 28 chars, length = ZP_AIR >> 3)
    lda #18; jsr set_row_ptrs
    lda ZP_AIR
    lsr; lsr; lsr               // 0..28 filled bars
    sta ZP_TMP0
    ldy #8
    ldx #0
!ab_lp:
    cpx ZP_TMP0
    bcs !ab_sp+
    lda #G_AIRBAR; sta (ZP_SCR_L),y
    // Color: first 8 bars Red, rest Green/Cyan!
    cpx #8; bcc !ab_r+
    lda #COL_LTGREEN; bra !ab_c+
!ab_r:
    lda #COL_RED
!ab_c:
    sta (ZP_COL_L),y
    bra !ab_nx+
!ab_sp:
    lda #' '; sta (ZP_SCR_L),y
    lda #COL_BLACK; sta (ZP_COL_L),y
!ab_nx:
    iny; inx; cpx #28; bcc !ab_lp-

    // High Score & Score (Row 20)
    lda #20; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_HISCR_L; sta ZP_DEC_L
    lda ZP_HISCR_H; sta ZP_DEC_H
    ldy #15; jsr print_score6
    lda ZP_SCR10_L; sta ZP_DEC_L
    lda ZP_SCR10_H; sta ZP_DEC_H
    ldy #30; jsr print_score6

    // Lives icons & Keys remaining (Row 22)
    lda #22; jsr set_row_ptrs
    ldy #11
    ldx #0
!lv_lp:
    cpx ZP_LIVES
    bcs !lv_sp+
    lda #G_WILLY0; sta (ZP_SCR_L),y
    lda #COL_CYAN; sta (ZP_COL_L),y
    bra !lv_nx+
!lv_sp:
    lda #' '; sta (ZP_SCR_L),y
!lv_nx:
    iny; iny; inx; cpx #5; bcc !lv_lp-

    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_KEYS_L; clc; adc #'0'
    ldy #30; sta (ZP_SCR_L),y
    lda ZP_ATTR; sta (ZP_COL_L),y
    lda #'/'; iny; sta (ZP_SCR_L),y
    lda ZP_ATTR; sta (ZP_COL_L),y
    lda ZP_KEYS_T; clc; adc #'0'
    iny; sta (ZP_SCR_L),y
    lda ZP_ATTR; sta (ZP_COL_L),y
    rts

// ============================================================================
// Gameplay Update (ST_PLAY — 60 Hz)
// ============================================================================
update_play:
    // 1. Poll ACIA keyboard
    jsr poll_key
    bcc !up_noin+
    sta ZP_KEY_IN

    cmp #$1B                    // ESC -> Title Screen
    bne !up_nr+
    jmp enter_title
!up_nr:
    cmp #'R'
    bne !up_nm+
    jmp load_cavern
!up_nm:
    cmp #'M'
    bne !up_nx+
    jsr toggle_music
    bra !up_noin+
!up_nx:
    cmp #']'
    bne !up_np+
    inc ZP_CAV
    lda ZP_CAV; cmp #NUM_CAVERNS; bcc !up_sk+; stz ZP_CAV
!up_sk:
    jmp load_cavern
!up_np:
    cmp #'['
    bne !up_ctrl+
    lda ZP_CAV; bne !up_p1+; lda #NUM_CAVERNS
!up_p1:
    dec; sta ZP_CAV
    jmp load_cavern

!up_ctrl:
    jsr handle_willy_key

!up_noin:
    // 2. Drain AIR timer (1 unit every 16 frames -> ~60s per cavern!)
    inc ZP_AIR_SUB
    lda ZP_AIR_SUB
    and #$0F
    bne !up_phy+
    lda ZP_AIR
    beq !up_noair+
    dec ZP_AIR
    jsr draw_hud_dynamic
    jsr update_lcd_game
    bra !up_phy+
!up_noair:
    jmp trigger_death

!up_phy:
    // 3. Update Miner Willy physics & tile collisions
    jsr update_willy
    lda ZP_STATE
    cmp #ST_PLAY
    beq !up_grd+
    rts                         // Died or cleared cavern!

!up_grd:
    // 4. Update Guardians & check Willy vs Guardian hitbox
    jsr update_guardians
    lda ZP_STATE
    cmp #ST_PLAY
    beq !up_anm+
    rts

!up_anm:
    // 5. Animate conveyors, keys, and open portal every 4 frames
    lda ZP_TICK
    and #$03
    bne !up_spr+
    jsr animate_cavern_tiles

!up_spr:
    jmp update_sprites

// ----------------------------------------------------------------------------
// Handle Movement & Jump Keys (Serial-Friendly + Classic Parabolic Jumps!)
// ----------------------------------------------------------------------------
handle_willy_key:
    // If live VIA Port A Joystick is currently active, let VIA handle walk/jump cleanly
    // (zero coasting / zero double-speed) while keeping Q/E direct jumps available!
    lda ZP_JOY
    beq !hwk_all+
    lda ZP_KEY_IN
    cmp #'Q'; beq !wk_jl+
    cmp #'E'; beq !wk_jr+
    rts
!hwk_all:
    lda ZP_KEY_IN
    // Walk Left: A / Z / Left Arrow / J
    cmp #'A'; beq !wk_l+
    cmp #'Z'; beq !wk_l+
    cmp #$83; beq !wk_l+
    cmp #'J'; beq !wk_l+
    // Walk Right: D / X / Right Arrow / L
    cmp #'D'; beq !wk_r+
    cmp #'X'; beq !wk_r+
    cmp #$84; beq !wk_r+
    cmp #'L'; beq !wk_r+
    // Stop Walk: S / Down Arrow
    cmp #'S'; beq !wk_s+
    cmp #$82; beq !wk_s+
    // Direct Jump Left: Q
    cmp #'Q'; beq !wk_jl+
    // Direct Jump Right: E
    cmp #'E'; beq !wk_jr+
    // Jump Straight Up: W / P / Up Arrow
    cmp #'W'; beq !wk_ju+
    cmp #'P'; beq !wk_ju+
    cmp #$81; beq !wk_ju+
    // Context Jump: SPACE (uses recent walk momentum or straight up!)
    cmp #' '; beq !wk_sp+
    rts

!wk_l:
    stz ZP_WFACE
    lda #$01; sta ZP_WALK_DIR; sta ZP_MOM_DIR
    lda #$04; sta ZP_WALK_TMR
    lda #$0C; sta ZP_MOM_TMR
    rts
!wk_r:
    lda #$01; sta ZP_WFACE
    lda #$02; sta ZP_WALK_DIR; sta ZP_MOM_DIR
    lda #$04; sta ZP_WALK_TMR
    lda #$0C; sta ZP_MOM_TMR
    rts
!wk_s:
    stz ZP_WALK_TMR
    stz ZP_MOM_TMR
    rts

!wk_jl:
    lda ZP_JUMPING; ora ZP_FALLING; bne !wk_dn+
    stz ZP_WFACE
    lda #$FE                    // -2 px/frame
    bra !wk_do_j+
!wk_jr:
    lda ZP_JUMPING; ora ZP_FALLING; bne !wk_dn+
    lda #$01; sta ZP_WFACE
    lda #$02                    // +2 px/frame
    bra !wk_do_j+
!wk_ju:
    lda ZP_JUMPING; ora ZP_FALLING; bne !wk_dn+
    lda #$00
    bra !wk_do_j+
!wk_sp:
    lda ZP_JUMPING; ora ZP_FALLING; bne !wk_dn+
    lda ZP_MOM_TMR
    beq !wk_ju-
    lda ZP_MOM_DIR
    cmp #$01; beq !wk_jl-
    bra !wk_jr-

!wk_do_j:
    sta ZP_JUMP_DX
    lda #$01; sta ZP_JUMPING
    stz ZP_JUMP_IDX
    stz ZP_WALK_TMR
    stz ZP_FALL_DST
    lda #SFX_JUMP
    jmp sfx_play
!wk_dn:
    rts

// ----------------------------------------------------------------------------
// Miner Willy Physics Step (60 Hz)
// ----------------------------------------------------------------------------
update_willy:
    // Tick momentum grace window
    lda ZP_MOM_TMR
    beq !uw_j+
    dec ZP_MOM_TMR

!uw_j:
    lda ZP_JUMPING
    beq !uw_f+
    jmp step_willy_jump

!uw_f:
    lda ZP_FALLING
    beq !uw_g+
    jmp step_willy_fall

!uw_g:
    // --- Grounded State ---
    // 0. Live VIA Port A Virtual Joystick (true simultaneous Left/Right + Fire!)
    lda ZP_JOY
    and #(JOY_FIRE | JOY_UP)
    bne !uw_chk_flk+
    stz ZP_FIRE_LCK             // Fire/Up released -> unlock jumping
    bra !uw_jwalk+
!uw_chk_flk:
    lda ZP_FIRE_LCK
    bne !uw_jwalk+
    // Launch instant jump (diagonal if Left or Right is ALSO held!)
    lda ZP_JOY
    and #JOY_LEFT
    beq !uw_jrj+
    stz ZP_WFACE
    lda #$FE                    // Simultaneous Left + Jump!
    bra !uw_ljmp+
!uw_jrj:
    lda ZP_JOY
    and #JOY_RIGHT
    beq !uw_juj+
    lda #$01; sta ZP_WFACE
    lda #$02                    // Simultaneous Right + Jump!
    bra !uw_ljmp+
!uw_juj:
    lda #$00                    // Straight Up Jump!
!uw_ljmp:
    sta ZP_JUMP_DX
    lda #$01; sta ZP_JUMPING
    stz ZP_JUMP_IDX
    stz ZP_WALK_TMR
    stz ZP_FALL_DST
    lda #SFX_JUMP; jsr sfx_play
    jmp step_willy_jump

!uw_jwalk:
    // Smooth 60 Hz held walk on VIA Joystick (stops immediately on release!)
    lda ZP_JOY
    and #JOY_LEFT
    beq !uw_jwr+
    stz ZP_WFACE
    stz ZP_WALK_TMR
    inc ZP_WANIM
    lda #$FE; jsr move_willy_x
    bra !uw_conv+
!uw_jwr:
    lda ZP_JOY
    and #JOY_RIGHT
    beq !uw_serwalk+
    lda #$01; sta ZP_WFACE
    stz ZP_WALK_TMR
    inc ZP_WANIM
    lda #$02; jsr move_willy_x
    bra !uw_conv+

!uw_serwalk:
    // 1. Serial ACIA fallback walk step (for serial-only setups without joystick)
    lda ZP_WALK_TMR
    beq !uw_conv+
    dec ZP_WALK_TMR
    inc ZP_WANIM
    lda ZP_WALK_DIR
    cmp #$01
    bne !uw_wr+
    lda #$FE; jsr move_willy_x
    bra !uw_conv+
!uw_wr:
    lda #$02; jsr move_willy_x

!uw_conv:
    // 2. Check standing tiles directly under feet (Y = WY + 16)
    jsr check_feet_support      // Returns A = combined support flags (b0=solid, b1=convL, b2=convR, b3=crumble)
    and #$01
    bne !uw_sup+
    // No floor beneath Willy -> begin free fall!
    lda #$01; sta ZP_FALLING
    stz ZP_FALL_DST
    jmp check_willy_hazards

!uw_sup:
    // Conveyor Left pushes -1 px/frame
    lda ZP_TMP2
    and #$02
    beq !uw_cr+
    lda #$FF; jsr move_willy_x
    bra !uw_crm+
!uw_cr:
    lda ZP_TMP2
    and #$04
    beq !uw_crm+
    lda #$01; jsr move_willy_x

!uw_crm:
    // Crumbling floor decay every 4 frames while standing on it!
    lda ZP_TMP2
    and #$08
    beq !uw_hz+
    inc ZP_CRUMB_TK
    lda ZP_CRUMB_TK
    and #$03
    bne !uw_hz+
    jsr decay_feet_crumble

!uw_hz:
    jmp check_willy_hazards

// --- Mid-Jump Arc ---
step_willy_jump:
    // 1. Horizontal jump drift
    lda ZP_JUMP_DX
    beq !sj_y+
    jsr move_willy_x
!sj_y:
    ldx ZP_JUMP_IDX
    lda jump_dy,x
    bmi !sj_up+
    bne !sj_dn0+
    jmp !sj_nx+
!sj_dn0:

    // Downward half of jump arc (+dy)
    clc; adc ZP_WY
    sta ZP_TMP0                 // candidate new Y
    // Check if crossing or hitting an 8px tile boundary onto solid ground
    lda ZP_WY; lsr; lsr; lsr; sta ZP_TMP1       // old tile row
    lda ZP_TMP0; lsr; lsr; lsr
    cmp ZP_TMP1
    beq !sj_mv2+                // same tile row -> load ZP_TMP0 and store!
    // Crossed a row boundary: snap test at (old_row + 1) * 8
    lda ZP_TMP1; inc; asl; asl; asl
    sta ZP_WY
    jsr check_feet_support
    and #$01
    beq !sj_mv2+
    // Landed safely from jump!
    stz ZP_JUMPING
    stz ZP_FALL_DST
    jmp check_willy_hazards
!sj_mv2:
    lda ZP_TMP0
!sj_mv:
    sta ZP_WY
    bra !sj_nx+

!sj_up:
    // Rising half of jump arc (-dy)
    clc; adc ZP_WY
    bpl !sj_u1+
    lda #$00
!sj_u1:
    sta ZP_TMP0
    // Check head bonk against T_WALL at top of Willy (Y = ZP_TMP0)
    lda ZP_WX; clc; adc #3; lsr; lsr; lsr; tax
    lda ZP_TMP0; lsr; lsr; lsr; tay
    jsr get_tile_xy
    and #$0F
    cmp #T_WALL; beq !sj_bonk+
    lda ZP_WX; clc; adc #12; lsr; lsr; lsr; tax
    lda ZP_TMP0; lsr; lsr; lsr; tay
    jsr get_tile_xy
    and #$0F
    cmp #T_WALL; beq !sj_bonk+
    lda ZP_TMP0
    sta ZP_WY
    bra !sj_nx+

!sj_bonk:
    // Bonked head -> snap & begin fall
    lda ZP_WY; and #$F8; sta ZP_WY
    stz ZP_JUMPING
    lda #$01; sta ZP_FALLING
    stz ZP_FALL_DST
    jmp check_willy_hazards

!sj_nx:
    inc ZP_JUMP_IDX
    lda ZP_JUMP_IDX
    cmp #18
    bcc !sj_dn+
    stz ZP_JUMPING
    lda #$01; sta ZP_FALLING
    stz ZP_FALL_DST
!sj_dn:
    jmp check_willy_hazards

// --- Free Fall ---
step_willy_fall:
    lda ZP_FALL_DST
    clc; adc #$03
    bcc !sf_c+; lda #$FF
!sf_c:
    sta ZP_FALL_DST

    lda ZP_WY; clc; adc #$03
    cmp #112; bcc !sf_y+; lda #112
!sf_y:
    sta ZP_TMP0
    lda ZP_WY; lsr; lsr; lsr; sta ZP_TMP1
    lda ZP_TMP0; lsr; lsr; lsr
    cmp ZP_TMP1
    beq !sf_mv2+                // same tile row -> load ZP_TMP0 and store!
    lda ZP_TMP1; inc; asl; asl; asl
    sta ZP_WY
    jsr check_feet_support
    and #$01
    beq !sf_mv2+
    // Landed! Check classic Manic Miner fatal fall distance (> 38 px = ~4.75 tiles)
    stz ZP_FALLING
    lda ZP_FALL_DST
    cmp #39
    bcc !sf_ok+
    jmp trigger_death
!sf_ok:
    stz ZP_FALL_DST
    jmp check_willy_hazards
!sf_mv2:
    lda ZP_TMP0
!sf_mv:
    sta ZP_WY
    jmp check_willy_hazards

// Move Willy horizontally by signed delta A (-2..-1 or +1..+2), blocked by T_WALL
move_willy_x:
    clc; adc ZP_WX
    cmp #8;   bcc !mwx_no+      // Left wall at col 0 (px 0..7)
    cmp #233; bcs !mwx_no+      // Right wall at col 31 (px 248..255)
    sta ZP_TMP0                 // candidate X
    // Check both vertical halves (WY+2 and WY+13) at leading edge
    lda ZP_TMP0; cmp ZP_WX; bcc !mwx_l+
    // Moving right -> check X + 13
    lda ZP_TMP0; clc; adc #13; bra !mwx_c+
!mwx_l:
    // Moving left -> check X + 2
    lda ZP_TMP0; clc; adc #2
!mwx_c:
    lsr; lsr; lsr; sta ZP_TMP1  // tile col
    tax
    lda ZP_WY; clc; adc #2; lsr; lsr; lsr; tay
    jsr get_tile_xy
    and #$0F; cmp #T_WALL; beq !mwx_no+
    ldx ZP_TMP1
    lda ZP_WY; clc; adc #13; lsr; lsr; lsr; tay
    jsr get_tile_xy
    and #$0F; cmp #T_WALL; beq !mwx_no+
    lda ZP_TMP0
    sta ZP_WX
!mwx_no:
    rts

// Check the 2 tiles under Willy's feet -> bitmask in A & ZP_TMP2:
//   b0=solid, b1=convL, b2=convR, b3=crumble
check_feet_support:
    stz ZP_TMP2
    lda ZP_WY; clc; adc #16
    cmp #128; bcc !cfs_r+
    lda #$01; sta ZP_TMP2; rts
!cfs_r:
    lsr; lsr; lsr
    sta ZP_ROW
    // Left foot (WX + 3)
    lda ZP_WX; clc; adc #3; lsr; lsr; lsr; tax
    ldy ZP_ROW
    jsr !cfs_one+
    // Right foot (WX + 12)
    lda ZP_WX; clc; adc #12; lsr; lsr; lsr; tax
    ldy ZP_ROW
    jsr !cfs_one+
    lda ZP_TMP2
    rts

!cfs_one:
    jsr get_tile_xy
    and #$0F
    cmp #T_WALL;    beq !c_sol+
    cmp #T_FLOOR;   beq !c_sol+
    cmp #T_CRUMBLE; beq !c_crm+
    cmp #T_CONVL;   beq !c_cvl+
    cmp #T_CONVR;   beq !c_cvr+
    rts
!c_sol: lda ZP_TMP2; ora #$01; sta ZP_TMP2; rts
!c_cvl: lda ZP_TMP2; ora #$03; sta ZP_TMP2; rts
!c_cvr: lda ZP_TMP2; ora #$05; sta ZP_TMP2; rts
!c_crm: lda ZP_TMP2; ora #$09; sta ZP_TMP2; rts

// Decay any crumbling tile directly beneath Willy's feet
decay_feet_crumble:
    lda ZP_WY; clc; adc #16; lsr; lsr; lsr; sta ZP_ROW
    lda ZP_WX; clc; adc #3; lsr; lsr; lsr; sta ZP_COL
    jsr !dfc_one+
    lda ZP_WX; clc; adc #12; lsr; lsr; lsr
    cmp ZP_COL; beq !dfc_dn+
    sta ZP_COL
    jsr !dfc_one+
!dfc_dn:
    rts

!dfc_one:
    ldx ZP_COL; ldy ZP_ROW
    jsr get_tile_xy
    pha
    and #$0F
    cmp #T_CRUMBLE
    beq !dfc_hit+
    pla; rts
!dfc_hit:
    pla
    clc; adc #$10               // Increment high-nibble decay (0->1->2->3->4)
    cmp #$40
    bcc !dfc_st+
    lda #T_AIR                  // Collapsed completely!
    pha
    lda #SFX_CRUMBLE; jsr sfx_play
    pla
!dfc_st:
    ldx ZP_COL; ldy ZP_ROW
    jsr set_tile_xy
    ldx ZP_COL; ldy ZP_ROW
    jmp redraw_tile_xy

// Check 4 inner-body sample points of Willy for Keys, Nasties, and Open Portal
check_willy_hazards:
    // Point 1: (WX+3, WY+3)
    lda ZP_WX; clc; adc #3;  sta ZP_HIT_X
    lda ZP_WY; clc; adc #3;  sta ZP_HIT_Y
    jsr !cwh_pt+
    lda ZP_STATE; cmp #ST_PLAY; bne !cwh_ret+
    // Point 2: (WX+12, WY+3)
    lda ZP_WX; clc; adc #12; sta ZP_HIT_X
    jsr !cwh_pt+
    lda ZP_STATE; cmp #ST_PLAY; bne !cwh_ret+
    // Point 3: (WX+3, WY+13)
    lda ZP_WX; clc; adc #3;  sta ZP_HIT_X
    lda ZP_WY; clc; adc #13; sta ZP_HIT_Y
    jsr !cwh_pt+
    lda ZP_STATE; cmp #ST_PLAY; bne !cwh_ret+
    // Point 4: (WX+12, WY+13)
    lda ZP_WX; clc; adc #12; sta ZP_HIT_X
    jsr !cwh_pt+
!cwh_ret:
    rts

!cwh_pt:
    lda ZP_HIT_X; lsr; lsr; lsr; sta ZP_COL; tax
    lda ZP_HIT_Y; lsr; lsr; lsr; sta ZP_ROW; tay
    jsr get_tile_xy
    and #$0F
    cmp #T_KEY;    beq !cwh_key+
    cmp #T_NASTY1; beq !cwh_die+
    cmp #T_NASTY2; beq !cwh_die+
    cmp #T_PORTAL; beq !cwh_prt+
    rts

!cwh_die:
    jmp trigger_death

!cwh_prt:
    lda ZP_KEYS_L
    bne !cwh_ok+
    jmp trigger_clear
!cwh_ok:
    rts

!cwh_key:
    // Collect key! Clear tile to T_AIR, +100 pts (add 10 to ZP_SCR10)
    lda #T_AIR
    ldx ZP_COL; ldy ZP_ROW
    jsr set_tile_xy
    ldx ZP_COL; ldy ZP_ROW
    jsr redraw_tile_xy

    lda #10; jsr add_score10
    dec ZP_KEYS_L
    bne !ck_snd+
    lda #$01; sta ZP_PORT_FL
    lda #SFX_UNLOCK; jsr sfx_play
    jsr animate_cavern_tiles
    bra !ck_hud+
!ck_snd:
    lda #SFX_KEY; jsr sfx_play
!ck_hud:
    jsr draw_hud_dynamic
    jmp update_lcd_game

// ============================================================================
// Guardians Patrol & Collision Check (Up to 7 Hardware Sprites!)
// ============================================================================
update_guardians:
    ldx #$00
!ug_lp:
    cpx ZP_GCNT
    bcc !ug_go+
    rts
!ug_go:
    lda G_TYPE,x
    bne !ug_v+

    // --- Horizontal Guardian ---
    lda G_DIR,x
    bne !ug_hl+
    lda G_X,x; clc; adc G_SPD,x; sta G_X,x
    cmp G_MAX,x; bcc !ug_hit+
    lda #$01; sta G_DIR,x
    bra !ug_hit+
!ug_hl:
    lda G_X,x; sec; sbc G_SPD,x; sta G_X,x
    cmp G_MIN,x; bcs !ug_hit+
    stz G_DIR,x
    bra !ug_hit+

!ug_v:
    // --- Vertical Guardian ---
    lda G_DIR,x
    bne !ug_vu+
    lda G_Y,x; clc; adc G_SPD,x; sta G_Y,x
    cmp G_MAX,x; bcc !ug_hit+
    lda #$01; sta G_DIR,x
    bra !ug_hit+
!ug_vu:
    lda G_Y,x; sec; sbc G_SPD,x; sta G_Y,x
    cmp G_MIN,x; bcs !ug_hit+
    stz G_DIR,x

!ug_hit:
    // Fair 11x11 collision box with Willy: |WX - G_X| < 11 && |WY - G_Y| < 11
    lda ZP_WX; sec; sbc G_X,x
    bpl !uh_x+; eor #$FF; inc
!uh_x:
    cmp #11; bcs !ug_nx+
    lda ZP_WY; sec; sbc G_Y,x
    bpl !uh_y+; eor #$FF; inc
!uh_y:
    cmp #11; bcs !ug_nx+
    jmp trigger_death

!ug_nx:
    inx
    jmp !ug_lp-

// ============================================================================
// Animate Conveyor Treads, Flashing Keys & Open Portal Tiles
// ============================================================================
animate_cavern_tiles:
    stz ZP_ROW
!at_r:
    ldx ZP_ROW
    lda map_row_lo,x; sta ZP_MAP_L
    lda map_row_hi,x; sta ZP_MAP_H
    stz ZP_COL
!at_c:
    ldy ZP_COL
    lda (ZP_MAP_L),y
    and #$0F
    cmp #T_CONVL;  beq !at_do+
    cmp #T_CONVR;  beq !at_do+
    cmp #T_KEY;    beq !at_do+
    cmp #T_PORTAL; beq !at_do+
    bra !at_nx+
!at_do:
    ldx ZP_COL; ldy ZP_ROW
    jsr redraw_tile_xy
!at_nx:
    inc ZP_COL; lda ZP_COL; cmp #CAV_W; bcc !at_c-
    inc ZP_ROW; lda ZP_ROW; cmp #CAV_H; bcc !at_r-
    rts

// ============================================================================
// Sync Hardware VIC Sprites (Sprite 0 = Willy, Sprites 1..7 = Guardians)
// ============================================================================
update_sprites:
    // --- Sprite 0: Miner Willy ---
    lda ZP_WX
    clc; adc #CAV_PX_X0
    sta VIC_SPRITES + 0*8 + SPR_X_LO
    lda #$00; adc #$00
    sta VIC_SPRITES + 0*8 + SPR_X_HI

    lda ZP_WY
    clc; adc #CAV_PX_Y0
    sta VIC_SPRITES + 0*8 + SPR_Y

    lda ZP_JUMPING; ora ZP_FALLING
    bne !us_wj+
    lda ZP_WANIM; and #$04; beq !us_w0+
    lda #G_WILLY1; bra !us_wg+
!us_w0:
    lda #G_WILLY0; bra !us_wg+
!us_wj:
    lda #G_WILLYJ
!us_wg:
    sta VIC_SPRITES + 0*8 + SPR_GLYPH
    lda #COL_WHITE
    sta VIC_SPRITES + 0*8 + SPR_COLOR
    lda ZP_WFACE
    bne !us_wr+
    lda #$07                    // EN + 2x + FLIP_H (facing left)
    bra !us_wf+
!us_wr:
    lda #$03                    // EN + 2x (facing right)
!us_wf:
    sta VIC_SPRITES + 0*8 + SPR_FLAGS

    // --- Sprites 1..7: Guardians ---
    ldx #$00
!us_gl:
    cpx #MAX_GUARDS
    bcs !us_dn+
    txa; inc                    // Sprite slot 1..7
    asl; asl; asl               // * 8 bytes
    tay
    cpx ZP_GCNT
    bcs !us_off+

    lda G_X,x; clc; adc #CAV_PX_X0
    sta VIC_SPRITES + SPR_X_LO,y
    lda #$00; adc #$00
    sta VIC_SPRITES + SPR_X_HI,y

    lda G_Y,x; clc; adc #CAV_PX_Y0
    sta VIC_SPRITES + SPR_Y,y

    lda ZP_TICK; and #$08; beq !us_ga+
    lda G_GLYPH,x; inc; bra !us_gg+
!us_ga:
    lda G_GLYPH,x
!us_gg:
    sta VIC_SPRITES + SPR_GLYPH,y
    lda G_COL,x
    sta VIC_SPRITES + SPR_COLOR,y
    lda G_DIR,x
    beq !us_gr+
    lda #$07; bra !us_gf+
!us_gr:
    lda #$03
!us_gf:
    sta VIC_SPRITES + SPR_FLAGS,y
    bra !us_gn+

!us_off:
    lda #$00
    sta VIC_SPRITES + SPR_FLAGS,y
!us_gn:
    inx
    bra !us_gl-
!us_dn:
    rts

// ============================================================================
// Death, Cavern Clear, Game Over & Victory States
// ============================================================================
trigger_death:
    lda #ST_DEAD
    sta ZP_STATE
    lda #40
    sta ZP_ST_TMR
    lda #SFX_DIE
    jmp sfx_play

update_dead:
    // Classic Spectrum border flash on death!
    lda ZP_TICK; and #$07; sta VIC_BORDER
    dec ZP_ST_TMR
    bne !ud_dn+
    lda ZP_LIVES
    beq !ud_go+
    dec ZP_LIVES
    beq !ud_go+
    jmp load_cavern
!ud_go:
    jmp enter_gameover
!ud_dn:
    rts

trigger_clear:
    lda #ST_CLEAR
    sta ZP_STATE
    lda #50
    sta ZP_ST_TMR
    // Air bonus: add ZP_AIR / 2 to SCR10 (+5 pts per unit of remaining air!)
    lda ZP_AIR
    lsr
    jsr add_score10
    jsr draw_hud_dynamic
    lda #SFX_CLEAR
    jsr sfx_play

    lda #9; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_cleared; ldy #>str_cleared; lda #9; jmp draw_str_at

update_clear:
    lda ZP_TICK; and #$07; sta VIC_BORDER
    dec ZP_ST_TMR
    bne !uc_dn+
    inc ZP_CAV
    lda ZP_CAV
    cmp #NUM_CAVERNS
    bcc !uc_nx+
    jmp enter_victory
!uc_nx:
    jmp load_cavern
!uc_dn:
    rts

enter_gameover:
    lda #ST_GAMEOVER
    sta ZP_STATE
    lda #COL_RED; sta VIC_BORDER
    lda #$01; sta VIC_CMD
    jsr hide_all_sprites
    lda #8; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_go1; ldy #>str_go1; lda #10; jsr draw_str_at
    lda #11; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_go2; ldy #>str_go2; lda #8; jsr draw_str_at
    lda #14; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_go3; ldy #>str_go3; lda #6; jmp draw_str_at

update_gameover:
    lda ZP_JOY_PREV; eor #$FF; and ZP_JOY
    and #JOY_FIRE; bne !ug_ti+
    jsr poll_key
    bcc !ug_r+
    cmp #'Q'; bne !ug_nq+
    lda #$01; sta ZP_QUIT; rts
!ug_nq:
    cmp #' '; beq !ug_ti+
    cmp #$0D; beq !ug_ti+
!ug_r:
    rts
!ug_ti:
    jmp enter_title

enter_victory:
    lda #ST_VICTORY
    sta ZP_STATE
    lda #COL_GREEN; sta VIC_BORDER
    lda #$01; sta VIC_CMD
    jsr hide_all_sprites
    lda #7; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_vic1; ldy #>str_vic1; lda #5; jsr draw_str_at
    lda #10; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_vic2; ldy #>str_vic2; lda #5; jsr draw_str_at
    lda #14; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_go3; ldy #>str_go3; lda #6; jmp draw_str_at

update_victory:
    lda ZP_JOY_PREV; eor #$FF; and ZP_JOY
    and #JOY_FIRE; bne !uv_ti+
    jsr poll_key
    bcc !uv_r+
    cmp #' '; beq !uv_ti+
    cmp #$0D; beq !uv_ti+
    cmp #'Q'; beq !uv_ti+
!uv_r:
    rts
!uv_ti:
    jmp enter_title

// Read active-low VIA Port A Virtual Joystick ($600F) -> active-HIGH ZP_JOY
read_joystick:
    lda ZP_JOY
    sta ZP_JOY_PREV
    lda VIA_ORA_NH
    eor #$FF
    and #$1F
    sta ZP_JOY
    rts

// ============================================================================
// Score, Tile & VIC Helper Subroutines
// ============================================================================
// Add A to 16-bit ZP_SCR10 and update ZP_HISCR if exceeded
add_score10:
    clc; adc ZP_SCR10_L; sta ZP_SCR10_L
    bcc !as_hi+
    inc ZP_SCR10_H
!as_hi:
    lda ZP_SCR10_H; cmp ZP_HISCR_H; bcc !as_dn+; bne !as_up+
    lda ZP_SCR10_L; cmp ZP_HISCR_L; bcc !as_dn+
!as_up:
    lda ZP_SCR10_L; sta ZP_HISCR_L
    lda ZP_SCR10_H; sta ZP_HISCR_H
!as_dn:
    rts

// Get tile byte at (X=col 0..31, Y=row 0..15) -> A
get_tile_xy:
    lda map_row_lo,y; sta ZP_MAP_L
    lda map_row_hi,y; sta ZP_MAP_H
    txa; tay
    lda (ZP_MAP_L),y
    rts

// Set tile byte A at (X=col 0..31, Y=row 0..15)
set_tile_xy:
    pha
    lda map_row_lo,y; sta ZP_MAP_L
    lda map_row_hi,y; sta ZP_MAP_H
    txa; tay
    pla
    sta (ZP_MAP_L),y
    rts

// Set ZP_SCR_L/H and ZP_COL_L/H for VIC row A (0..24)
set_row_ptrs:
    tax
    lda vic_row_lo,x; sta ZP_SCR_L; sta ZP_COL_L
    lda vic_row_hi,x; sta ZP_SCR_H
    clc; adc #$04;    sta ZP_COL_H
    rts

// Draw null-terminated string (X=lo, Y=hi) at col A using ZP_ATTR
draw_str_at:
    stx ZP_PTR_L; sty ZP_PTR_H
    tay
    ldx #$00
!dsa:
    lda (ZP_PTR_L)
    beq !dsa_d+
    sta (ZP_SCR_L),y
    lda ZP_ATTR
    sta (ZP_COL_L),y
    iny
    inc ZP_PTR_L; bne !dsa-
    inc ZP_PTR_H; bra !dsa-
!dsa_d:
    rts

// Print 2-digit decimal A (00..99) at col Y in current VIC row using ZP_ATTR
print_dec2_row:
    ldx #'0'
!pd2:
    cmp #10; bcc !pd2_o+
    sec; sbc #10; inx; bra !pd2-
!pd2_o:
    pha
    txa; sta (ZP_SCR_L),y; lda ZP_ATTR; sta (ZP_COL_L),y
    iny
    pla; clc; adc #'0'; sta (ZP_SCR_L),y; lda ZP_ATTR; sta (ZP_COL_L),y
    rts

// Print 6-digit score (ZP_DEC_L/H * 10 -> "000000") at col Y in current VIC row
print_score6:
    sty ZP_TMP2
    ldy #$00
!ps6_d:
    ldx #'0'
!ps6_s:
    lda ZP_DEC_L; sec; sbc dec16_lo,y; pha
    lda ZP_DEC_H; sbc dec16_hi,y
    bcc !ps6_n+
    sta ZP_DEC_H; pla; sta ZP_DEC_L; inx; bra !ps6_s-
!ps6_n:
    pla
    phy
    ldy ZP_TMP2
    txa; sta (ZP_SCR_L),y
    lda ZP_ATTR; sta (ZP_COL_L),y
    inc ZP_TMP2
    ply
    iny; cpy #$05; bcc !ps6_d-
    // Trailing '0' (since score is stored / 10)
    ldy ZP_TMP2
    lda #'0'; sta (ZP_SCR_L),y
    lda ZP_ATTR; sta (ZP_COL_L),y
    rts

hide_all_sprites:
    ldx #$3F
    lda #$00
!has:
    sta VIC_SPRITES,x
    dex
    bpl !has-
    rts

load_custom_charset:
    lda #<custom_glyphs; sta ZP_PTR_L
    lda #>custom_glyphs; sta ZP_PTR_H
    lda #<VIC_CHARRAM;   sta ZP_SCR_L
    lda #>VIC_CHARRAM;   sta ZP_SCR_H
    ldx #G_NUM_GLYPHS
!lcc_g:
    ldy #$07
!lcc_b:
    lda (ZP_PTR_L),y
    sta (ZP_SCR_L),y
    dey; bpl !lcc_b-
    lda ZP_PTR_L; clc; adc #$08; sta ZP_PTR_L; bcc !l1+; inc ZP_PTR_H
!l1:
    lda ZP_SCR_L; clc; adc #$08; sta ZP_SCR_L; bcc !l2+; inc ZP_SCR_H
!l2:
    dex; bne !lcc_g-
    rts

// ============================================================================
// Direct 6551 ACIA Serial I/O & Key Poller (VT100 Arrows -> $81..$84)
// ============================================================================
poll_key:
    lda ACIA_STATUS
    and #$08
    beq !pk_no+
    lda ACIA_DATA
    cmp #$1B
    bne !pk_uc+
    ldx #$40
!pk_es:
    lda ACIA_STATUS; and #$08; bne !pk_g2+
    dex; bne !pk_es-
    lda #$1B; sec; rts
!pk_g2:
    lda ACIA_DATA
    cmp #'['; bne !pk_no+
!pk_w3:
    lda ACIA_STATUS; and #$08; beq !pk_w3-
    lda ACIA_DATA
    cmp #'A'; beq !pk_u+
    cmp #'B'; beq !pk_d+
    cmp #'C'; beq !pk_r+
    cmp #'D'; beq !pk_l+
!pk_no:
    clc; rts
!pk_u: lda #$81; sec; rts
!pk_d: lda #$82; sec; rts
!pk_l: lda #$83; sec; rts
!pk_r: lda #$84; sec; rts
!pk_uc:
    cmp #'a'; bcc !pk_ok+
    cmp #('z'+1); bcs !pk_ok+
    and #$DF
!pk_ok:
    sec; rts

ser_putc:
    pha
!spw:
    lda ACIA_STATUS; and #$10; beq !spw-
    pla; sta ACIA_DATA; rts

ser_putstr:
    stx ZP_PTR_L; sty ZP_PTR_H
    ldy #$00
!sps:
    lda (ZP_PTR_L),y; beq !spsd+
    jsr ser_putc; iny; bne !sps-
    inc ZP_PTR_H; bra !sps-
!spsd:
    rts

// ============================================================================
// Direct HD44780 16x2 LCD Driver (preserves VIA PA0-PA4!)
// ============================================================================
lcd_init:
    lda #$38; jsr lcd_cmd
    lda #$0C; jsr lcd_cmd
    lda #$06; jsr lcd_cmd
lcd_clear:
    lda #$01
lcd_cmd:
    pha; sta VIA_ORB
    lda VIA_ORA_NH; and #$1F; sta VIA_ORA_NH
    ora #LCD_E; sta VIA_ORA_NH
    and #$1F; sta VIA_ORA_NH
    pla; rts

lcd_putc:
    pha; sta VIA_ORB
    lda VIA_ORA_NH; and #$1F; ora #LCD_RS; sta VIA_ORA_NH
    ora #LCD_E; sta VIA_ORA_NH
    and #$3F; sta VIA_ORA_NH
    pla; rts

lcd_goto:
    txa; and #$0F
    cpy #$00; beq !lg0+; ora #$40
!lg0:
    ora #$80; jmp lcd_cmd

lcd_puts:
    stx ZP_PTR_L; sty ZP_PTR_H
    ldy #$00
!lps:
    lda (ZP_PTR_L),y; beq !lpsd+
    jsr lcd_putc; iny; cpy #16; bcc !lps-
!lpsd:
    rts

lcd_dec2:
    ldx #'0'
!ld2:
    cmp #10; bcc !ld2o+
    sec; sbc #10; inx; bra !ld2-
!ld2o:
    pha; txa; jsr lcd_putc
    pla; clc; adc #'0'; jmp lcd_putc

update_lcd_game:
    ldx #0; ldy #0; jsr lcd_goto
    ldx #<str_lcd_c; ldy #>str_lcd_c; jsr lcd_puts
    lda ZP_CAV; inc; jsr lcd_dec2
    ldx #<str_lcd_k; ldy #>str_lcd_k; jsr lcd_puts
    lda ZP_KEYS_L; clc; adc #'0'; jsr lcd_putc
    lda #'/'; jsr lcd_putc
    lda ZP_KEYS_T; clc; adc #'0'; jsr lcd_putc
    lda #' '; jsr lcd_putc

    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_a; ldy #>str_lcd_a; jsr lcd_puts
    lda ZP_AIR; lsr; lsr; lsr; jsr lcd_dec2
    ldx #<str_lcd_l; ldy #>str_lcd_l; jsr lcd_puts
    lda ZP_LIVES; clc; adc #'0'; jmp lcd_putc

// ============================================================================
// 3-Voice MOS 6581 SID (Blue Danube Title + Hall of the Mountain King + SFX)
// ============================================================================
sid_init:
    ldx #$18
!si_c:
    stz SID_V1_FL,x; dex; bpl !si_c-
    lda #$0F; sta SID_VOL
    lda #$06; sta SID_V1_AD; lda #$34; sta SID_V1_SR
    lda #$08; sta SID_V1_PWH
    lda #$05; sta SID_V2_AD; lda #$24; sta SID_V2_SR
    lda #$04; sta SID_V3_AD; lda #$14; sta SID_V3_SR
    rts

toggle_music:
    lda ZP_MUS_ON; eor #$01; sta ZP_MUS_ON
    bne !tm_dn+
    stz SID_V1_CTL; stz SID_V2_CTL
!tm_dn:
    rts

sfx_play:
    sta ZP_SFX_ID
    lda #10; sta ZP_SFX_TMR
    rts

sid_update:
    // --- Voice 3 SFX ---
    lda ZP_SFX_ID
    beq !su_mus+
    dec ZP_SFX_TMR
    bne !su_sf+
    stz ZP_SFX_ID
    stz SID_V3_CTL
    bra !su_mus+
!su_sf:
    lda ZP_SFX_ID
    cmp #SFX_JUMP;    beq !sx_jmp+
    cmp #SFX_KEY;     beq !sx_key+
    cmp #SFX_UNLOCK;  beq !sx_unl+
    cmp #SFX_CRUMBLE; beq !sx_crm+
    cmp #SFX_DIE;     beq !sx_die+
    // SFX_CLEAR
    lda #$38; sta SID_V3_FH; lda #$11; sta SID_V3_CTL; bra !su_mus+
!sx_jmp:
    lda #20; sec; sbc ZP_SFX_TMR; asl; clc; adc #$14
    sta SID_V3_FH; lda #$11; sta SID_V3_CTL; bra !su_mus+
!sx_key:
    lda #$42; sta SID_V3_FH; lda #$11; sta SID_V3_CTL; bra !su_mus+
!sx_unl:
    lda #$50; sta SID_V3_FH; lda #$21; sta SID_V3_CTL; bra !su_mus+
!sx_crm:
    lda #$10; sta SID_V3_FH; lda #$81; sta SID_V3_CTL; bra !su_mus+
!sx_die:
    lda ZP_SFX_TMR; asl; clc; adc #$06
    sta SID_V3_FH; lda #$81; sta SID_V3_CTL

!su_mus:
    lda ZP_MUS_ON
    bne !su_mon+
    rts
!su_mon:
    lda ZP_STATE
    cmp #ST_TITLE; beq !su_t+
    cmp #ST_PLAY;  beq !su_p+
    rts
!su_t:
    // Title: Blue Danube waltz (12 frames/step)
    dec ZP_MUS_TMR; bpl !st_ret+
    lda #11; sta ZP_MUS_TMR
    ldx ZP_MUS_STEP
    lda mus_title_v1,x
    beq !st_r1+
    sta SID_V1_FH; stz SID_V1_FL
    lda #$40; sta SID_V1_CTL; lda #$41; sta SID_V1_CTL
    bra !st_v2+
!st_r1:
    stz SID_V1_CTL
!st_v2:
    lda mus_title_v2,x
    beq !st_r2+
    sta SID_V2_FH; stz SID_V2_FL
    lda #$10; sta SID_V2_CTL; lda #$11; sta SID_V2_CTL
    bra !st_nx+
!st_r2:
    stz SID_V2_CTL
!st_nx:
    inc ZP_MUS_STEP
    lda ZP_MUS_STEP; and #$1F; sta ZP_MUS_STEP
!st_ret:
    rts

!su_p:
    // In-Game: In the Hall of the Mountain King (8 frames/step!)
    dec ZP_MUS_TMR; bpl !su_dn+
    lda #7; sta ZP_MUS_TMR
    ldx ZP_MUS_STEP
    lda mus_game_v1,x
    beq !sp_r1+
    sta SID_V1_FH; stz SID_V1_FL
    lda #$40; sta SID_V1_CTL; lda #$41; sta SID_V1_CTL
    bra !sp_v2+
!sp_r1:
    stz SID_V1_CTL
!sp_v2:
    lda mus_game_v2,x
    beq !sp_r2+
    sta SID_V2_FH; stz SID_V2_FL
    lda #$10; sta SID_V2_CTL; lda #$11; sta SID_V2_CTL
    bra !sp_nx+
!sp_r2:
    stz SID_V2_CTL
!sp_nx:
    inc ZP_MUS_STEP
    lda ZP_MUS_STEP; and #$1F; sta ZP_MUS_STEP
!su_dn:
    rts

// ============================================================================
// Tables, Palette, Custom Glyphs, Music & Strings
// ============================================================================
// 18-frame authentic parabolic jump arc (rises 20 px = 2.5 tiles!)
jump_dy:
    .byte $FC, $FC, $FD, $FD, $FE, $FE, $FF, $FF, $00, $00
    .byte $01, $01, $02, $02, $03, $03, $04, $04

vic_row_lo: .fill 25, <(VIC_SCREEN + i * 40)
vic_row_hi: .fill 25, >(VIC_SCREEN + i * 40)
map_row_lo: .fill 16, <(CAVERN_MAP + i * 32)
map_row_hi: .fill 16, >(CAVERN_MAP + i * 32)

dec16_lo: .byte <10000, <1000, <100, <10, <1
dec16_hi: .byte >10000, >1000, >100, >10, >1

// ZX Spectrum Bright 16-Color RGB888 Palette
spec_palette:
    .byte $00,$00,$00   // 0  BLACK
    .byte $FF,$FF,$FF   // 1  WHITE
    .byte $EE,$22,$22   // 2  RED
    .byte $00,$EE,$EE   // 3  CYAN
    .byte $EE,$33,$EE   // 4  MAGENTA
    .byte $22,$DD,$22   // 5  GREEN
    .byte $18,$28,$BB   // 6  BLUE
    .byte $FF,$EE,$22   // 7  YELLOW
    .byte $FF,$88,$11   // 8  ORANGE
    .byte $88,$55,$22   // 9  BROWN
    .byte $FF,$66,$66   // 10 LTRED
    .byte $3A,$3A,$4A   // 11 DKGREY
    .byte $77,$77,$88   // 12 MDGREY
    .byte $55,$FF,$55   // 13 LTGREEN
    .byte $55,$AA,$FF   // 14 LTBLUE
    .byte $CC,$CC,$DD   // 15 LTGREY

// SID Music Sequences (32 steps each)
// Title: The Blue Danube motif (C-E-G-G / G-E-C...)
mus_title_v1:
    .byte $11,$15,$19,$19, $00,$22,$00,$22, $00,$19,$00,$19, $11,$15,$19,$19
    .byte $00,$22,$00,$22, $00,$1B,$00,$1B, $13,$17,$1B,$1B, $00,$26,$00,$22
mus_title_v2:
    .byte $08,$00,$0C,$0C, $08,$00,$0C,$0C, $08,$00,$0C,$0C, $08,$00,$0C,$0C
    .byte $09,$00,$0D,$0D, $09,$00,$0D,$0D, $0B,$00,$0E,$0E, $08,$00,$0C,$0C

// In-Game: In the Hall of the Mountain King (classic Manic Miner riff!)
mus_game_v1:
    .byte $0E,$10,$11,$13, $15,$11,$15,$00, $14,$10,$14,$00, $13,$0F,$13,$00
    .byte $0E,$10,$11,$13, $15,$11,$15,$1C, $19,$15,$11,$15, $19,$00,$00,$00
mus_game_v2:
    .byte $07,$00,$0A,$00, $07,$00,$0A,$00, $06,$00,$0A,$00, $06,$00,$09,$00
    .byte $07,$00,$0A,$00, $07,$00,$0A,$00, $08,$00,$0B,$00, $07,$00,$07,$00

// Custom 8x8 Tile & Sprite Bitmaps ($80..$9C = 29 glyphs * 8 B = 232 bytes)
custom_glyphs:
    // $80 G_WALL (brick wall)
    .byte %11111111,%10001000,%10001000,%11111111,%11111111,%00100010,%00100010,%11111111
    // $81 G_FLOOR (cavern ledge platform)
    .byte %11111111,%11111111,%10101010,%11011011,%01100110,%00110011,%00000000,%00000000
    // $82 G_CRUMB0 (crumbling floor intact)
    .byte %11111111,%10111101,%11100111,%11011011,%01111110,%00000000,%00000000,%00000000
    // $83 G_CRUMB1 (crumbling stage 1)
    .byte %10111101,%11010111,%01101010,%00100100,%00000000,%00000000,%00000000,%00000000
    // $84 G_CRUMB2 (crumbling stage 2)
    .byte %00000000,%10011001,%01000010,%00100100,%00000000,%00000000,%00000000,%00000000
    // $85 G_CRUMB3 (crumbling stage 3)
    .byte %00000000,%00000000,%10000001,%00100100,%00000000,%00000000,%00000000,%00000000
    // $86 G_CONVL0 (conveyor left frame 0)
    .byte %11111111,%01010101,%10101010,%11111111,%00110011,%00000000,%00000000,%00000000
    // $87 G_CONVL1 (conveyor left frame 1)
    .byte %11111111,%10101010,%01010101,%11111111,%11001100,%00000000,%00000000,%00000000
    // $88 G_CONVR0 (conveyor right frame 0)
    .byte %11111111,%10101010,%01010101,%11111111,%01100110,%00000000,%00000000,%00000000
    // $89 G_CONVR1 (conveyor right frame 1)
    .byte %11111111,%01010101,%10101010,%11111111,%10011001,%00000000,%00000000,%00000000
    // $8A G_NASTY1 (poison bush / hazard)
    .byte %00011000,%01011010,%01111110,%11111111,%01111110,%00111100,%00011000,%00111100
    // $8B G_NASTY2 (spikes / stalactite)
    .byte %00010000,%00010000,%00111000,%00111000,%01111100,%01111100,%11111110,%11111111
    // $8C G_KEY0 (flashing key frame 0)
    .byte %00111100,%01100110,%01100110,%00111100,%00011000,%00011110,%00011000,%00011100
    // $8D G_KEY1 (flashing key frame 1)
    .byte %00011000,%00111100,%01100110,%00111100,%00011000,%01111000,%00011000,%00111000
    // $8E G_PORTAL0 (locked portal)
    .byte %11111111,%10000001,%10111101,%10100101,%10100101,%10111101,%10000001,%11111111
    // $8F G_PORTAL1 (open flashing portal)
    .byte %11111111,%11011011,%10111101,%11100111,%11100111,%10111101,%11011011,%11111111
    // $90 G_AIRBAR (solid AIR block)
    .byte %00000000,%11111111,%11111111,%11111111,%11111111,%11111111,%00000000,%00000000
    // $91 G_WILLY0 (Miner Willy walk frame 0)
    .byte %00111100,%01111110,%00101100,%00111100,%01111110,%00111100,%00100100,%01100110
    // $92 G_WILLY1 (Miner Willy walk frame 1)
    .byte %00111100,%01111110,%00101100,%00111100,%00111100,%00111100,%01000010,%11000011
    // $93 G_WILLYJ (Miner Willy jump pose)
    .byte %00111100,%01111110,%00101100,%11111111,%00111100,%01100110,%11000011,%00000000
    // $94 G_GRD0A (Robot / Droid A)
    .byte %00111100,%01011010,%01111110,%00111100,%11111111,%00111100,%01000010,%11000011
    // $95 G_GRD0B (Robot / Droid B)
    .byte %00111100,%01011010,%01111110,%00111100,%01111110,%00111100,%00100100,%01100110
    // $96 G_GRD1A (Penguin / Bird A)
    .byte %00111000,%01101100,%01111110,%00111100,%01111110,%01111100,%00100100,%01100110
    // $97 G_GRD1B (Penguin / Bird B)
    .byte %00111000,%01101100,%01111110,%00111100,%11111111,%01111100,%01000010,%11000011
    // $98 G_GRD2A (Spider / Toilet A)
    .byte %01000010,%00111100,%01011010,%11111111,%10111101,%01011010,%10000001,%00000000
    // $99 G_GRD2B (Spider / Toilet B)
    .byte %00000000,%00111100,%11011011,%01111110,%01111110,%10100101,%00011000,%10000001
    // $9A G_GRD3A (Eugene / Kong / Skylab A)
    .byte %00111100,%01111110,%11011011,%11111111,%11100111,%01111110,%10100101,%01000010
    // $9B G_GRD3B (Eugene / Kong / Skylab B)
    .byte %00111100,%01111110,%11011011,%11111111,%11011011,%01111110,%01011010,%10000001
    // $9C G_PILLAR (side margin masonry)
    .byte %10101010,%01010101,%10001000,%01010101,%10101010,%00100010,%10101010,%01010101

// Strings
str_ser_boot:
    .byte $0D, $0A
    .text "========================================"
    .byte $0D, $0A
    .text "  MANIC MINER (BE6502 20-CAVERN RAM)    "
    .byte $0D, $0A
    .text "  PLAY ON VIC WINDOW: A/D Walk, Q/W/E"
    .byte $0D, $0A
    .text "  or SPACE Jump, M=Music, Q(Title)=Quit"
    .byte $0D, $0A
    .text "========================================"
    .byte $0D, $0A, 0

str_t1:       .text "#   #  ##  #  # ###  ##   #   # ### #  #"; .byte 0
str_t2:       .text "## ## #  # ## #  #  #     ## ##  #  ## #"; .byte 0
str_t3:       .text "# # # #### # ## ###  ##   # # # ### # ##"; .byte 0
str_t_sub:    .text "20-CAVERN BE6502 RAM EDITION"; .byte 0
str_t_go:     .text "PRESS [SPACE] TO PLAY!"; .byte 0
str_t_cav:    .text "< START CAVERN: 01 >"; .byte 0
str_tc1:      .text "JOYSTICK / ARROWS / WASD / Z-X-P-L"; .byte 0
str_tc2:      .text "HOLD LEFT/RIGHT + SPACE : JUMP ARC"; .byte 0
str_tc3:      .text "R:RETRY  [/]:CAVERN  M:SID  Q:QUIT"; .byte 0
str_tcred:    .text "20 CAVERNS * 8 SPRITES * 6581 SID"; .byte 0

str_top_bar:  .text "MANIC MINER            CAVERN:  /20"; .byte 0
str_air:      .text "AIR"; .byte 0
str_hiscr:    .text "HIGH SCORE"; .byte 0
str_score:    .text "SCORE"; .byte 0
str_lives:    .text "LIVES:"; .byte 0
str_keys:     .text "KEYS:"; .byte 0
str_play_ctl: .text "JOY/ARW/WASD/ZX:Move SPC:Jump ESC:Menu  "; .byte 0
str_cleared:  .text "* CAVERN CLEARED! *"; .byte 0

str_go1:      .text "***  GAME OVER!  ***"; .byte 0
str_go2:      .text "MINER WILLY WAS SQUASHED!"; .byte 0
str_go3:      .text "[SPACE]: TITLE   [Q]: QUIT"; .byte 0
str_vic1:     .text "*** CONGRATULATIONS WILLY! ***"; .byte 0
str_vic2:     .text "YOU ESCAPED ALL 20 CAVERNS!"; .byte 0

str_lcd_t0:   .text "MANIC MINER 6502"; .byte 0
str_lcd_t1:   .text "20 CAVERNS  RAM "; .byte 0
str_lcd_c:    .text "CAV:"; .byte 0
str_lcd_k:    .text "  KEY:"; .byte 0
str_lcd_a:    .text "AIR:"; .byte 0
str_lcd_l:    .text "  LIVES:"; .byte 0

// ============================================================================
// 20 Physics-Verified Manic Miner Caverns (RLE-Packed + Guardians + Themes)
// ============================================================================
cav_name_lo: .byte <cn_00, <cn_01, <cn_02, <cn_03, <cn_04, <cn_05, <cn_06, <cn_07, <cn_08, <cn_09, <cn_10, <cn_11, <cn_12, <cn_13, <cn_14, <cn_15, <cn_16, <cn_17, <cn_18, <cn_19
cav_name_hi: .byte >cn_00, >cn_01, >cn_02, >cn_03, >cn_04, >cn_05, >cn_06, >cn_07, >cn_08, >cn_09, >cn_10, >cn_11, >cn_12, >cn_13, >cn_14, >cn_15, >cn_16, >cn_17, >cn_18, >cn_19
cav_rle_lo:  .byte <cr_00, <cr_01, <cr_02, <cr_03, <cr_04, <cr_05, <cr_06, <cr_07, <cr_08, <cr_09, <cr_10, <cr_11, <cr_12, <cr_13, <cr_14, <cr_15, <cr_16, <cr_17, <cr_18, <cr_19
cav_rle_hi:  .byte >cr_00, >cr_01, >cr_02, >cr_03, >cr_04, >cr_05, >cr_06, >cr_07, >cr_08, >cr_09, >cr_10, >cr_11, >cr_12, >cr_13, >cr_14, >cr_15, >cr_16, >cr_17, >cr_18, >cr_19
cav_grd_lo:  .byte <cg_00, <cg_01, <cg_02, <cg_03, <cg_04, <cg_05, <cg_06, <cg_07, <cg_08, <cg_09, <cg_10, <cg_11, <cg_12, <cg_13, <cg_14, <cg_15, <cg_16, <cg_17, <cg_18, <cg_19
cav_grd_hi:  .byte >cg_00, >cg_01, >cg_02, >cg_03, >cg_04, >cg_05, >cg_06, >cg_07, >cg_08, >cg_09, >cg_10, >cg_11, >cg_12, >cg_13, >cg_14, >cg_15, >cg_16, >cg_17, >cg_18, >cg_19
cav_bdr_col: .byte 6, 3, 5, 2, 4, 6, 5, 2, 4, 5, 6, 4, 9, 6, 7, 3, 9, 4, 7, 1
cav_flr_col: .byte 2, 14, 13, 7, 15, 3, 13, 8, 10, 5, 7, 14, 8, 15, 7, 3, 8, 4, 7, 13
cav_wal_col: .byte 10, 6, 5, 9, 4, 12, 6, 9, 4, 9, 6, 4, 11, 14, 12, 6, 9, 11, 8, 6
cav_nst_col: .byte 5, 1, 7, 13, 2, 2, 7, 2, 7, 10, 2, 10, 2, 2, 2, 10, 2, 7, 2, 2
cav_spw_x:   .byte 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24, 24
cav_spw_y:   .byte 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96, 96

cn_00: .text "         Central Cavern         "; .byte 0
cn_01: .text "         The Cold Room          "; .byte 0
cn_02: .text "         The Menagerie          "; .byte 0
cn_03: .text "   Abandoned Uranium Workings   "; .byte 0
cn_04: .text "         Eugene's Lair          "; .byte 0
cn_05: .text "        Processing Plant        "; .byte 0
cn_06: .text "            The Vat             "; .byte 0
cn_07: .text "   Miner Willy meets the Kong   "; .byte 0
cn_08: .text "       Wacky Amoebatrons        "; .byte 0
cn_09: .text "      The Endorian Forest       "; .byte 0
cn_10: .text "  Attack of Mutant Telephones   "; .byte 0
cn_11: .text "   Return of Alien Kong Beast   "; .byte 0
cn_12: .text "          Ore Refinery          "; .byte 0
cn_13: .text "       Skylab Landing Bay       "; .byte 0
cn_14: .text "            The Bank            "; .byte 0
cn_15: .text "      The Sixteenth Cavern      "; .byte 0
cn_16: .text "         The Warehouse          "; .byte 0
cn_17: .text "      Amoebatrons' Revenge      "; .byte 0
cn_18: .text "     Solar Power Generator      "; .byte 0
cn_19: .text "       The Final Barrier        "; .byte 0

cr_00: // Central Cavern (92 B, 5 keys)
    .byte $11, $F0, $F0, $21, $40, $18, $80, $18, $70, $18, $80, $21, $20, $52, $40, $53
    .byte $30, $52, $60, $21, $F0, $F0, $21, $80, $42, $30, $42, $80, $18, $20, $21, $F0
    .byte $F0, $21, $20, $34, $62, $50, $62, $35, $20, $32, $21, $F0, $F0, $21, $90, $32
    .byte $30, $32, $C0, $21, $F0, $F0, $21, $20, $52, $20, $32, $10, $16, $10, $32, $20
    .byte $52, $50, $21, $F0, $F0, $21, $60, $42, $90, $42, $40, $29, $10, $21, $F0, $80
    .byte $18, $30, $29, $10, $21, $72, $B4, $C2, $F1, $F1, $31, $00
cr_01: // The Cold Room (84 B, 4 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $70, $52, $70, $52
    .byte $10, $21, $F0, $F0, $21, $60, $43, $90, $43, $70, $21, $F0, $F0, $21, $20, $18
    .byte $90, $52, $90, $18, $30, $21, $F0, $F0, $21, $52, $30, $35, $72, $34, $30, $52
    .byte $10, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $70, $21, $F0, $F0, $21
    .byte $C0, $52, $90, $29, $20, $21, $F0, $B0, $29, $20, $21, $72, $50, $52, $50, $82
    .byte $F1, $F1, $31, $00
cr_02: // The Menagerie (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $60, $18, $70, $18, $70, $18, $70, $21, $40, $52, $30, $52
    .byte $30, $52, $50, $21, $F0, $F0, $21, $20, $32, $70, $53, $70, $32, $30, $21, $F0
    .byte $F0, $21, $60, $52, $70, $52, $70, $21, $20, $18, $F0, $A0, $18, $10, $21, $52
    .byte $70, $52, $70, $52, $10, $21, $F0, $F0, $21, $50, $72, $20, $16, $20, $72, $60
    .byte $21, $F0, $F0, $21, $60, $32, $B0, $32, $30, $29, $20, $21, $F0, $B0, $29, $20
    .byte $21, $82, $20, $75, $20, $B2, $F1, $F1, $31, $00
cr_03: // Abandoned Uranium Workings (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $53, $70, $53, $70, $21, $F0, $F0, $21, $20
    .byte $32, $70, $52, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $10
    .byte $34, $32, $50, $32, $35, $10, $52, $10, $21, $F0, $F0, $21, $A0, $32, $10, $16
    .byte $10, $32, $B0, $21, $F0, $F0, $21, $60, $32, $B0, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_04: // Eugene's Lair (91 B, 4 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $30, $32, $70, $32
    .byte $30, $52, $10, $21, $F0, $F0, $21, $60, $52, $70, $52, $70, $21, $F0, $F0, $21
    .byte $20, $32, $70, $53, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52
    .byte $10, $32, $B0, $32, $10, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30
    .byte $32, $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21
    .byte $F0, $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_05: // Processing Plant (89 B, 5 keys)
    .byte $11, $F0, $F0, $21, $50, $18, $80, $18, $80, $18, $60, $21, $30, $52, $40, $52
    .byte $40, $52, $40, $21, $F0, $F0, $21, $20, $75, $B0, $74, $30, $21, $F0, $F0, $21
    .byte $50, $32, $40, $52, $40, $32, $60, $21, $20, $18, $F0, $A0, $18, $10, $21, $52
    .byte $70, $53, $70, $52, $10, $21, $F0, $F0, $21, $60, $34, $32, $20, $16, $20, $32
    .byte $35, $70, $21, $F0, $F0, $21, $60, $32, $B0, $32, $30, $29, $20, $21, $F0, $B0
    .byte $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_06: // The Vat (93 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $53, $70, $53, $70, $21, $F0, $F0, $21, $20
    .byte $32, $70, $52, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $10
    .byte $52, $70, $52, $10, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $53, $30, $32
    .byte $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $72, $40, $72, $40, $82, $F1, $F1, $31, $00
cr_07: // Miner Willy meets the Kong (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $32, $B0, $32, $70, $21, $F0, $F0, $21, $20
    .byte $32, $70, $52, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $10
    .byte $53, $70, $53, $10, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30, $32
    .byte $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_08: // Wacky Amoebatrons (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $50, $18, $F0, $20, $18, $60, $21, $30, $52, $40, $53, $40
    .byte $52, $40, $21, $F0, $F0, $21, $20, $32, $70, $52, $70, $32, $30, $21, $F0, $F0
    .byte $21, $60, $32, $50, $18, $50, $32, $70, $21, $F0, $F0, $21, $20, $52, $50, $52
    .byte $50, $52, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $30, $32, $30, $16
    .byte $30, $32, $30, $52, $10, $21, $F0, $F0, $21, $C0, $52, $90, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_09: // The Endorian Forest (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $32, $B0, $32, $70, $21, $F0, $F0, $21, $20
    .byte $32, $30, $32, $10, $52, $10, $32, $30, $32, $30, $21, $20, $18, $F0, $80, $18
    .byte $30, $21, $52, $70, $52, $70, $52, $10, $21, $F0, $F0, $21, $60, $52, $30, $16
    .byte $30, $52, $70, $21, $F0, $F0, $21, $60, $32, $B0, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_10: // Attack of Mutant Telephones (91 B, 5 keys)
    .byte $11, $F0, $F0, $21, $60, $18, $70, $18, $70, $18, $70, $21, $40, $52, $30, $52
    .byte $30, $52, $50, $21, $F0, $F0, $21, $20, $34, $32, $D0, $32, $35, $30, $21, $F0
    .byte $F0, $21, $50, $32, $40, $52, $40, $32, $60, $21, $20, $18, $F0, $A0, $18, $10
    .byte $21, $52, $70, $53, $70, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30
    .byte $32, $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21
    .byte $F0, $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_11: // Return of Alien Kong Beast (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $34, $32, $50, $32, $35, $70, $21, $F0, $F0
    .byte $21, $20, $32, $70, $52, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21
    .byte $52, $10, $53, $70, $53, $10, $52, $10, $21, $F0, $F0, $21, $80, $32, $30, $16
    .byte $30, $32, $90, $21, $F0, $F0, $21, $60, $32, $B0, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_12: // Ore Refinery (86 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $20, $75, $B0, $74, $30, $21, $F0, $F0, $21, $60
    .byte $32, $30, $52, $30, $32, $70, $21, $20, $18, $F0, $A0, $18, $10, $21, $52, $70
    .byte $53, $70, $52, $10, $21, $F0, $F0, $21, $80, $44, $52, $45, $90, $21, $F0, $F0
    .byte $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21, $F0, $B0, $29, $20, $21
    .byte $F2, $F2, $F1, $F1, $31, $00
cr_13: // Skylab Landing Bay (89 B, 5 keys)
    .byte $11, $F0, $F0, $21, $50, $18, $80, $18, $80, $18, $60, $21, $30, $52, $40, $52
    .byte $40, $52, $40, $21, $F0, $F0, $21, $20, $32, $70, $53, $70, $32, $30, $21, $F0
    .byte $F0, $21, $60, $52, $70, $52, $70, $21, $20, $18, $F0, $A0, $18, $10, $21, $52
    .byte $70, $52, $70, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30, $32, $70
    .byte $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21, $F0, $B0
    .byte $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_14: // The Bank (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $52, $70, $52, $70, $21, $F0, $F0, $21, $20
    .byte $32, $70, $53, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $10
    .byte $34, $32, $50, $32, $35, $10, $52, $10, $21, $F0, $F0, $21, $A0, $32, $10, $16
    .byte $10, $32, $B0, $21, $F0, $F0, $21, $60, $32, $B0, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_15: // The Sixteenth Cavern (89 B, 5 keys)
    .byte $11, $F0, $F0, $21, $60, $18, $70, $18, $70, $18, $70, $21, $40, $52, $30, $53
    .byte $30, $52, $50, $21, $F0, $F0, $21, $20, $32, $70, $52, $70, $32, $30, $21, $F0
    .byte $F0, $21, $60, $53, $70, $53, $70, $21, $20, $18, $F0, $A0, $18, $10, $21, $52
    .byte $70, $52, $70, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30, $32, $70
    .byte $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21, $F0, $B0
    .byte $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_16: // The Warehouse (92 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $32, $B0, $32, $70, $21, $F0, $F0, $21, $20
    .byte $34, $32, $40, $52, $40, $32, $35, $30, $21, $20, $18, $F0, $80, $18, $30, $21
    .byte $52, $10, $52, $70, $52, $10, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $53
    .byte $30, $32, $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20
    .byte $21, $F0, $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_17: // Amoebatrons' Revenge (91 B, 5 keys)
    .byte $11, $F0, $F0, $21, $50, $18, $80, $18, $80, $18, $60, $21, $30, $52, $40, $52
    .byte $40, $52, $40, $21, $F0, $F0, $21, $20, $32, $70, $53, $70, $32, $30, $21, $F0
    .byte $F0, $21, $60, $34, $32, $50, $32, $35, $70, $21, $20, $18, $F0, $A0, $18, $10
    .byte $21, $52, $70, $52, $70, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30
    .byte $32, $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21
    .byte $F0, $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_18: // Solar Power Generator (90 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $53, $70, $53, $70, $21, $F0, $F0, $21, $20
    .byte $32, $70, $52, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21, $52, $10
    .byte $32, $B0, $32, $10, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52, $30, $32
    .byte $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20, $21, $F0
    .byte $B0, $29, $20, $21, $F2, $F2, $F1, $F1, $31, $00
cr_19: // The Final Barrier (95 B, 5 keys)
    .byte $11, $F0, $F0, $21, $20, $18, $B0, $18, $B0, $18, $30, $21, $52, $70, $52, $70
    .byte $52, $10, $21, $F0, $F0, $21, $60, $34, $32, $50, $32, $35, $70, $21, $F0, $F0
    .byte $21, $20, $32, $70, $53, $70, $32, $30, $21, $20, $18, $F0, $80, $18, $30, $21
    .byte $52, $10, $52, $70, $52, $10, $52, $10, $21, $F0, $F0, $21, $60, $32, $30, $52
    .byte $30, $32, $70, $21, $F0, $F0, $21, $60, $32, $50, $16, $50, $32, $30, $29, $20
    .byte $21, $F0, $B0, $29, $20, $21, $82, $20, $74, $20, $B2, $F1, $F1, $31, $00

cg_00: .byte 2
    .byte 0, 96, 40, 32, 192, 0, 1, $07
    .byte 0, 144, 96, 40, 192, 1, 1, $13
cg_01: .byte 3
    .byte 0, 88, 16, 48, 184, 0, 1, $11
    .byte 0, 136, 96, 48, 192, 1, 1, $13
    .byte 1, 120, 40, 24, 96, 0, 1, $2E
cg_02: .byte 3
    .byte 0, 64, 48, 40, 176, 0, 1, $17
    .byte 0, 160, 80, 48, 200, 1, 2, $04
    .byte 1, 120, 32, 16, 96, 0, 1, $25
cg_03: .byte 3
    .byte 0, 80, 32, 32, 192, 0, 1, $0D
    .byte 0, 160, 64, 48, 192, 1, 1, $07
    .byte 0, 96, 96, 40, 184, 0, 2, $2A
cg_04: .byte 4
    .byte 1, 120, 16, 16, 96, 0, 1, $31
    .byte 0, 64, 56, 32, 104, 0, 1, $24
    .byte 0, 176, 56, 136, 200, 1, 1, $23
    .byte 0, 112, 96, 48, 184, 0, 1, $07
cg_05: .byte 3
    .byte 0, 72, 24, 32, 192, 0, 1, $03
    .byte 0, 152, 56, 40, 192, 1, 2, $07
    .byte 0, 88, 96, 48, 184, 0, 1, $2A
cg_06: .byte 4
    .byte 0, 80, 24, 48, 192, 0, 1, $1D
    .byte 0, 144, 64, 48, 192, 1, 1, $27
    .byte 1, 120, 32, 24, 96, 0, 1, $34
    .byte 0, 96, 96, 48, 184, 0, 2, $03
cg_07: .byte 4
    .byte 0, 112, 8, 96, 144, 0, 1, $38
    .byte 0, 64, 48, 32, 184, 0, 1, $07
    .byte 0, 168, 72, 48, 200, 1, 2, $2A
    .byte 1, 120, 48, 32, 96, 0, 1, $13
cg_08: .byte 4
    .byte 0, 72, 24, 32, 192, 0, 2, $24
    .byte 0, 160, 56, 40, 192, 1, 1, $23
    .byte 0, 88, 96, 48, 184, 0, 1, $07
    .byte 1, 120, 32, 16, 88, 0, 1, $3D
cg_09: .byte 4
    .byte 0, 64, 32, 32, 192, 0, 1, $1D
    .byte 0, 160, 64, 48, 192, 1, 2, $17
    .byte 1, 96, 32, 24, 96, 0, 1, $25
    .byte 1, 152, 64, 24, 96, 1, 1, $23
cg_10: .byte 3
    .byte 0, 48, 24, 32, 200, 0, 2, $0A
    .byte 0, 192, 56, 32, 200, 1, 2, $03
    .byte 0, 96, 96, 48, 184, 0, 1, $27
cg_11: .byte 4
    .byte 0, 112, 8, 88, 152, 0, 1, $3D
    .byte 0, 56, 48, 32, 192, 0, 2, $04
    .byte 0, 176, 80, 48, 200, 1, 1, $27
    .byte 1, 120, 40, 24, 96, 0, 1, $13
cg_12: .byte 3
    .byte 0, 80, 24, 32, 192, 0, 2, $08
    .byte 0, 160, 56, 40, 192, 1, 1, $27
    .byte 0, 112, 96, 48, 184, 0, 2, $0A
cg_13: .byte 4
    .byte 1, 64, 16, 16, 96, 0, 2, $3E
    .byte 1, 120, 48, 16, 96, 0, 2, $37
    .byte 1, 176, 80, 16, 96, 0, 2, $3A
    .byte 0, 96, 96, 48, 184, 0, 1, $01
cg_14: .byte 4
    .byte 0, 64, 24, 32, 200, 0, 2, $07
    .byte 0, 176, 56, 32, 200, 1, 2, $11
    .byte 0, 88, 96, 48, 184, 0, 2, $23
    .byte 1, 120, 32, 16, 96, 0, 1, $3A
cg_15: .byte 4
    .byte 0, 56, 24, 32, 192, 0, 2, $23
    .byte 0, 184, 56, 32, 192, 1, 2, $0D
    .byte 0, 104, 96, 48, 184, 0, 2, $17
    .byte 1, 88, 24, 16, 96, 0, 1, $34
cg_16: .byte 4
    .byte 0, 72, 24, 32, 200, 0, 2, $08
    .byte 0, 168, 56, 32, 200, 1, 2, $07
    .byte 0, 112, 96, 48, 184, 0, 2, $2A
    .byte 1, 120, 24, 16, 96, 0, 2, $33
cg_17: .byte 4
    .byte 0, 48, 24, 32, 200, 0, 2, $24
    .byte 0, 192, 48, 32, 200, 1, 2, $23
    .byte 0, 80, 72, 32, 200, 0, 2, $2D
    .byte 0, 160, 96, 48, 184, 1, 2, $07
cg_18: .byte 4
    .byte 1, 72, 16, 16, 96, 0, 2, $37
    .byte 1, 168, 64, 16, 96, 1, 2, $3E
    .byte 0, 64, 48, 32, 200, 0, 2, $0A
    .byte 0, 176, 96, 48, 184, 1, 2, $11
cg_19: .byte 5
    .byte 0, 56, 24, 32, 200, 0, 2, $31
    .byte 0, 184, 56, 32, 200, 1, 2, $0A
    .byte 0, 96, 80, 32, 200, 0, 2, $27
    .byte 1, 120, 24, 16, 96, 0, 2, $13
    .byte 0, 144, 96, 48, 184, 1, 2, $0D

// ============================================================================
// Uninitialized BSS Buffers (Well below $4000!)
// ============================================================================
prog_end:
.label sav_zp      = prog_end               // 80 bytes ($00-$4F)
.label CAVERN_MAP  = sav_zp + 80            // 512 bytes (32x16 tiles + crumble nibble)
.label G_TYPE      = CAVERN_MAP + 512       // 7 bytes (0=H, 1=V)
.label G_X         = G_TYPE + 8
.label G_Y         = G_X + 8
.label G_MIN       = G_Y + 8
.label G_MAX       = G_MIN + 8
.label G_DIR       = G_MAX + 8
.label G_SPD       = G_DIR + 8
.label G_GLYPH     = G_SPD + 8
.label G_COL       = G_GLYPH + 8
.label bss_end     = G_COL + 8
