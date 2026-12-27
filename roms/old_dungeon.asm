// ============================================================================
// OLD DUNGEON — 200-Floor Standalone 32 KB Self-Booting C64-Style ROM for BE6502
// ============================================================================
// Inspired by classic 8-bit dash-and-puzzle dungeon crawlers
// Target:     be6502 (W65C02S + VIC 40x25 + 8 Sprites + 6581 SID + ACIA + VIA)
// Assembler:  KickAssembler v5.25 (.cpu _65c02)
// Origin:     $8000-$FFFF (32,768-byte standalone self-booting ROM)
//
// Features:
//   - 200 solver-verified dungeon floors (4-bit nibble packed, 90 B/floor!)
//   - 10 themed Dungeon Zones (20 floors per zone) with unique wall & border themes
//   - Authentic dash-until-wall momentum gameplay + input buffering
//   - Full custom medieval tileset: beveled stone bricks, 4-way spikes,
//     spiked iron traps, animated gold coins, crumbling blocks, anchor rings,
//     twin magic teleporters, locked/swirling exit portals
//   - 8 VIC 16x16 Hardware Sprites (Explorer w/ H/V flip, flapping Batz,
//     floating Skullz, and dash/sparkle dust FX)
//   - 2-Track 3-Voice MOS 6581 SID Chiptune Soundtrack + dedicated Voice 3 SFX
//   - Live HD44780 LCD telemetry & VIA Port B coin-progress LEDs
//
// Controls:
//   Title:  LEFT/RIGHT (A/D) = +/-1 Floor, UP/DOWN (W/S) = +/-10 Floors
//           SPACE/ENTER = Start, M = Toggle Music
//   Play:   ARROWS / WASD / IJKL = Dash Up/Down/Left/Right
//           R = Instant Restart Floor   M = Toggle Music
//           [ / ] = Prev / Next Floor   ESC = Return to Title
//
// Build:
//   java -jar KickAss.jar old_dungeon.asm -odir .
// Run:
//   Load roms/old_dungeon.bin via ROM -> Load Custom ROM... (or --rom)
// ============================================================================

.cpu _65c02
.encoding "ascii"

.file [name="old_dungeon.bin", type="bin", segments="ROM"]
.segmentdef ROM [min=$8000, max=$ffff, fill, fillByte=$ea]
.segment ROM

// ----------------------------------------------------------------------------
// BE6502 Hardware Registers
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
.const VIC_BBC_MOD = $490F      // Ensure $00 (VIC C64 mode)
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
.const ACIA_CMD    = $5002
.const ACIA_CTRL   = $5003

.const VIA_ORB     = $6000
.const VIA_ORA     = $6001
.const VIA_DDRB    = $6002
.const VIA_DDRA    = $6003
.const LCD_RS      = $20
.const LCD_E       = $80

// Palette Indices (matching our custom medieval dungeon palette)
.const COL_BLACK   = 0
.const COL_WHITE   = 1
.const COL_RED     = 2
.const COL_CYAN    = 3
.const COL_PURPLE  = 4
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

// ----------------------------------------------------------------------------
// Game Constants & Tile IDs
// ----------------------------------------------------------------------------
.const NUM_LEVELS  = 200
.const MAP_W       = 20
.const MAP_H       = 12
.const MAP_SIZE    = 240
.const MAX_ENEMIES = 6

.const T_AIR       = 0
.const T_WALL      = 1
.const T_COIN      = 2
.const T_EXIT      = 3
.const T_SPK_U     = 4
.const T_SPK_D     = 5
.const T_SPK_L     = 6
.const T_SPK_R     = 7
.const T_SPK_X     = 8
.const T_CRUMBLE   = 9
.const T_RING      = 10
.const T_PORT1     = 11
.const T_PORT2     = 12
.const T_START     = 13
.const T_BAT_H     = 14
.const T_SKULL_V   = 15

// Directions
.const DIR_NONE    = 0
.const DIR_UP      = 1
.const DIR_DOWN    = 2
.const DIR_LEFT    = 3
.const DIR_RIGHT   = 4

// Game States
.const ST_TITLE    = 0
.const ST_PLAY     = 1
.const ST_DEAD     = 2
.const ST_CLEAR    = 3
.const ST_VICTORY  = 4

// Custom 8x8 Glyph IDs ($80-$CF uploaded to VIC_CHARRAM $4C00+)
.const G_WALL      = $80        // $80-$83: 16x16 stone brick wall
.const G_WALL_ALT  = $84        // $84-$87: 16x16 carved border masonry
.const G_SPK_U     = $88        // $88-$8B: 16x16 spikes pointing UP
.const G_SPK_D     = $8C        // $8C-$8F: 16x16 spikes pointing DOWN
.const G_SPK_L     = $90        // $90-$93: 16x16 spikes pointing LEFT
.const G_SPK_R     = $94        // $94-$97: 16x16 spikes pointing RIGHT
.const G_COIN0     = $98        // $98-$9B: 16x16 gold coin frame 0
.const G_COIN1     = $9C        // $9C-$9F: 16x16 gold coin frame 1
.const G_EXIT_LK   = $A0        // $A0-$A3: 16x16 locked exit arch
.const G_EXIT_OP0  = $A4        // $A4-$A7: 16x16 open vortex frame 0
.const G_EXIT_OP1  = $A8        // $A8-$AB: 16x16 open vortex frame 1
.const G_CRUMBLE   = $AC        // $AC-$AF: 16x16 cracked crumbling block
.const G_PORTAL    = $B0        // $B0-$B3: 16x16 magic teleport rune
.const G_RING      = $B4        // $B4-$B7: 16x16 anchor stop-ring
.const G_SPK_X     = $B8        // $B8-$BB: 16x16 spiked iron mine (all-sides)
.const G_SPR_IDLE  = $C0        // Explorer idle sprite (2x = 16x16)
.const G_SPR_DASH  = $C1        // Explorer dashing sprite
.const G_SPR_DIE0  = $C2        // Explorer death burst 0
.const G_SPR_DIE1  = $C3        // Explorer death burst 1
.const G_SPR_BAT0  = $C4        // Bat wings up
.const G_SPR_BAT1  = $C5        // Bat wings down
.const G_SPR_SKL0  = $C6        // Skull idle
.const G_SPR_SKL1  = $C7        // Skull chomp
.const G_SPR_DUST  = $C8        // Dash dust / sparkle FX

// Sound Effect IDs (Voice 3)
.const SFX_NONE    = 0
.const SFX_DASH    = 1
.const SFX_LAND    = 2
.const SFX_COIN    = 3
.const SFX_UNLOCK  = 4
.const SFX_WARP    = 5
.const SFX_CRUMBLE = 6
.const SFX_DIE     = 7
.const SFX_CLEAR   = 8

// ----------------------------------------------------------------------------
// Zero-Page Variables ($00-$4F)
// ----------------------------------------------------------------------------
.label ZP_PTR_L    = $00
.label ZP_PTR_H    = $01
.label ZP_SCR_L    = $02
.label ZP_SCR_H    = $03
.label ZP_COL_L    = $04
.label ZP_COL_H    = $05
.label ZP_PTR2_L   = $06
.label ZP_PTR2_H   = $07

.label ZP_CUR_LVL  = $08        // 0..19
.label ZP_STATE    = $09        // ST_TITLE..ST_VICTORY
.label ZP_ST_TMR   = $0A        // State transition timer
.label ZP_PLR_TX   = $0B        // Explorer tile X (0..19)
.label ZP_PLR_TY   = $0C        // Explorer tile Y (0..11)
.label ZP_PLR_PXL  = $0D        // Explorer pixel X lo (0..304)
.label ZP_PLR_PXH  = $0E        // Explorer pixel X hi (0..1)
.label ZP_PLR_PY   = $0F        // Explorer pixel Y (8..184)
.label ZP_PLR_DIR  = $10        // Active dash dir (DIR_NONE..DIR_RIGHT)
.label ZP_PLR_SUB  = $11        // Sub-tile step (0..3; 4 px each)
.label ZP_BUF_DIR  = $12        // Buffered next dash dir
.label ZP_PLR_FLP  = $13        // Sprite flip bits (b2=FlipH, b3=FlipV)
.label ZP_REST_CR  = $14        // $FF or room index of crumble block touched
.label ZP_JUST_WRP = $15        // 1 if just warped via portal
.label ZP_COINS_L  = $16        // Coins remaining on current floor
.label ZP_COINS_T  = $17        // Total coins on current floor
.label ZP_EXIT_TX  = $18
.label ZP_EXIT_TY  = $19
.label ZP_P1_TX    = $1A        // Portal 1 tile X ($FF if none)
.label ZP_P1_TY    = $1B
.label ZP_P2_TX    = $1C        // Portal 2 tile X ($FF if none)
.label ZP_P2_TY    = $1D
.label ZP_EN_CNT   = $1E        // Number of enemies (0..6)
.label ZP_TICK     = $1F        // Global 60 Hz frame counter
.label ZP_LAST_FR  = $20        // Last VIC_FRAME observed
.label ZP_SCORE_L  = $21        // 16-bit score (0..65535)
.label ZP_SCORE_H  = $22
.label ZP_DEATH_L  = $23        // 16-bit death counter
.label ZP_DEATH_H  = $24
.label ZP_MUS_ON   = $25        // 1 = SID music enabled, 0 = muted
.label ZP_MUS_STEP = $26        // Sequencer step (0..63)
.label ZP_MUS_TMR  = $27        // Frames until next note
.label ZP_SFX_ID   = $28        // Active Voice 3 SFX
.label ZP_SFX_TMR  = $29        // Frames left in SFX
.label ZP_DUST_TMR = $2A        // Sprite 7 dust/sparkle timer
.label ZP_DUST_XL  = $2B
.label ZP_DUST_XH  = $2C
.label ZP_DUST_Y   = $2D
.label ZP_DUST_COL = $2E
.label ZP_PORT_OPN = $2F        // 0 = exit locked, 1 = exit open
.label ZP_TITLE_FL = $30        // Selected starting floor on title (0..19)
.label ZP_ANIM_PH  = $31        // 0/1 tile animation toggle phase
.label ZP_TMP0     = $32
.label ZP_TMP1     = $33
.label ZP_TMP2     = $34
.label ZP_TMP3     = $35
.label ZP_ATTR     = $36
.label ZP_COL      = $37
.label ZP_DEC_L    = $38
.label ZP_DEC_H    = $39
.label ZP_TBAT0_X  = $3A        // Title screen bat 0 X
.label ZP_TBAT1_X  = $3B        // Title screen bat 1 X
.label ZP_ZONE     = $3C        // Current Dungeon Zone (0..9 = 20 floors each)
.label ZP_WALL_IN  = $3D        // Current Zone interior brick color
.label ZP_WALL_OUT = $3E        // Current Zone outer border masonry color
.label ZP_ZONE_BDR = $3F        // Current Zone VIC border color

// ----------------------------------------------------------------------------
// RAM Buffers ($0400-$053F)
// ----------------------------------------------------------------------------
.const ROOM_MAP    = $0400      // 240 bytes: live mutable 20x12 floor map
.const EN_TYPE     = $0500      // 6 bytes: 0=Horiz Bat, 1=Vert Skull
.const EN_XL       = $0508      // 6 bytes: pixel X lo
.const EN_XH       = $0510      // 6 bytes: pixel X hi
.const EN_Y        = $0518      // 6 bytes: pixel Y
.const EN_DIR      = $0520      // 6 bytes: 0=+dir, 1=-dir
.const EN_SPD      = $0528      // 6 bytes: 1 or 2 px/frame

// ============================================================================
// ROM Entry Point ($8000)
// ============================================================================
* = $8000 "Old Dungeon ROM"

reset_entry:
    sei
    cld
    ldx #$FF
    txs

    // Clear Zero Page ($00-$7F) and game RAM ($0400-$05FF)
    lda #$00
    ldx #$7F
!czp:
    sta $00,x
    dex
    bpl !czp-
    ldx #$00
!cram:
    sta $0400,x
    sta $0500,x
    inx
    bne !cram-

    // Initialize 6551 ACIA (UART 19200 8N1, RX IRQ disabled -> polled)
    sta ACIA_STATUS             // Soft reset
    lda #$0B
    sta ACIA_CMD
    lda #$1F
    sta ACIA_CTRL

    // Initialize 6522 VIA + HD44780 LCD
    lda #$FF
    sta VIA_DDRB
    lda #$E0                    // PA5-PA7 outputs (LCD RS/RW/E)
    sta VIA_DDRA
    stz VIA_ORA
    stz VIA_ORB
    jsr lcd_init

    // Initialize VIC 40x25 Color Mode (ensure BBC mode off, mirror/cursor off)
    stz VIC_BBC_MOD
    lda #COL_BLUE
    sta VIC_BORDER
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_WHITE
    sta VIC_FGCOL
    lda #$01                    // Display ON, 40x25 1x, no cursor, no serial mirror
    sta VIC_CTRL
    lda #$01                    // CLS
    sta VIC_CMD

    // Load custom medieval 16-color RGB888 palette
    ldx #47
!pal:
    lda dungeon_palette,x
    sta VIC_PALETTE,x
    dex
    bpl !pal-

    // Upload all custom 8x8 tile & sprite glyphs ($80-$C8 -> 73 glyphs = 584 B)
    jsr load_custom_charset
    jsr hide_all_sprites

    // Initialize 3-Voice MOS 6581 SID Chiptune Synthesizer
    lda #$01
    sta ZP_MUS_ON
    jsr sid_init

    // Print serial console banner
    ldx #<str_ser_boot
    ldy #>str_ser_boot
    jsr ser_putstr

    // Sync initial frame counter and enter Title Screen
    lda VIC_FRAME
    sta ZP_LAST_FR
    stz ZP_TITLE_FL
    jsr enter_title

// ============================================================================
// Main 60 Hz Game Loop
// ============================================================================
main_loop:
    jsr wait_vsync
    inc ZP_TICK

    // Update SID chiptune soundtrack & Voice 3 SFX every 60 Hz frame
    jsr sid_update

    // Dispatch by game state
    lda ZP_STATE
    cmp #ST_TITLE
    beq !st_title+
    cmp #ST_PLAY
    beq !st_play+
    cmp #ST_DEAD
    beq !st_dead+
    cmp #ST_CLEAR
    beq !st_clear+
    jmp update_victory

!st_title:
    jsr update_title
    bra main_loop
!st_play:
    jsr update_play
    bra main_loop
!st_dead:
    jsr update_dead
    bra main_loop
!st_clear:
    jsr update_clear
    bra main_loop

// Wait for next VIC VBLANK frame (60 Hz) while draining any queued key smoothly
wait_vsync:
    lda ZP_LAST_FR
!wv_lp:
    cmp VIC_FRAME
    beq !wv_lp-
    lda VIC_FRAME
    sta ZP_LAST_FR
    rts

// NMI Handler: clean soft restart back to Title Screen
nmi_handler:
    jmp reset_entry

irq_handler:
    rti

// ============================================================================
// Title Screen (ST_TITLE)
// ============================================================================
enter_title:
    lda #ST_TITLE
    sta ZP_STATE
    lda #COL_BLUE
    sta VIC_BORDER
    lda #$01
    sta VIC_CMD                 // Clear screen
    jsr hide_all_sprites
    stz VIA_ORB

    // Draw medieval stone-brick border around entire 40x25 title screen!
    // Top & bottom tile rows (ty=0 -> rows 1..2? On title use rows 0..1 and 23..24!)
    ldx #$00
!tb_h:
    stx ZP_TMP0
    // Top border (col = x*2, row = 0)
    txa
    asl
    sta ZP_COL
    lda #0
    jsr draw_title_brick
    // Bottom border (row = 23)
    lda #23
    jsr draw_title_brick
    ldx ZP_TMP0
    inx
    cpx #20
    bcc !tb_h-

    // Left & right border columns (rows 2..22 step 2 -> solid unbroken walls!)
    lda #2
    sta ZP_TMP1
!tb_v:
    lda #0
    sta ZP_COL
    lda ZP_TMP1
    jsr draw_title_brick
    lda #38
    sta ZP_COL
    lda ZP_TMP1
    jsr draw_title_brick
    lda ZP_TMP1
    clc
    adc #2
    sta ZP_TMP1
    cmp #23
    bcc !tb_v-

    // Re-stamp bottom border cleanly over rows 23..24 so corners connect flush
    ldx #$00
!tb_b2:
    stx ZP_TMP0
    txa
    asl
    sta ZP_COL
    lda #23
    jsr draw_title_brick
    ldx ZP_TMP0
    inx
    cpx #20
    bcc !tb_b2-

    // Draw glowing Gold Coins & Open Portal accents around the title
    lda #3; ldx #2; ldy #2; jsr draw_coin_at_rc
    lda #35; ldx #2; ldy #2; jsr draw_coin_at_rc

    // Title Banner: "O L D" centered at top (row 3, col 17) + big "DUNGEON" (rows 5..7, col 3)
    lda #3; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_t_old; ldy #>str_t_old; lda #17; jsr draw_str_at

    lda #5; jsr set_row_ptrs
    lda #COL_ORANGE; sta ZP_ATTR
    ldx #<str_t_line1; ldy #>str_t_line1; lda #3; jsr draw_str_at

    lda #6; jsr set_row_ptrs
    lda #COL_LTRED; sta ZP_ATTR
    ldx #<str_t_line2; ldy #>str_t_line2; lda #3; jsr draw_str_at

    lda #7; jsr set_row_ptrs
    lda #COL_RED; sta ZP_ATTR
    ldx #<str_t_line3; ldy #>str_t_line3; lda #3; jsr draw_str_at

    lda #9; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_t_sub; ldy #>str_t_sub; lda #8; jsr draw_str_at

    // Interactive Floor Selector
    lda #11; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_t_start; ldy #>str_t_start; lda #9; jsr draw_str_at

    jsr draw_title_floor_sel

    // Controls Legend
    lda #15; jsr set_row_ptrs
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_t_ctrl1; ldy #>str_t_ctrl1; lda #7; jsr draw_str_at

    lda #16; jsr set_row_ptrs
    lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_t_ctrl2; ldy #>str_t_ctrl2; lda #7; jsr draw_str_at

    lda #17; jsr set_row_ptrs
    lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_t_ctrl3; ldy #>str_t_ctrl3; lda #7; jsr draw_str_at

    lda #19; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_t_goal; ldy #>str_t_goal; lda #5; jsr draw_str_at

    lda #21; jsr set_row_ptrs
    lda #COL_MDGREY; sta ZP_ATTR
    ldx #<str_t_cred; ldy #>str_t_cred; lda #4; jsr draw_str_at

    // Animated Title Sprites (Explorer + 2 Batz!)
    lda #32
    sta ZP_TBAT0_X
    lda #220
    sta ZP_TBAT1_X

    // Update LCD for Title
    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    ldx #<str_lcd_title1; ldy #>str_lcd_title1; jsr lcd_putstr
    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_title2; ldy #>str_lcd_title2; jsr lcd_putstr
    rts

// Helper: draw 16x16 decorative stone block at char (ZP_COL, A)
draw_title_brick:
    pha
    jsr set_row_ptrs
    lda #COL_MDGREY
    sta ZP_ATTR
    ldy ZP_COL
    lda #(G_WALL_ALT + 0); jsr plot_y
    iny
    lda #(G_WALL_ALT + 1); jsr plot_y
    pla
    inc
    jsr set_row_ptrs
    ldy ZP_COL
    lda #(G_WALL_ALT + 2); jsr plot_y
    iny
    lda #(G_WALL_ALT + 3); jsr plot_y
    rts

// Helper: draw 16x16 gold coin at char col=A, char row=X
draw_coin_at_rc:
    sta ZP_COL
    txa
    pha
    jsr set_row_ptrs
    lda #COL_YELLOW
    sta ZP_ATTR
    ldy ZP_COL
    lda #(G_COIN0 + 0); jsr plot_y
    iny
    lda #(G_COIN0 + 1); jsr plot_y
    pla
    inc
    jsr set_row_ptrs
    ldy ZP_COL
    lda #(G_COIN0 + 2); jsr plot_y
    iny
    lda #(G_COIN0 + 3); jsr plot_y
    rts

draw_title_floor_sel:
    lda #13
    jsr set_row_ptrs
    // Clear interior of row 13 (cols 2..37)
    lda #COL_BLACK; sta ZP_ATTR
    lda #' '
    ldy #2
!clr13:
    jsr plot_y
    iny
    cpy #38
    bcc !clr13-

    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_t_flsel; ldy #>str_t_flsel; lda #10; jsr draw_str_at
    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_TITLE_FL
    inc                         // 1..200
    ldy #25
    jsr print_dec3

    // Also show Zone Name on Row 14 in that zone's signature color!
    lda #14
    jsr set_row_ptrs
    lda #COL_BLACK; sta ZP_ATTR
    lda #' '
    ldy #2
!clr14:
    jsr plot_y
    iny
    cpy #38
    bcc !clr14-

    lda ZP_TITLE_FL
    jsr calc_zone               // A = 0..9
    tax
    lda zone_wall_out,x
    sta ZP_ATTR
    lda zone_name_lo,x
    pha
    lda zone_name_hi,x
    tay
    pla
    tax
    lda #12
    jsr draw_str_at
    rts

update_title:
    // Animate title sprites: Explorer (Sprite 0) + 2 Batz (Sprites 1 & 2)
    lda #64
    sta VIC_SPRITES + 0*8 + SPR_X_LO
    stz VIC_SPRITES + 0*8 + SPR_X_HI
    lda #20
    sta VIC_SPRITES + 0*8 + SPR_Y
    lda #G_SPR_IDLE
    sta VIC_SPRITES + 0*8 + SPR_GLYPH
    lda #COL_LTGREEN
    sta VIC_SPRITES + 0*8 + SPR_COLOR
    lda #$03                    // EN + 2x
    sta VIC_SPRITES + 0*8 + SPR_FLAGS

    // Bat 0 gliding right-to-left & wrapping gently
    inc ZP_TBAT0_X
    lda ZP_TBAT0_X
    cmp #240
    bcc !b0_ok+
    lda #24
    sta ZP_TBAT0_X
!b0_ok:
    sta VIC_SPRITES + 1*8 + SPR_X_LO
    stz VIC_SPRITES + 1*8 + SPR_X_HI
    lda #58
    sta VIC_SPRITES + 1*8 + SPR_Y
    lda ZP_TICK
    and #$08
    beq !b0_f0+
    lda #G_SPR_BAT1
    bra !b0_gf+
!b0_f0:
    lda #G_SPR_BAT0
!b0_gf:
    sta VIC_SPRITES + 1*8 + SPR_GLYPH
    lda #COL_PURPLE
    sta VIC_SPRITES + 1*8 + SPR_COLOR
    lda #$03
    sta VIC_SPRITES + 1*8 + SPR_FLAGS

    // Bat 1 gliding left
    dec ZP_TBAT1_X
    lda ZP_TBAT1_X
    cmp #24
    bcs !b1_ok+
    lda #240
    sta ZP_TBAT1_X
!b1_ok:
    sta VIC_SPRITES + 2*8 + SPR_X_LO
    stz VIC_SPRITES + 2*8 + SPR_X_HI
    lda #148
    sta VIC_SPRITES + 2*8 + SPR_Y
    lda ZP_TICK
    and #$08
    beq !b1_f0+
    lda #G_SPR_BAT0
    bra !b1_gf+
!b1_f0:
    lda #G_SPR_BAT1
!b1_gf:
    sta VIC_SPRITES + 2*8 + SPR_GLYPH
    lda #COL_LTRED
    sta VIC_SPRITES + 2*8 + SPR_COLOR
    lda #$07                    // EN + 2x + FLIP_H
    sta VIC_SPRITES + 2*8 + SPR_FLAGS

    // Blink "PRESS SPACE TO PLAY" gently
    lda #11
    jsr set_row_ptrs
    lda ZP_TICK
    and #$10
    bne !tb_hi+
    lda #COL_MDGREY
    bra !tb_col+
!tb_hi:
    lda #COL_WHITE
!tb_col:
    sta ZP_ATTR
    ldx #<str_t_start; ldy #>str_t_start; lda #9; jsr draw_str_at

    // Poll keyboard on Title
    jsr poll_key
    bcc !ut_done+

    cmp #' '
    beq !go_start+
    cmp #$0D
    beq !go_start+
    cmp #$0A
    beq !go_start+
    cmp #'M'
    beq !tog_mus+
    cmp #'A'
    beq !fl_prev+
    cmp #'J'
    beq !fl_prev+
    cmp #'['
    beq !fl_prev+
    cmp #$83                    // Left Arrow
    beq !fl_prev+
    cmp #'D'
    beq !fl_next+
    cmp #'L'
    beq !fl_next+
    cmp #']'
    beq !fl_next+
    cmp #$84                    // Right Arrow
    beq !fl_next+
    cmp #'W'
    beq !fl_p10+
    cmp #'I'
    beq !fl_p10+
    cmp #$81                    // Up Arrow (+10 floors)
    beq !fl_p10+
    cmp #'S'
    beq !fl_m10+
    cmp #'K'
    beq !fl_m10+
    cmp #$82                    // Down Arrow (-10 floors)
    beq !fl_m10+
!ut_done:
    rts

!go_start:
    jmp !start_now+

!tog_mus:
    jsr toggle_music
    rts

!fl_prev:
    lda ZP_TITLE_FL
    beq !fp_wrap+
    dec ZP_TITLE_FL
    bra !fp_show+
!fp_wrap:
    lda #(NUM_LEVELS - 1)
    sta ZP_TITLE_FL
!fp_show:
    jsr draw_title_floor_sel
    lda #SFX_LAND
    jsr sfx_play
    rts

!fl_next:
    inc ZP_TITLE_FL
    lda ZP_TITLE_FL
    cmp #NUM_LEVELS
    bcc !fp_show-
    stz ZP_TITLE_FL
    bra !fp_show-

!fl_p10:
    lda ZP_TITLE_FL
    clc
    adc #10
    cmp #NUM_LEVELS
    bcc !fp10_st+
    sec
    sbc #NUM_LEVELS
!fp10_st:
    sta ZP_TITLE_FL
    bra !fp_show-

!fl_m10:
    lda ZP_TITLE_FL
    cmp #10
    bcs !fm10_sub+
    clc
    adc #(NUM_LEVELS - 10)
    bra !fp10_st-
!fm10_sub:
    sec
    sbc #10
    bra !fp10_st-

!start_now:
    stz ZP_SCORE_L
    stz ZP_SCORE_H
    stz ZP_DEATH_L
    stz ZP_DEATH_H
    lda ZP_TITLE_FL
    sta ZP_CUR_LVL
    lda #SFX_UNLOCK
    jsr sfx_play
    jsr load_current_level
    rts

// ============================================================================
// Load & Unpack 4-Bit Nibble Floor (ZP_CUR_LVL = 0..199)
// ============================================================================
load_current_level:
    lda #ST_PLAY
    sta ZP_STATE

    // Compute Dungeon Zone (0..9) and apply Zone Theme Colors!
    lda ZP_CUR_LVL
    jsr calc_zone
    sta ZP_ZONE
    tax
    lda zone_border_col,x
    sta ZP_ZONE_BDR
    sta VIC_BORDER
    lda zone_wall_in,x
    sta ZP_WALL_IN
    lda zone_wall_out,x
    sta ZP_WALL_OUT

    lda #$01
    sta VIC_CMD                 // Clear screen
    jsr hide_all_sprites

    // Reset per-floor runtime state
    stz ZP_PLR_DIR
    stz ZP_PLR_SUB
    stz ZP_BUF_DIR
    stz ZP_PLR_FLP
    stz ZP_JUST_WRP
    stz ZP_COINS_L
    stz ZP_COINS_T
    stz ZP_EN_CNT
    stz ZP_DUST_TMR
    stz ZP_PORT_OPN
    lda #$FF
    sta ZP_REST_CR
    sta ZP_P1_TX
    sta ZP_P2_TX

    // Step 1: Fill entire 240-byte ROOM_MAP with solid T_WALL (perimeter border)
    ldy #$00
    lda #T_WALL
!ll_fw:
    sta ROOM_MAP,y
    iny
    cpy #MAP_SIZE
    bcc !ll_fw-

    // Step 2: Unpack 90 nibble-packed bytes (18x10 interior) into ROOM_MAP[1..10][1..18]
    ldx ZP_CUR_LVL
    lda level_ptr_lo,x
    sta ZP_PTR_L
    lda level_ptr_hi,x
    sta ZP_PTR_H
    lda #<(ROOM_MAP + 21)       // Row 1, Col 1
    sta ZP_PTR2_L
    lda #>(ROOM_MAP + 21)
    sta ZP_PTR2_H
    lda #10
    sta ZP_TMP1                 // 10 interior rows
!unp_row:
    ldy #$00                    // Interior col offset 0..17
    ldx #9                      // 9 packed bytes = 18 tiles
!unp_pair:
    lda (ZP_PTR_L)              // 65C02 zero-page indirect!
    pha
    lsr; lsr; lsr; lsr          // High nibble -> left tile
    sta (ZP_PTR2_L),y
    iny
    pla
    and #$0F                    // Low nibble -> right tile
    sta (ZP_PTR2_L),y
    iny
    inc ZP_PTR_L
    bne !unp_nc1+
    inc ZP_PTR_H
!unp_nc1:
    dex
    bne !unp_pair-
    clc
    lda ZP_PTR2_L
    adc #MAP_W
    sta ZP_PTR2_L
    bcc !unp_nc2+
    inc ZP_PTR2_H
!unp_nc2:
    dec ZP_TMP1
    bne !unp_row-

    // Step 3: Scan unpacked 240-byte ROOM_MAP for Coins, Exit, Portals, Start & Enemies
    ldy #$00
    stz ZP_TMP0                 // tx = 0
    stz ZP_TMP1                 // ty = 0
!ll_scan:
    lda ROOM_MAP,y

    cmp #T_COIN
    bne !ck_exit+
    inc ZP_COINS_L
    inc ZP_COINS_T
    bra !ll_next+

!ck_exit:
    cmp #T_EXIT
    bne !ck_p1+
    lda ZP_TMP0
    sta ZP_EXIT_TX
    lda ZP_TMP1
    sta ZP_EXIT_TY
    bra !ll_next+

!ck_p1:
    cmp #T_PORT1
    bne !ck_p2+
    lda ZP_TMP0
    sta ZP_P1_TX
    lda ZP_TMP1
    sta ZP_P1_TY
    bra !ll_next+

!ck_p2:
    cmp #T_PORT2
    bne !ck_start+
    lda ZP_TMP0
    sta ZP_P2_TX
    lda ZP_TMP1
    sta ZP_P2_TY
    bra !ll_next+

!ck_start:
    cmp #T_START
    bne !ck_bat+
    lda ZP_TMP0
    sta ZP_PLR_TX
    lda ZP_TMP1
    sta ZP_PLR_TY
    lda #T_AIR
    sta ROOM_MAP,y
    bra !ll_next+

!ck_bat:
    cmp #T_BAT_H
    bne !ck_skull+
    lda #T_AIR
    sta ROOM_MAP,y
    lda #$00                    // Type 0 = Horizontal Bat
    jsr spawn_enemy_at_tmp
    bra !ll_next+

!ck_skull:
    cmp #T_SKULL_V
    bne !ll_next+
    lda #T_AIR
    sta ROOM_MAP,y
    lda #$01                    // Type 1 = Vertical Skull
    jsr spawn_enemy_at_tmp

!ll_next:
    inc ZP_TMP0
    lda ZP_TMP0
    cmp #MAP_W
    bcc !ll_same_r+
    stz ZP_TMP0
    inc ZP_TMP1
!ll_same_r:
    iny
    cpy #MAP_SIZE
    bcc !ll_scan-

    // Compute player pixel coords from (ZP_PLR_TX, ZP_PLR_TY)
    jsr sync_player_pixels

    // Draw entire 20x12 room onto VIC screen (rows 1..24)
    jsr draw_full_room

    // Draw Top HUD (Row 0), update LCD & VIA Port B LEDs
    jsr draw_hud
    jsr update_lcd_play
    jsr update_coin_leds
    jsr update_player_sprite
    jsr update_enemy_sprites
    rts

// Spawn enemy of type A (0=Bat, 1=Skull) at tile (ZP_TMP0, ZP_TMP1); preserves Y
spawn_enemy_at_tmp:
    phy
    ldx ZP_EN_CNT
    cpx #MAX_ENEMIES
    bcs !se_full+
    sta EN_TYPE,x
    // Compute pixel X = ZP_TMP0 * 16 (9-bit)
    lda ZP_TMP0
    stz ZP_TMP2
    asl
    rol ZP_TMP2
    asl
    rol ZP_TMP2
    asl
    rol ZP_TMP2
    asl
    rol ZP_TMP2
    sta EN_XL,x
    lda ZP_TMP2
    sta EN_XH,x
    // Compute pixel Y = 8 + ZP_TMP1 * 16
    lda ZP_TMP1
    asl
    asl
    asl
    asl
    clc
    adc #8
    sta EN_Y,x
    // Alternate initial direction across enemies for lively patterns
    txa
    and #$01
    sta EN_DIR,x
    // Bats move at 2 px/frame; Skulls move at 1 px/frame (2 px/frame on floors 15+)
    lda EN_TYPE,x
    beq !se_fast+
    lda ZP_CUR_LVL
    cmp #14
    bcs !se_fast+
    lda #$01
    bra !se_spd+
!se_fast:
    lda #$02
!se_spd:
    sta EN_SPD,x
    inc ZP_EN_CNT
!se_full:
    ply
    rts

// ============================================================================
// Gameplay Update (ST_PLAY — 60 Hz)
// ============================================================================
update_play:
    // 1. Poll keyboard & buffer directional input
    jsr poll_key
    bcc !no_inp+
    cmp #$1B                    // Plain ESC -> Title Screen
    bne !ck_r+
    jsr enter_title
    rts
!ck_r:
    cmp #'R'
    bne !ck_m+
    lda #SFX_LAND
    jsr sfx_play
    jsr load_current_level
    rts
!ck_m:
    cmp #'M'
    bne !ck_nxt+
    jsr toggle_music
    bra !no_inp+
!ck_nxt:
    cmp #']'
    bne !ck_prv+
    inc ZP_CUR_LVL
    lda ZP_CUR_LVL
    cmp #NUM_LEVELS
    bcc !sk_go+
    stz ZP_CUR_LVL
!sk_go:
    jsr load_current_level
    rts
!ck_prv:
    cmp #'['
    bne !ck_dirs+
    lda ZP_CUR_LVL
    beq !sk_wrap+
    dec ZP_CUR_LVL
    bra !sk_go-
!sk_wrap:
    lda #(NUM_LEVELS - 1)
    sta ZP_CUR_LVL
    bra !sk_go-

!ck_dirs:
    jsr key_to_dir
    beq !no_inp+
    sta ZP_BUF_DIR
!no_inp:

    // 2. If player is idle, try launching a buffered dash!
    lda ZP_PLR_DIR
    bne !do_dash+
    lda ZP_BUF_DIR
    beq !after_plr+
    jsr try_start_dash
    stz ZP_BUF_DIR
    bra !after_plr+

!do_dash:
    // 3. Advance dashing player by 4 pixels per frame
    jsr step_player_dash
    lda ZP_STATE
    cmp #ST_PLAY
    beq !after_plr+
    rts                         // Died or cleared floor during dash!

!after_plr:
    // 4. Move all patrolling Batz & Skullz + check pixel collision with player
    jsr update_enemies
    lda ZP_STATE
    cmp #ST_PLAY
    beq !still_alive+
    rts

!still_alive:
    // 5. Update sprites & periodic tile animations (coins / open vortex / runes)
    jsr update_player_sprite
    jsr update_enemy_sprites
    jsr update_dust_sprite
    jsr animate_room_tiles
    rts

// Map ASCII / arrow key in A to DIR_UP..DIR_RIGHT (or 0 if not a direction)
key_to_dir:
    cmp #$81; beq !d_up+        // Up Arrow
    cmp #'W'; beq !d_up+
    cmp #'I'; beq !d_up+
    cmp #$82; beq !d_dn+        // Down Arrow
    cmp #'S'; beq !d_dn+
    cmp #'K'; beq !d_dn+
    cmp #$83; beq !d_lt+        // Left Arrow
    cmp #'A'; beq !d_lt+
    cmp #'J'; beq !d_lt+
    cmp #$84; beq !d_rt+        // Right Arrow
    cmp #'D'; beq !d_rt+
    cmp #'L'; beq !d_rt+
    lda #DIR_NONE
    rts
!d_up: lda #DIR_UP; rts
!d_dn: lda #DIR_DOWN; rts
!d_lt: lda #DIR_LEFT; rts
!d_rt: lda #DIR_RIGHT; rts

// Try to launch dash in direction A from current tile (ZP_PLR_TX, ZP_PLR_TY)
try_start_dash:
    sta ZP_TMP3                 // Candidate direction (1..4)
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    jsr offset_tile_by_dir      // (X, Y) = adjacent tile in direction A
    jsr get_tile_xy             // A = tile ID
    cmp #T_WALL
    beq !tsd_blocked+
    cmp #T_CRUMBLE
    beq !tsd_blocked+

    // Path is open! If resting against a crumbling stone, shatter it now!
    lda ZP_REST_CR
    cmp #$FF
    beq !tsd_no_cr+
    jsr shatter_crumble_idx
    lda #$FF
    sta ZP_REST_CR
!tsd_no_cr:
    // Spawn dust puff at launch point
    lda ZP_PLR_PXL; sta ZP_DUST_XL
    lda ZP_PLR_PXH; sta ZP_DUST_XH
    lda ZP_PLR_PY;  sta ZP_DUST_Y
    lda #COL_LTGREY; sta ZP_DUST_COL
    lda #8; sta ZP_DUST_TMR

    // Set sprite horizontal facing for Left/Right dashes
    lda ZP_TMP3
    sta ZP_PLR_DIR
    stz ZP_PLR_SUB
    stz ZP_JUST_WRP
    cmp #DIR_LEFT
    bne !ck_rf+
    lda ZP_PLR_FLP
    ora #$04                    // FLIP_H
    sta ZP_PLR_FLP
    bra !tsd_sfx+
!ck_rf:
    cmp #DIR_RIGHT
    bne !tsd_sfx+
    lda ZP_PLR_FLP
    and #$FB                    // Clear FLIP_H
    sta ZP_PLR_FLP
!tsd_sfx:
    lda #SFX_DASH
    jsr sfx_play
    rts
!tsd_blocked:
    rts

// Advance active dash by 4 pixels (4 frames = 16 px = 1 tile)
step_player_dash:
    lda ZP_PLR_DIR
    cmp #DIR_UP
    beq !mv_u+
    cmp #DIR_DOWN
    beq !mv_d+
    cmp #DIR_LEFT
    beq !mv_l+
    // DIR_RIGHT: PX += 4
    clc
    lda ZP_PLR_PXL
    adc #4
    sta ZP_PLR_PXL
    bcc !mv_sub+
    inc ZP_PLR_PXH
    bra !mv_sub+
!mv_l:
    sec
    lda ZP_PLR_PXL
    sbc #4
    sta ZP_PLR_PXL
    bcs !mv_sub+
    dec ZP_PLR_PXH
    bra !mv_sub+
!mv_u:
    sec
    lda ZP_PLR_PY
    sbc #4
    sta ZP_PLR_PY
    bra !mv_sub+
!mv_d:
    clc
    lda ZP_PLR_PY
    adc #4
    sta ZP_PLR_PY

!mv_sub:
    inc ZP_PLR_SUB
    lda ZP_PLR_SUB
    cmp #4
    bcs !spd_tile+
    rts
!spd_tile:
    stz ZP_PLR_SUB

    // Reached exact next tile center! Update (ZP_PLR_TX, ZP_PLR_TY)
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    lda ZP_PLR_DIR
    jsr offset_tile_by_dir
    stx ZP_PLR_TX
    sty ZP_PLR_TY
    jsr sync_player_pixels

    // Inspect tile just entered at (ZP_PLR_TX, ZP_PLR_TY)
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    jsr get_tile_xy

    // 1. Spikes / Hazard -> Instant Death!
    cmp #T_SPK_U
    bcc !not_spk+
    cmp #(T_SPK_X + 1)
    bcs !not_spk+
    jmp trigger_player_death
!not_spk:

    // 2. Gold Coin -> Collect!
    cmp #T_COIN
    bne !not_coin+
    jsr collect_coin_here
    bra !check_ahead+
!not_coin:

    // 3. Exit Portal -> Win if all coins collected!
    cmp #T_EXIT
    bne !not_exit+
    lda ZP_PORT_OPN
    beq !check_ahead+
    jmp trigger_level_clear
!not_exit:

    // 4. Anchor Stop-Ring -> Stop cleanly centered here!
    cmp #T_RING
    bne !not_ring+
    stz ZP_PLR_DIR
    stz ZP_JUST_WRP
    lda #SFX_LAND
    jsr sfx_play
    rts
!not_ring:

    // 5. Magic Teleporter 1 -> Warp to Portal 2!
    cmp #T_PORT1
    bne !not_p1+
    lda ZP_JUST_WRP
    bne !clr_wrp+
    lda ZP_P2_TX
    cmp #$FF
    beq !check_ahead+
    sta ZP_PLR_TX
    lda ZP_P2_TY
    sta ZP_PLR_TY
    jsr do_portal_warp
    bra !check_ahead+
!not_p1:

    // 6. Magic Teleporter 2 -> Warp to Portal 1!
    cmp #T_PORT2
    bne !clr_wrp+
    lda ZP_JUST_WRP
    bne !clr_wrp+
    lda ZP_P1_TX
    cmp #$FF
    beq !check_ahead+
    sta ZP_PLR_TX
    lda ZP_P1_TY
    sta ZP_PLR_TY
    jsr do_portal_warp
    bra !check_ahead+

!clr_wrp:
    stz ZP_JUST_WRP

!check_ahead:
    // Look ahead at the NEXT tile in ZP_PLR_DIR: stop if WALL or CRUMBLE!
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    lda ZP_PLR_DIR
    jsr offset_tile_by_dir
    jsr get_tile_xy             // A = tile ID, Y = room index (0..239)
    cmp #T_WALL
    beq !stop_wall+
    cmp #T_CRUMBLE
    beq !stop_crumble+
!spd_done:
    rts

!stop_crumble:
    // Remember this crumbling block index so it shatters when player dashes off!
    sty ZP_REST_CR
!stop_wall:
    stz ZP_PLR_DIR
    stz ZP_JUST_WRP
    jsr update_ceiling_flip
    lda #SFX_LAND
    jsr sfx_play
    rts

// Complete a teleport jump: sync pixel position, spawn purple sparkle, play warp SFX
do_portal_warp:
    lda #$01
    sta ZP_JUST_WRP
    jsr sync_player_pixels
    lda ZP_PLR_PXL; sta ZP_DUST_XL
    lda ZP_PLR_PXH; sta ZP_DUST_XH
    lda ZP_PLR_PY;  sta ZP_DUST_Y
    lda #COL_CYAN;  sta ZP_DUST_COL
    lda #10;        sta ZP_DUST_TMR
    lda #SFX_WARP
    jsr sfx_play
    rts

// Collect coin at (ZP_PLR_TX, ZP_PLR_TY)
collect_coin_here:
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    jsr calc_room_idx           // Y = ty*20 + tx
    lda #T_AIR
    sta ROOM_MAP,y
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    lda #T_AIR
    jsr draw_tile_xy

    // Gold sparkle particle at coin spot
    lda ZP_PLR_PXL; sta ZP_DUST_XL
    lda ZP_PLR_PXH; sta ZP_DUST_XH
    lda ZP_PLR_PY;  sta ZP_DUST_Y
    lda #COL_YELLOW; sta ZP_DUST_COL
    lda #8; sta ZP_DUST_TMR

    // Score += 100
    clc
    lda ZP_SCORE_L
    adc #100
    sta ZP_SCORE_L
    bcc !sc_nc+
    inc ZP_SCORE_H
!sc_nc:
    dec ZP_COINS_L
    bne !coin_sfx+

    // All coins collected -> OPEN THE EXIT PORTAL!
    lda #$01
    sta ZP_PORT_OPN
    ldx ZP_EXIT_TX
    ldy ZP_EXIT_TY
    lda #T_EXIT
    jsr draw_tile_xy
    lda #SFX_UNLOCK
    jsr sfx_play
    bra !coin_hud+

!coin_sfx:
    lda #SFX_COIN
    jsr sfx_play

!coin_hud:
    jsr draw_hud
    jsr update_coin_leds
    jsr update_lcd_play
    rts

// Shatter crumbling block at ROOM_MAP index A (0..239)
shatter_crumble_idx:
    tay
    lda #T_AIR
    sta ROOM_MAP,y
    // Convert index Y -> (tx, ty) via repeated subtraction of 20
    tya
    ldy #$00
!sc_div:
    cmp #MAP_W
    bcc !sc_got+
    sec
    sbc #MAP_W
    iny
    bra !sc_div-
!sc_got:
    tax                         // X = tx, Y = ty
    lda #T_AIR
    jsr draw_tile_xy
    lda #SFX_CRUMBLE
    jsr sfx_play
    rts

// Flip explorer vertically if clinging to a ceiling (wall above, air below)
update_ceiling_flip:
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    dey
    jsr get_tile_xy
    cmp #T_WALL
    beq !ucf_top+
    cmp #T_CRUMBLE
    bne !ucf_norm+
!ucf_top:
    ldx ZP_PLR_TX
    ldy ZP_PLR_TY
    iny
    jsr get_tile_xy
    cmp #T_WALL
    beq !ucf_norm+
    cmp #T_CRUMBLE
    beq !ucf_norm+
    lda ZP_PLR_FLP
    ora #$08                    // FLIP_V (clinging upside-down on ceiling!)
    sta ZP_PLR_FLP
    rts
!ucf_norm:
    lda ZP_PLR_FLP
    and #$F7
    sta ZP_PLR_FLP
    rts

// ============================================================================
// Death & Level Clear States (ST_DEAD, ST_CLEAR, ST_VICTORY)
// ============================================================================
trigger_player_death:
    lda #ST_DEAD
    sta ZP_STATE
    stz ZP_PLR_DIR
    lda #22
    sta ZP_ST_TMR
    lda #COL_RED
    sta VIC_BORDER
    inc ZP_DEATH_L
    bne !td_nc+
    inc ZP_DEATH_H
!td_nc:
    jsr draw_hud
    lda #SFX_DIE
    jsr sfx_play
    rts

update_dead:
    // Animate death burst sprite (Sprite 0)
    lda ZP_ST_TMR
    and #$04
    beq !ud_f0+
    lda #G_SPR_DIE1
    bra !ud_s+
!ud_f0:
    lda #G_SPR_DIE0
!ud_s:
    sta VIC_SPRITES + SPR_GLYPH
    lda #COL_RED
    sta VIC_SPRITES + SPR_COLOR
    dec ZP_ST_TMR
    bne !ud_wait+
    // Instant auto-restart of current floor!
    jsr load_current_level
!ud_wait:
    rts

trigger_level_clear:
    lda #ST_CLEAR
    sta ZP_STATE
    stz ZP_PLR_DIR
    lda #36
    sta ZP_ST_TMR
    lda #COL_CYAN
    sta VIC_BORDER
    // Bonus +500 points for clearing a floor!
    clc
    lda ZP_SCORE_L
    adc #<500
    sta ZP_SCORE_L
    lda ZP_SCORE_H
    adc #>500
    sta ZP_SCORE_H
    jsr draw_hud
    lda #SFX_CLEAR
    jsr sfx_play

    // Flash "FLOOR CLEARED!" banner across center row 12
    lda #12
    jsr set_row_ptrs
    lda #COL_LTGREEN
    sta ZP_ATTR
    ldx #<str_cleared
    ldy #>str_cleared
    lda #12
    jsr draw_str_at
    rts

update_clear:
    // Pulse border Cyan/Green during celebration
    lda ZP_ST_TMR
    and #$04
    beq !uc_c+
    lda #COL_GREEN
    bra !uc_b+
!uc_c:
    lda #COL_CYAN
!uc_b:
    sta VIC_BORDER
    dec ZP_ST_TMR
    bne !uc_wait+

    // Advance to next floor, or Victory if all 20 floors conquered!
    inc ZP_CUR_LVL
    lda ZP_CUR_LVL
    cmp #NUM_LEVELS
    bcc !uc_next+
    jmp enter_victory
!uc_next:
    jsr load_current_level
!uc_wait:
    rts

enter_victory:
    lda #ST_VICTORY
    sta ZP_STATE
    lda #COL_GREEN
    sta VIC_BORDER
    lda #$01
    sta VIC_CMD
    jsr hide_all_sprites
    lda #$FF
    sta VIA_ORB                 // All 8 LEDs lit in victory!

    lda #5; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_vic1; ldy #>str_vic1; lda #7; jsr draw_str_at

    lda #7; jsr set_row_ptrs
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_vic2; ldy #>str_vic2; lda #6; jsr draw_str_at

    lda #11; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_vic_sc; ldy #>str_vic_sc; lda #10; jsr draw_str_at
    lda ZP_SCORE_L; sta ZP_DEC_L
    lda ZP_SCORE_H; sta ZP_DEC_H
    lda #COL_YELLOW; sta ZP_ATTR
    ldy #23; jsr print_dec16

    lda #13; jsr set_row_ptrs
    lda #COL_LTRED; sta ZP_ATTR
    ldx #<str_vic_dt; ldy #>str_vic_dt; lda #10; jsr draw_str_at
    lda ZP_DEATH_L; sta ZP_DEC_L
    lda ZP_DEATH_H; sta ZP_DEC_H
    lda #COL_WHITE; sta ZP_ATTR
    ldy #23; jsr print_dec16

    lda #18; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_vic_key; ldy #>str_vic_key; lda #6; jsr draw_str_at

    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    ldx #<str_lcd_win1; ldy #>str_lcd_win1; jsr lcd_putstr
    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_win2; ldy #>str_lcd_win2; jsr lcd_putstr
    rts

update_victory:
    // Celebrate with Explorer + swirling coins sprites
    lda #152; sta VIC_SPRITES + SPR_X_LO
    stz VIC_SPRITES + SPR_X_HI
    lda #78; sta VIC_SPRITES + SPR_Y
    lda #G_SPR_IDLE; sta VIC_SPRITES + SPR_GLYPH
    lda #COL_LTGREEN; sta VIC_SPRITES + SPR_COLOR
    lda #$03; sta VIC_SPRITES + SPR_FLAGS

    jsr poll_key
    bcc !uv_done+
    cmp #' '
    beq !uv_go+
    cmp #$0D
    beq !uv_go+
    cmp #$1B
    beq !uv_go+
!uv_done:
    rts
!uv_go:
    stz ZP_TITLE_FL
    jsr enter_title
    rts

// ============================================================================
// Enemy Patrol AI & Pixel-Box Collision (Up to 6 Enemies: Batz & Skullz)
// ============================================================================
update_enemies:
    ldx #$00
!ue_lp:
    cpx ZP_EN_CNT
    bcc !ue_do+
    rts
!ue_do:
    stx ZP_TMP3                 // Save enemy index

    lda EN_TYPE,x
    bne !ue_vert+

    // --- Horizontal Bat (EN_TYPE == 0) ---
    lda EN_XL,x
    and #$0F
    bne !ue_h_move+
    // Tile-aligned! Check tile ahead before moving
    jsr enemy_tile_coords       // X=tx, Y=ty
    lda EN_DIR,x
    beq !ue_h_chk_r+
    dex                         // Looking Left
    bra !ue_h_chk+
!ue_h_chk_r:
    inx                         // Looking Right
!ue_h_chk:
    jsr get_tile_xy
    jsr is_enemy_blocker
    beq !ue_h_move+
    // Blocked! Reverse direction
    ldx ZP_TMP3
    lda EN_DIR,x
    eor #$01
    sta EN_DIR,x
!ue_h_move:
    ldx ZP_TMP3
    lda EN_DIR,x
    bne !ue_h_sub+
    // Move Right by EN_SPD
    clc
    lda EN_XL,x
    adc EN_SPD,x
    sta EN_XL,x
    bcc !ue_col+
    inc EN_XH,x
    bra !ue_col+
!ue_h_sub:
    // Move Left by EN_SPD
    sec
    lda EN_XL,x
    sbc EN_SPD,x
    sta EN_XL,x
    bcs !ue_col+
    dec EN_XH,x
    bra !ue_col+

    // --- Vertical Skull (EN_TYPE == 1) ---
!ue_vert:
    lda EN_Y,x
    sec
    sbc #8
    and #$0F
    bne !ue_v_move+
    jsr enemy_tile_coords       // X=tx, Y=ty
    lda EN_DIR,x
    beq !ue_v_chk_d+
    dey                         // Looking Up
    bra !ue_v_chk+
!ue_v_chk_d:
    iny                         // Looking Down
!ue_v_chk:
    jsr get_tile_xy
    jsr is_enemy_blocker
    beq !ue_v_move+
    ldx ZP_TMP3
    lda EN_DIR,x
    eor #$01
    sta EN_DIR,x
!ue_v_move:
    ldx ZP_TMP3
    lda EN_DIR,x
    bne !ue_v_sub+
    clc
    lda EN_Y,x
    adc EN_SPD,x
    sta EN_Y,x
    bra !ue_col+
!ue_v_sub:
    sec
    lda EN_Y,x
    sbc EN_SPD,x
    sta EN_Y,x

    // --- Fair 11x11 Pixel Collision Check vs Explorer ---
!ue_col:
    ldx ZP_TMP3
    // |PLR_PY - EN_Y[x]| < 11 ?
    sec
    lda ZP_PLR_PY
    sbc EN_Y,x
    bcs !dy_pos+
    eor #$FF
    inc
!dy_pos:
    cmp #11
    bcs !ue_next+

    // 16-bit |PLR_PX - EN_X[x]| < 11 ?
    sec
    lda ZP_PLR_PXL
    sbc EN_XL,x
    sta ZP_TMP0
    lda ZP_PLR_PXH
    sbc EN_XH,x
    bpl !dx_pos+
    // Negative -> compute EN_X - PLR_PX cleanly
    sec
    lda EN_XL,x
    sbc ZP_PLR_PXL
    sta ZP_TMP0
    lda EN_XH,x
    sbc ZP_PLR_PXH
!dx_pos:
    bne !ue_next+               // High byte != 0 -> >= 256 px apart
    lda ZP_TMP0
    cmp #11
    bcs !ue_next+

    // HIT! Explorer touched an enemy!
    jmp trigger_player_death

!ue_next:
    ldx ZP_TMP3
    inx
    jmp !ue_lp-

// Compute enemy[X] tile coords -> X = tx (0..19), Y = ty (0..11)
enemy_tile_coords:
    // tx = ((EN_XH << 8) | EN_XL) >> 4
    lda EN_XH,x
    sta ZP_TMP0
    lda EN_XL,x
    lsr ZP_TMP0; ror
    lsr ZP_TMP0; ror
    lsr ZP_TMP0; ror
    lsr ZP_TMP0; ror
    pha                         // Save tx
    lda EN_Y,x
    sec
    sbc #8
    lsr; lsr; lsr; lsr
    tay                         // Y = ty
    pla
    tax                         // X = tx
    rts

// Return A=1 if tile A blocks enemies (wall, crumble, or spikes), else A=0
is_enemy_blocker:
    cmp #T_WALL
    beq !ieb_y+
    cmp #T_CRUMBLE
    beq !ieb_y+
    cmp #T_SPK_U
    bcc !ieb_n+
    cmp #(T_SPK_X + 1)
    bcc !ieb_y+
!ieb_n:
    lda #$00
    rts
!ieb_y:
    lda #$01
    rts

// ============================================================================
// Hardware Sprite Rendering (Sprites 0..7)
// ============================================================================
update_player_sprite:
    lda ZP_PLR_PXL
    sta VIC_SPRITES + 0*8 + SPR_X_LO
    lda ZP_PLR_PXH
    sta VIC_SPRITES + 0*8 + SPR_X_HI
    lda ZP_PLR_PY
    sta VIC_SPRITES + 0*8 + SPR_Y
    lda ZP_PLR_DIR
    beq !ups_idle+
    lda #G_SPR_DASH
    bra !ups_g+
!ups_idle:
    lda #G_SPR_IDLE
!ups_g:
    sta VIC_SPRITES + 0*8 + SPR_GLYPH
    lda #COL_LTGREEN
    sta VIC_SPRITES + 0*8 + SPR_COLOR
    lda ZP_PLR_FLP
    ora #$03                    // EN + 2x (16x16)
    sta VIC_SPRITES + 0*8 + SPR_FLAGS
    rts

update_enemy_sprites:
    ldx #$00
    ldy #$08                    // Sprite offset starts at Sprite 1 ($08)
!ues_lp:
    cpx ZP_EN_CNT
    bcs !ues_off+

    lda EN_XL,x
    sta VIC_SPRITES + SPR_X_LO,y
    lda EN_XH,x
    sta VIC_SPRITES + SPR_X_HI,y
    lda EN_Y,x
    sta VIC_SPRITES + SPR_Y,y

    lda EN_TYPE,x
    bne !ues_skl+
    // Flapping Bat
    lda ZP_TICK
    and #$08
    beq !ues_b0+
    lda #G_SPR_BAT1
    bra !ues_bg+
!ues_b0:
    lda #G_SPR_BAT0
!ues_bg:
    sta VIC_SPRITES + SPR_GLYPH,y
    lda #COL_PURPLE
    sta VIC_SPRITES + SPR_COLOR,y
    lda EN_DIR,x
    beq !ues_br+
    lda #$07                    // EN + 2x + FLIP_H (facing left)
    bra !ues_fl+
!ues_br:
    lda #$03                    // EN + 2x
    bra !ues_fl+

!ues_skl:
    // Floating Skull
    lda ZP_TICK
    and #$10
    beq !ues_s0+
    lda #G_SPR_SKL1
    bra !ues_sg+
!ues_s0:
    lda #G_SPR_SKL0
!ues_sg:
    sta VIC_SPRITES + SPR_GLYPH,y
    lda #COL_LTRED
    sta VIC_SPRITES + SPR_COLOR,y
    lda #$03                    // EN + 2x
!ues_fl:
    sta VIC_SPRITES + SPR_FLAGS,y

    tya
    clc
    adc #$08
    tay
    inx
    bra !ues_lp-

!ues_off:
    // Disable any unused enemy sprites (up to Sprite 6)
    cpy #$38
    bcs !ues_done+
    lda #$00
    sta VIC_SPRITES + SPR_FLAGS,y
    tya
    clc
    adc #$08
    tay
    bra !ues_off-
!ues_done:
    rts

update_dust_sprite:
    lda ZP_DUST_TMR
    beq !uds_off+
    dec ZP_DUST_TMR
    lda ZP_DUST_XL; sta VIC_SPRITES + 7*8 + SPR_X_LO
    lda ZP_DUST_XH; sta VIC_SPRITES + 7*8 + SPR_X_HI
    lda ZP_DUST_Y;  sta VIC_SPRITES + 7*8 + SPR_Y
    lda #G_SPR_DUST; sta VIC_SPRITES + 7*8 + SPR_GLYPH
    lda ZP_DUST_COL; sta VIC_SPRITES + 7*8 + SPR_COLOR
    lda #$03; sta VIC_SPRITES + 7*8 + SPR_FLAGS
    rts
!uds_off:
    stz VIC_SPRITES + 7*8 + SPR_FLAGS
    rts

hide_all_sprites:
    ldx #$00
!has_lp:
    stz VIC_SPRITES + SPR_FLAGS,x
    txa
    clc
    adc #$08
    tax
    cpx #$40
    bcc !has_lp-
    rts

// ============================================================================
// Tile & Room Rendering (20x12 Tiles of 16x16 Pixels = 40x24 Chars, Rows 1..24)
// ============================================================================
draw_full_room:
    stz ZP_TMP1                 // ty = 0..11
!dfr_row:
    stz ZP_TMP0                 // tx = 0..19
!dfr_col:
    ldx ZP_TMP0
    ldy ZP_TMP1
    jsr get_tile_xy
    ldx ZP_TMP0
    ldy ZP_TMP1
    jsr draw_tile_xy
    inc ZP_TMP0
    lda ZP_TMP0
    cmp #MAP_W
    bcc !dfr_col-
    inc ZP_TMP1
    lda ZP_TMP1
    cmp #MAP_H
    bcc !dfr_row-
    rts

// Periodically animate Coins, Open Exit Portal, and Teleport Runes (~5 Hz)
animate_room_tiles:
    lda ZP_TICK
    and #$0B
    bne !art_done+
    lda ZP_ANIM_PH
    eor #$01
    sta ZP_ANIM_PH

    // Redraw Open Exit Portal vortex animation
    lda ZP_PORT_OPN
    beq !art_port+
    ldx ZP_EXIT_TX
    ldy ZP_EXIT_TY
    lda #T_EXIT
    jsr draw_tile_xy

!art_port:
    // Shimmer Teleport Runes if present
    lda ZP_P1_TX
    cmp #$FF
    beq !art_coins+
    tax
    ldy ZP_P1_TY
    lda #T_PORT1
    jsr draw_tile_xy
    ldx ZP_P2_TX
    ldy ZP_P2_TY
    lda #T_PORT2
    jsr draw_tile_xy

!art_coins:
    // Scan ROOM_MAP and animate remaining coins
    ldy #$00
    stz ZP_TMP0                 // tx
    stz ZP_TMP1                 // ty
!art_c_lp:
    lda ROOM_MAP,y
    cmp #T_COIN
    bne !art_c_nxt+
    phy
    ldx ZP_TMP0
    ldy ZP_TMP1
    lda #T_COIN
    jsr draw_tile_xy
    ply
!art_c_nxt:
    inc ZP_TMP0
    lda ZP_TMP0
    cmp #MAP_W
    bcc !art_c_sr+
    stz ZP_TMP0
    inc ZP_TMP1
!art_c_sr:
    iny
    cpy #MAP_SIZE
    bcc !art_c_lp-
!art_done:
    rts

// Draw 16x16 tile A at tile coords (X = tx 0..19, Y = ty 0..11)
// Preserves ZP_TMP0 / ZP_TMP1!
draw_tile_xy:
    phx
    phy
    sta ZP_TMP2                 // Save tile ID
    // Screen char col = tx * 2, top char row = 1 + ty * 2
    txa
    asl
    sta ZP_COL
    tya
    asl
    inc
    pha                         // Push top char row (1..23)

    // Pick base glyph (A) and color attribute (ZP_ATTR) from tile ID
    lda ZP_TMP2
    beq !dt_air+
    cmp #T_WALL
    beq !dt_wall+
    cmp #T_COIN
    beq !dt_coin+
    cmp #T_EXIT
    beq !dt_exit+
    cmp #T_PORT1
    bcs !dt_portal+

    // Static tiles 4..10 (T_SPK_U..T_RING): fast lookup table!
    sec
    sbc #T_SPK_U
    tax
    lda tile_col_tbl,x
    sta ZP_ATTR
    lda tile_gly_tbl,x
    jmp !dt_stamp+

!dt_portal:
    // Portal 1 or Portal 2
    lda ZP_ANIM_PH
    beq !dt_pc1+
    lda #COL_CYAN
    bra !dt_pc2+
!dt_pc1:
    lda #COL_PURPLE
!dt_pc2:
    sta ZP_ATTR
    lda #G_PORTAL
    bra !dt_stamp+

!dt_air:
    lda #COL_BLACK
    sta ZP_ATTR
    pla                         // Top char row
    pha
    jsr set_row_ptrs
    ldy ZP_COL
    lda #' '; jsr plot_y; iny; jsr plot_y
    pla
    inc
    jsr set_row_ptrs
    ldy ZP_COL
    lda #' '; jsr plot_y; iny; jsr plot_y
    ply
    plx
    rts

!dt_wall:
    // Use carved border masonry on perimeter (tx=0,19 or ty=0,11), regular bricks inside
    cpx #0; beq !dw_bdr+
    cpx #19; beq !dw_bdr+
    cpy #0; beq !dw_bdr+
    cpy #11; beq !dw_bdr+
    lda ZP_WALL_IN
    sta ZP_ATTR
    lda #G_WALL
    bra !dt_stamp+
!dw_bdr:
    lda ZP_WALL_OUT
    sta ZP_ATTR
    lda #G_WALL_ALT
    bra !dt_stamp+

!dt_coin:
    lda #COL_YELLOW
    sta ZP_ATTR
    lda ZP_ANIM_PH
    beq !dc_f0+
    lda #G_COIN1
    bra !dt_stamp+
!dc_f0:
    lda #G_COIN0
    bra !dt_stamp+

!dt_exit:
    lda ZP_PORT_OPN
    bne !de_open+
    lda #COL_DKGREY
    sta ZP_ATTR
    lda #G_EXIT_LK
    bra !dt_stamp+
!de_open:
    lda ZP_ANIM_PH
    beq !de_f0+
    lda #COL_LTBLUE
    sta ZP_ATTR
    lda #G_EXIT_OP1
    bra !dt_stamp+
!de_f0:
    lda #COL_CYAN
    sta ZP_ATTR
    lda #G_EXIT_OP0

!dt_stamp:
    sta ZP_TMP2                 // Base glyph (g, g+1, g+2, g+3)
    pla                         // Top char row
    pha
    jsr set_row_ptrs
    ldy ZP_COL
    lda ZP_TMP2; jsr plot_y
    iny
    inc
    jsr plot_y
    pla
    inc
    jsr set_row_ptrs
    ldy ZP_COL
    lda ZP_TMP2
    clc
    adc #2
    jsr plot_y
    iny
    inc
    jsr plot_y
    ply
    plx
    rts

tile_gly_tbl:
    .byte G_SPK_U, G_SPK_D, G_SPK_L, G_SPK_R, G_SPK_X, G_CRUMBLE, G_RING
tile_col_tbl:
    .byte COL_LTGREY, COL_LTGREY, COL_LTGREY, COL_LTGREY, COL_RED, COL_ORANGE, COL_LTBLUE

// ============================================================================
// Top HUD Bar (Row 0: "FL:01/20 COINS:00/04 DTH:000 SC:00000")
// ============================================================================
draw_hud:
    lda #0
    jsr set_row_ptrs

    // Fill Row 0 with deep blue background bar
    lda #((COL_BLUE << 4) | COL_WHITE)
    sta ZP_ATTR
    lda #' '
    ldy #0
!dh_clr:
    jsr plot_y
    iny
    cpy #40
    bcc !dh_clr-

    // "FL:" + 001/200 (cols 1..10)
    lda #((COL_BLUE << 4) | COL_CYAN)
    sta ZP_ATTR
    ldx #<str_hud_fl; ldy #>str_hud_fl; lda #1; jsr draw_str_at
    lda #((COL_BLUE << 4) | COL_WHITE)
    sta ZP_ATTR
    lda ZP_CUR_LVL; inc; ldy #4; jsr print_dec3
    lda #'/'; ldy #7; jsr plot_y
    lda #NUM_LEVELS; ldy #8; jsr print_dec3

    // "COINS:" + collected/total (cols 12..22)
    lda #((COL_BLUE << 4) | COL_YELLOW)
    sta ZP_ATTR
    ldx #<str_hud_cn; ldy #>str_hud_cn; lda #12; jsr draw_str_at
    lda ZP_COINS_T
    sec
    sbc ZP_COINS_L
    ldy #18; jsr print_dec2
    lda #'/'; ldy #20; jsr plot_y
    lda ZP_COINS_T; ldy #21; jsr print_dec2

    // "D:" + deaths (cols 24..27)
    lda #((COL_BLUE << 4) | COL_LTRED)
    sta ZP_ATTR
    ldx #<str_hud_dt; ldy #>str_hud_dt; lda #24; jsr draw_str_at
    lda ZP_DEATH_L
    cmp #100
    bcc !dh_d2+
    lda #99
!dh_d2:
    ldy #26; jsr print_dec2

    // "SC:" + 5-digit score (cols 29..36)
    lda #((COL_BLUE << 4) | COL_LTGREEN)
    sta ZP_ATTR
    ldx #<str_hud_sc; ldy #>str_hud_sc; lda #29; jsr draw_str_at
    lda ZP_SCORE_L; sta ZP_DEC_L
    lda ZP_SCORE_H; sta ZP_DEC_H
    lda #((COL_BLUE << 4) | COL_WHITE)
    sta ZP_ATTR
    ldy #32; jsr print_dec16

    // Music indicator at col 38 ('M' or '-')
    lda ZP_MUS_ON
    beq !dh_moff+
    lda #((COL_BLUE << 4) | COL_CYAN)
    sta ZP_ATTR
    lda #$0D                    // Music note glyph from lower ROM!
    bra !dh_mp+
!dh_moff:
    lda #((COL_BLUE << 4) | COL_MDGREY)
    sta ZP_ATTR
    lda #'-'
!dh_mp:
    ldy #38; jsr plot_y
    rts

// Update VIA Port B LEDs to show collected coin progress!
update_coin_leds:
    lda ZP_COINS_T
    sec
    sbc ZP_COINS_L              // Collected count (0..8)
    tax
    lda led_bar_tbl,x
    sta VIA_ORB                 // Updates LEDs without strobing LCD_E!
    rts

// Update 16x2 HD44780 LCD with Zone Name & live 3-digit floor / coin count
update_lcd_play:
    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    ldx ZP_ZONE
    lda zone_name_lo,x
    pha
    lda zone_name_hi,x
    tay
    pla
    tax
    jsr lcd_putstr

    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_fl; ldy #>str_lcd_fl; jsr lcd_putstr
    lda ZP_CUR_LVL; inc; jsr lcd_put_dec3
    lda #' '; jsr lcd_putch
    ldx #<str_lcd_cn; ldy #>str_lcd_cn; jsr lcd_putstr
    lda ZP_COINS_T
    sec
    sbc ZP_COINS_L
    jsr lcd_put_dec2
    lda #'/'; jsr lcd_putch
    lda ZP_COINS_T; jsr lcd_put_dec2
    // Restore LED progress bar on Port B after LCD write
    jmp update_coin_leds

// Compute Dungeon Zone (0..9) from floor index A (0..199)
calc_zone:
    ldx #$00
!cz_lp:
    cmp #20
    bcc !cz_dn+
    sec
    sbc #20
    inx
    bra !cz_lp-
!cz_dn:
    txa
    rts

// ============================================================================
// Coordinate & Map Helpers
// ============================================================================

// Convert (ZP_PLR_TX, ZP_PLR_TY) -> (ZP_PLR_PXL/H, ZP_PLR_PY)
sync_player_pixels:
    lda ZP_PLR_TX
    stz ZP_PLR_PXH
    asl; rol ZP_PLR_PXH
    asl; rol ZP_PLR_PXH
    asl; rol ZP_PLR_PXH
    asl; rol ZP_PLR_PXH
    sta ZP_PLR_PXL
    lda ZP_PLR_TY
    asl; asl; asl; asl
    clc
    adc #8
    sta ZP_PLR_PY
    rts

// Offset (X, Y) by direction A (DIR_UP..DIR_RIGHT)
offset_tile_by_dir:
    cmp #DIR_UP;    beq !ot_u+
    cmp #DIR_DOWN;  beq !ot_d+
    cmp #DIR_LEFT;  beq !ot_l+
    cmp #DIR_RIGHT; beq !ot_r+
    rts
!ot_u: dey; rts
!ot_d: iny; rts
!ot_l: dex; rts
!ot_r: inx; rts

// Compute ROOM_MAP index Y = ty * 20 + tx (input X=tx, Y=ty -> output Y=idx)
calc_room_idx:
    txa
    clc
    adc mul20_tbl,y
    tay
    rts

// Read ROOM_MAP[ty*20 + tx] -> A = tile ID, Y = room index
get_tile_xy:
    jsr calc_room_idx
    lda ROOM_MAP,y
    rts

// ============================================================================
// Low-Level VIC Screen, ACIA Keyboard & LCD Drivers (Self-Contained ROM)
// ============================================================================
set_row_ptrs:
    tax
    lda row_scr_lo,x; sta ZP_SCR_L
    lda row_scr_hi,x; sta ZP_SCR_H
    lda row_col_lo,x; sta ZP_COL_L
    lda row_col_hi,x; sta ZP_COL_H
    rts

plot_y:
    sta (ZP_SCR_L),y
    pha
    lda ZP_ATTR
    sta (ZP_COL_L),y
    pla
    rts

draw_str_at:
    stx ZP_PTR2_L
    sty ZP_PTR2_H
    sta ZP_COL
    ldy #$00
!dsa_lp:
    lda (ZP_PTR2_L),y
    beq !dsa_done+
    phy
    ldy ZP_COL
    sta (ZP_SCR_L),y
    lda ZP_ATTR
    sta (ZP_COL_L),y
    inc ZP_COL
    ply
    iny
    bne !dsa_lp-
!dsa_done:
    rts

// Print 3-digit zero-padded decimal (A = 0..255) at current row, col Y
print_dec3:
    ldx #'0'
!pd3_h:
    cmp #100
    bcc !pd3_o+
    sec
    sbc #100
    inx
    bra !pd3_h-
!pd3_o:
    pha
    txa
    jsr plot_y
    iny
    pla
print_dec2:
    ldx #'0'
!pd2_s:
    cmp #10
    bcc !pd2_o+
    sec
    sbc #10
    inx
    bra !pd2_s-
!pd2_o:
    pha
    txa
    jsr plot_y
    iny
    pla
    clc
    adc #'0'
    jsr plot_y
    rts

// Print 16-bit ZP_DEC_L/H as 5 digits at current row, col Y
print_dec16:
    sty ZP_COL
    ldy #$00
!p16_d:
    ldx #'0'
!p16_s:
    lda ZP_DEC_L
    sec
    sbc dec16_lo,y
    pha
    lda ZP_DEC_H
    sbc dec16_hi,y
    bcc !p16_nx+
    sta ZP_DEC_H
    pla
    sta ZP_DEC_L
    inx
    bra !p16_s-
!p16_nx:
    pla
    phy
    ldy ZP_COL
    txa
    jsr plot_y
    inc ZP_COL
    ply
    iny
    cpy #$05
    bcc !p16_d-
    rts

// Upload 73 custom 8x8 glyphs ($80-$C8 = 584 bytes) to VIC_CHARRAM ($4C00)
load_custom_charset:
    lda #<charset_data
    sta ZP_PTR_L
    lda #>charset_data
    sta ZP_PTR_H
    lda #<VIC_CHARRAM
    sta ZP_PTR2_L
    lda #>VIC_CHARRAM
    sta ZP_PTR2_H
    ldx #3                      // Copy 3 pages (768 B covers all 584 B cleanly)
    ldy #$00
!lcc_lp:
    lda (ZP_PTR_L),y
    sta (ZP_PTR2_L),y
    iny
    bne !lcc_lp-
    inc ZP_PTR_H
    inc ZP_PTR2_H
    dex
    bne !lcc_lp-
    rts

// Non-blocking ACIA Keyboard Poller (translates ANSI Arrows -> $81..$84, a-z -> A-Z)
poll_key:
    lda ACIA_STATUS
    and #$08                    // RDRF
    beq !pk_no+
    lda ACIA_DATA
    cmp #$1B
    bne !pk_uc+
    // Check if ANSI escape sequence follows (ESC [ A/B/C/D)
    lda ACIA_STATUS
    and #$08
    beq !pk_esc+
    lda ACIA_DATA
    cmp #'['
    bne !pk_no+
    // Wait briefly for final byte
!pk_w:
    lda ACIA_STATUS
    and #$08
    beq !pk_w-
    lda ACIA_DATA
    cmp #'A'; beq !pk_up+
    cmp #'B'; beq !pk_dn+
    cmp #'C'; beq !pk_rt+
    cmp #'D'; beq !pk_lt+
!pk_no:
    clc
    rts
!pk_up: lda #$81; sec; rts
!pk_dn: lda #$82; sec; rts
!pk_lt: lda #$83; sec; rts
!pk_rt: lda #$84; sec; rts
!pk_esc: lda #$1B; sec; rts
!pk_uc:
    cmp #'a'
    bcc !pk_ok+
    cmp #'z' + 1
    bcs !pk_ok+
    and #$DF
!pk_ok:
    sec
    rts

ser_putstr:
    stx ZP_PTR2_L
    sty ZP_PTR2_H
    ldy #$00
!sp_lp:
    lda (ZP_PTR2_L),y
    beq !sp_dn+
    sta ACIA_DATA
    iny
    bne !sp_lp-
!sp_dn:
    rts

// HD44780 16x2 LCD Helpers (8-bit VIA PORTB + PA5/PA7)
lcd_cmd:
    sta VIA_ORB
    lda #$00; sta VIA_ORA
    lda #LCD_E; sta VIA_ORA
    lda #$00; sta VIA_ORA
    rts

lcd_putch:
    sta VIA_ORB
    lda #LCD_RS; sta VIA_ORA
    lda #(LCD_RS | LCD_E); sta VIA_ORA
    lda #LCD_RS; sta VIA_ORA
    rts

lcd_init:
    lda #$38; jsr lcd_cmd       // 8-bit, 2-line, 5x8 font
    lda #$0C; jsr lcd_cmd       // Display ON, cursor OFF
    lda #$06; jsr lcd_cmd       // Entry mode increment
lcd_clear:
    lda #$01; jmp lcd_cmd

lcd_goto:
    txa
    cpy #$00
    beq !lg_r0+
    ora #$40
!lg_r0:
    ora #$80
    jmp lcd_cmd

lcd_putstr:
    stx ZP_PTR2_L
    sty ZP_PTR2_H
    ldy #$00
!lps_lp:
    lda (ZP_PTR2_L),y
    beq !lps_dn+
    jsr lcd_putch
    iny
    cpy #16
    bcc !lps_lp-
!lps_dn:
    rts

lcd_put_dec3:
    ldx #'0'
!lp3_h:
    cmp #100
    bcc !lp3_o+
    sec
    sbc #100
    inx
    bra !lp3_h-
!lp3_o:
    pha
    txa
    jsr lcd_putch
    pla
lcd_put_dec2:
    ldx #'0'
!lpd_s:
    cmp #10
    bcc !lpd_o+
    sec
    sbc #10
    inx
    bra !lpd_s-
!lpd_o:
    pha
    txa
    jsr lcd_putch
    pla
    clc
    adc #'0'
    jmp lcd_putch

// ============================================================================
// 3-Voice MOS 6581 SID Chiptune Music Sequencer + Voice 3 SFX Engine
// ============================================================================
sid_init:
    ldx #$18
    lda #$00
!si_clr:
    sta SID_V1_FL,x
    dex
    bpl !si_clr-

    // Master volume = 11/15
    lda #$0B
    sta SID_VOL

    // Voice 1 (Lead Melody): 35% Pulse wave, crisp medieval pluck ADSR
    lda #$00; sta SID_V1_PWL
    lda #$05; sta SID_V1_PWH
    lda #$06; sta SID_V1_AD     // Fast attack, medium decay
    lda #$55; sta SID_V1_SR     // Medium sustain & release

    // Voice 2 (Driving Dungeon Bass): Sawtooth/Triangle punchy bass
    lda #$00; sta SID_V2_PWL
    lda #$08; sta SID_V2_PWH
    lda #$05; sta SID_V2_AD
    lda #$44; sta SID_V2_SR

    stz ZP_MUS_STEP
    lda #$01
    sta ZP_MUS_TMR
    stz ZP_SFX_ID
    stz ZP_SFX_TMR
    rts

toggle_music:
    lda ZP_MUS_ON
    eor #$01
    sta ZP_MUS_ON
    bne !tm_on+
    stz SID_V1_CTL
    stz SID_V2_CTL
!tm_on:
    lda ZP_STATE
    cmp #ST_PLAY
    bne !tm_done+
    jsr draw_hud
!tm_done:
    rts

// Trigger Sound Effect A on SID Voice 3 (1..8)
sfx_play:
    sta ZP_SFX_ID
    cmp #9
    bcs !sx_none+
    asl
    tax
    jmp (sfx_jmp_tbl,x)
!sx_none:
    rts

sfx_jmp_tbl:
    .word !sx_none-, !sx_dash+, !sx_land+, !sx_coin+, !sx_unlk+
    .word !sx_warp+, !sx_crmb+, !sx_die+, !sx_clr+

!sx_dash:
    lda #$00; sta SID_V3_FL
    lda #$1A; sta SID_V3_FH
    lda #$03; sta SID_V3_AD
    lda #$02; sta SID_V3_SR
    lda #$81; sta SID_V3_CTL    // Short noise swoosh
    lda #5;   sta ZP_SFX_TMR
    rts

!sx_land:
    lda #$00; sta SID_V3_FL
    lda #$09; sta SID_V3_FH
    lda #$02; sta SID_V3_AD
    lda #$02; sta SID_V3_SR
    lda #$11; sta SID_V3_CTL    // Low triangle stone thud
    lda #3;   sta ZP_SFX_TMR
    rts

!sx_coin:
    lda #$61; sta SID_V3_FL
    lda #$33; sta SID_V3_FH     // G5 -> B5 coin chime!
    lda #$00; sta SID_V3_PWL
    lda #$08; sta SID_V3_PWH
    lda #$04; sta SID_V3_AD
    lda #$24; sta SID_V3_SR
    lda #$41; sta SID_V3_CTL    // Bright pulse
    lda #9;   sta ZP_SFX_TMR
    rts

!sx_unlk:
    lda #$4B; sta SID_V3_FL
    lda #$22; sta SID_V3_FH     // Rising portal unlock arpeggio
    lda #$00; sta SID_V3_PWL
    lda #$06; sta SID_V3_PWH
    lda #$05; sta SID_V3_AD
    lda #$45; sta SID_V3_SR
    lda #$41; sta SID_V3_CTL
    lda #18;  sta ZP_SFX_TMR
    rts

!sx_warp:
    lda #$00; sta SID_V3_FL
    lda #$38; sta SID_V3_FH
    lda #$04; sta SID_V3_AD
    lda #$43; sta SID_V3_SR
    lda #$21; sta SID_V3_CTL    // Sawtooth warp sweep
    lda #12;  sta ZP_SFX_TMR
    rts

!sx_crmb:
    lda #$00; sta SID_V3_FL
    lda #$0C; sta SID_V3_FH
    lda #$05; sta SID_V3_AD
    lda #$24; sta SID_V3_SR
    lda #$81; sta SID_V3_CTL    // Rocky crumble noise
    lda #10;  sta ZP_SFX_TMR
    rts

!sx_die:
    lda #$00; sta SID_V3_FL
    lda #$10; sta SID_V3_FH
    lda #$07; sta SID_V3_AD
    lda #$36; sta SID_V3_SR
    lda #$81; sta SID_V3_CTL    // Death crunch explosion
    lda #18;  sta ZP_SFX_TMR
    rts

!sx_clr:
    lda #$4B; sta SID_V3_FL
    lda #$22; sta SID_V3_FH
    lda #$00; sta SID_V3_PWL
    lda #$08; sta SID_V3_PWH
    lda #$05; sta SID_V3_AD
    lda #$65; sta SID_V3_SR
    lda #$41; sta SID_V3_CTL
    lda #28;  sta ZP_SFX_TMR
    rts

// Called once per 60 Hz VBLANK frame: drives Voices 1-2 music + Voice 3 SFX sweeps
sid_update:
    // --- Voice 3 SFX Envelopes & Pitch Sweeps ---
    lda ZP_SFX_TMR
    bne !su_has_sfx+
    jmp !su_mus+
!su_has_sfx:
    dec ZP_SFX_TMR
    bne !su_sweep+
    // Gate off Voice 3
    lda #$00
    sta SID_V3_CTL
    stz ZP_SFX_ID
    jmp !su_mus+
!su_sweep:
    lda ZP_SFX_ID
    cmp #SFX_COIN
    bne !sw_unlk+
    lda ZP_SFX_TMR
    cmp #5
    bne !su_mus+
    lda #$2C; sta SID_V3_FL
    lda #$40; sta SID_V3_FH     // Jump up to B5!
    bra !su_mus+
!sw_unlk:
    cmp #SFX_UNLOCK
    bne !sw_warp+
    lda ZP_SFX_TMR
    cmp #12; bne !sw_u2+
    lda #$34; sta SID_V3_FL; lda #$2B; sta SID_V3_FH
    bra !su_mus+
!sw_u2:
    cmp #6; bne !su_mus+
    lda #$96; sta SID_V3_FL; lda #$44; sta SID_V3_FH
    bra !su_mus+
!sw_warp:
    cmp #SFX_WARP
    bne !sw_clr+
    lda ZP_SFX_TMR
    asl; asl
    clc
    adc #$10
    sta SID_V3_FH
    bra !su_mus+
!sw_clr:
    cmp #SFX_CLEAR
    bne !su_mus+
    lda ZP_SFX_TMR
    cmp #21; bne !sc_2+
    lda #$34; sta SID_V3_FL; lda #$2B; sta SID_V3_FH
    bra !su_mus+
!sc_2:
    cmp #14; bne !sc_3+
    lda #$61; sta SID_V3_FL; lda #$33; sta SID_V3_FH
    bra !su_mus+
!sc_3:
    cmp #7; bne !su_mus+
    lda #$96; sta SID_V3_FL; lda #$44; sta SID_V3_FH

    // --- Voices 1 & 2 Dark-Medieval Chiptune Sequencer ---
!su_mus:
    lda ZP_MUS_ON
    beq !su_done+
    dec ZP_MUS_TMR
    bne !su_done+
    lda #9                      // 9 frames/step (~100 BPM dark dungeon groove)
    sta ZP_MUS_TMR

    ldx ZP_MUS_STEP

    // Alternate between Theme A (even zones) and Intense Theme B (odd zones)
    lda ZP_ZONE
    and #$01
    bne !m_trk_b+

    // Voice 1: Lead Melody Theme A
    lda mus_lead_seq,x
    bra !m_v1_go+
!m_trk_b:
    lda mus_lead_b,x
!m_v1_go:
    beq !m_v1_off+
    tay
    lda pitch_lo,y; sta SID_V1_FL
    lda pitch_hi,y; sta SID_V1_FH
    lda #$40; sta SID_V1_CTL    // Retrigger pulse gate
    lda #$41; sta SID_V1_CTL
    bra !m_v2+
!m_v1_off:
    lda #$40; sta SID_V1_CTL

    // Voice 2: Driving Dungeon Bass (Theme A or B)
!m_v2:
    lda ZP_ZONE
    and #$01
    bne !m_b2+
    lda mus_bass_seq,x
    bra !m_v2_go+
!m_b2:
    lda mus_bass_b,x
!m_v2_go:
    beq !m_v2_off+
    tay
    lda pitch_lo,y; sta SID_V2_FL
    lda pitch_hi,y; sta SID_V2_FH
    lda #$20; sta SID_V2_CTL    // Retrigger sawtooth gate
    lda #$21; sta SID_V2_CTL
    bra !m_adv+
!m_v2_off:
    lda #$20; sta SID_V2_CTL

!m_adv:
    inx
    txa
    and #$3F                    // 64-step looping melody!
    sta ZP_MUS_STEP
!su_done:
    rts

// ============================================================================
// Data Tables, Medieval Palette, Music, Strings & Custom 16x16 Pixel Art
// ============================================================================

row_scr_lo: .fill 25, <(VIC_SCREEN + i * 40)
row_scr_hi: .fill 25, >(VIC_SCREEN + i * 40)
row_col_lo: .fill 25, <(VIC_COLOR + i * 40)
row_col_hi: .fill 25, >(VIC_COLOR + i * 40)
mul20_tbl:  .fill 12, i * 20
dec16_lo:   .byte <10000, <1000, <100, <10, <1
dec16_hi:   .byte >10000, >1000, >100, >10, >1
led_bar_tbl:
    .byte %00000000, %00000001, %00000011, %00000111
    .byte %00001111, %00011111, %00111111, %01111111, %11111111

// Atmospheric C64 Medieval Dungeon 16-Color Palette
dungeon_palette:
    .byte $0A, $0A, $14         //  0: Midnight Void Black
    .byte $FF, $FF, $FF         //  1: Crisp White
    .byte $E8, $30, $38         //  2: Crimson Red (hazards)
    .byte $30, $E8, $F0         //  3: Magic Cyan (open portal)
    .byte $C8, $48, $FF         //  4: Arcane Purple (Batz & runes)
    .byte $38, $D8, $58         //  5: Emerald Green
    .byte $22, $30, $58         //  6: Castle Slate Blue (border/HUD)
    .byte $FF, $D8, $30         //  7: Gleaming Gold (coins)
    .byte $F0, $84, $24         //  8: Cracked Amber (crumble stone)
    .byte $88, $58, $3C         //  9: Dungeon Masonry Brown
    .byte $FF, $68, $78         // 10: Skull Pink/Red
    .byte $44, $4A, $60         // 11: Dark Stone Grey
    .byte $78, $82, $9A         // 12: Dungeon Brick Grey
    .byte $78, $FF, $88         // 13: Explorer Bright Green
    .byte $68, $98, $FF         // 14: Anchor Ring Sky Blue
    .byte $D0, $D8, $E8         // 15: Gleaming Steel Spikes

// SID Note Pitch Table (1 MHz clock, D minor medieval scale: indices 1..22)
//  1=D2, 2=F2, 3=G2, 4=A2, 5=Bb2, 6=C3, 7=C#3, 8=D3, 9=E3, 10=F3, 11=G3,
//  12=A3, 13=Bb3, 14=C4, 15=C#4, 16=D4, 17=E4, 18=F4, 19=G4, 20=A4, 21=Bb4, 22=C5
pitch_lo:
    .byte $00
    .byte $D0, $78, $7E, $D6, $AA, $C8, $8B, $A0, $64, $F0, $FB
    .byte $AC, $54, $90, $16, $40, $C8, $E0, $F6, $58, $A8, $20
pitch_hi:
    .byte $00
    .byte $04, $05, $06, $07, $07, $08, $09, $09, $0A, $0A, $0C
    .byte $0E, $0F, $11, $12, $13, $15, $16, $19, $1C, $1E, $22

// 64-Step Atmospheric D-Minor Old Dungeon Chiptune (Lead & Driving Bass)
mus_lead_seq:
    // Bar 1-2: Dm haunting motif
    .byte 16,  0, 18,  0, 20,  0, 18, 17, 16,  0, 14,  0, 16,  0,  0,  0
    // Bar 3-4: Bb -> C -> A7 tension
    .byte 21,  0, 20,  0, 18,  0, 17,  0, 18,  0, 17,  0, 15,  0,  0,  0
    // Bar 5-6: Deeper in the dungeon (higher arpeggio!)
    .byte 16, 18, 20, 21, 20, 18, 16,  0, 19, 20, 22, 20, 19, 18, 17,  0
    // Bar 7-8: Resolution back to Dm
    .byte 18,  0, 17,  0, 16,  0, 15,  0, 16,  0, 12,  0, 16,  0,  0,  0

mus_bass_seq:
    .byte  1,  0,  8,  0,  1,  0,  8,  0,  1,  0,  8,  0,  4,  0,  8,  0
    .byte  5,  0, 13,  0,  6,  0, 14,  0,  4,  0, 12,  0,  4,  0,  7,  0
    .byte  1,  0,  8,  0,  2,  0, 10,  0,  3,  0, 11,  0,  6,  0, 14,  0
    .byte  5,  0, 13,  0,  4,  0, 12,  0,  1,  0,  8,  0,  1,  0,  4,  0

// Theme B: Driving Deep-Dungeon Anthem (plays on Zones 2, 4, 6, 8, 10!)
mus_lead_b:
    .byte 20, 18, 16, 18, 20,  0, 22,  0, 21, 20, 18, 17, 16,  0, 14,  0
    .byte 18, 16, 14, 16, 18,  0, 20,  0, 17, 15, 17, 20, 17,  0,  0,  0
    .byte 22, 20, 18, 20, 22, 21, 20, 18, 19, 18, 17, 16, 14, 16, 17,  0
    .byte 21,  0, 20,  0, 18, 17, 16, 15, 16, 18, 20, 16, 16,  0,  0,  0

mus_bass_b:
    .byte  1,  8,  1,  8,  1,  8,  6, 14,  5, 13,  5, 13,  4, 12,  4,  8
    .byte  2, 10,  2, 10,  2, 10,  3, 11,  4, 12,  7, 12,  4, 12,  7,  4
    .byte  6, 14,  6, 14,  5, 13,  5, 13,  3, 11,  3, 11,  4, 12,  7, 12
    .byte  5, 13,  4, 12,  3, 11,  4,  7,  1,  8,  4,  8,  1,  0,  0,  0

// 10 Themed Dungeon Zones (20 Floors per Zone = 200 Floors!)
zone_border_col:
    .byte COL_BLUE, COL_GREEN, COL_BLUE, COL_BROWN, COL_RED
    .byte COL_PURPLE, COL_BLUE, COL_DKGREY, COL_RED, COL_BLUE
zone_wall_out:
    .byte COL_MDGREY, COL_LTGREEN, COL_LTBLUE, COL_YELLOW, COL_LTRED
    .byte COL_PURPLE, COL_CYAN, COL_MDGREY, COL_ORANGE, COL_WHITE
zone_wall_in:
    .byte COL_BROWN, COL_GREEN, COL_MDGREY, COL_ORANGE, COL_RED
    .byte COL_BLUE, COL_LTBLUE, COL_DKGREY, COL_BROWN, COL_YELLOW
zone_name_lo:
    .byte <zn_0, <zn_1, <zn_2, <zn_3, <zn_4, <zn_5, <zn_6, <zn_7, <zn_8, <zn_9
zone_name_hi:
    .byte >zn_0, >zn_1, >zn_2, >zn_3, >zn_4, >zn_5, >zn_6, >zn_7, >zn_8, >zn_9

zn_0: .text " THE GATEHOUSE  "; .byte 0
zn_1: .text "MOSSY CATACOMBS "; .byte 0
zn_2: .text "  IRON DUNGEON  "; .byte 0
zn_3: .text "  AMBER VAULTS  "; .byte 0
zn_4: .text "  CRIMSON KEEP  "; .byte 0
zn_5: .text " ARCANE SANCTUM "; .byte 0
zn_6: .text "  FROZEN SPIRE  "; .byte 0
zn_7: .text "SHADOW LABYRINTH"; .byte 0
zn_8: .text "  BLOOD BELFRY  "; .byte 0
zn_9: .text "ABYSSAL CITADEL "; .byte 0

// Strings
str_ser_boot:
    .byte $0D, $0A
    .text "========================================"
    .byte $0D, $0A
    .text "  OLD DUNGEON (BE6502 32KB ROM)         "
    .byte $0D, $0A
    .text "  PLAY ON VIC WINDOW - ARROWS / WASD"
    .byte $0D, $0A
    .text "  R=RESTART  M=MUSIC  [/]=FLOOR  ESC=MENU"
    .byte $0D, $0A
    .text "========================================"
    .byte $0D, $0A, 0

str_t_old:      .text "O L D"
                .byte 0
str_t_line1:    .text "###  #  # #  #  ### ###  ##  #  #"
                .byte 0
str_t_line2:    .text "#  # #  # ## # # ## ##  #  # ## #"
                .byte 0
str_t_line3:    .text "###   ##  # ##  ### ###  ##  # ##"
                .byte 0
str_t_sub:      .text "200-FLOOR BE6502 EDITION"
                .byte 0
str_t_start:    .text "PRESS [SPACE] TO PLAY!"
                .byte 0
str_t_flsel:    .text "< START FLOOR: 001 >"
                .byte 0
str_t_ctrl1:    .text "ARROWS / WASD : WALL DASH"
                .byte 0
str_t_ctrl2:    .text "R : RESTART   M : SID MUSIC"
                .byte 0
str_t_ctrl3:    .text "[ / ] : SKIP  ESC : TITLE"
                .byte 0
str_t_goal:     .text "GRAB ALL COINS -> ENTER PORTAL!"
                .byte 0
str_t_cred:     .text "200 FLOORS * 10 ZONES * 6581 SID"
                .byte 0

str_hud_fl:     .text "FL:"
                .byte 0
str_hud_cn:     .text "COINS:"
                .byte 0
str_hud_dt:     .text "D:"
                .byte 0
str_hud_sc:     .text "SC:"
                .byte 0
str_cleared:    .text "* FLOOR CLEARED! *"
                .byte 0

str_vic1:       .text "*** DUNGEON CONQUERED! ***"
                .byte 0
str_vic2:       .text "YOU ESCAPED THE OLD DUNGEON!"
                .byte 0
str_vic_sc:     .text "FINAL SCORE:"
                .byte 0
str_vic_dt:     .text "TOTAL DEATHS:"
                .byte 0
str_vic_key:    .text "PRESS [SPACE] FOR TITLE"
                .byte 0

str_lcd_title1: .text "  OLD DUNGEON   "
                .byte 0
str_lcd_title2: .text " PRESS SPACE!   "
                .byte 0
str_lcd_fl:     .text "F:"
                .byte 0
str_lcd_cn:     .text "COIN:"
                .byte 0
str_lcd_win1:   .text "DUNGEON CLEARED!"
                .byte 0
str_lcd_win2:   .text "CONGRATULATIONS!"
                .byte 0

// ============================================================================
// Custom 8x8 Medieval Pixel Art Tileset ($80-$C8 -> 73 Glyphs = 584 Bytes)
// ============================================================================
charset_data:
    // $80-$83: Inner Stone Brick Wall (16x16 beveled medieval bricks)
    .byte %11111110, %10000010, %10111110, %10111110, %10111110, %10111110, %11111110, %00000000 // TL
    .byte %11111110, %10000010, %10111110, %10111110, %10111110, %10111110, %11111110, %00000000 // TR
    .byte %11101111, %11101000, %11101011, %11101011, %11101011, %11101011, %11101111, %00000000 // BL
    .byte %11111110, %00010000, %11110111, %11110111, %11110111, %11110111, %11110111, %00000000 // BR

    // $84-$87: Outer Carved Castle Stone Masonry (16x16 beveled ashlar block)
    .byte %11111111, %11000000, %10111111, %10110011, %10110011, %10111111, %10111111, %10111111 // TL
    .byte %11111111, %00000011, %11111101, %11001101, %11001101, %11111101, %11111101, %11111101 // TR
    .byte %10111111, %10111111, %10110011, %10110011, %10111111, %10000000, %11000000, %11111111 // BL
    .byte %11111101, %11111101, %11001101, %11001101, %11111101, %00000001, %00000011, %11111111 // BR

    // $88-$8B: Floor Spikes UP (^)
    .byte %00000000, %00000000, %00010000, %00011000, %00111000, %00111100, %01111100, %01111110 // TL
    .byte %00000000, %00000000, %00001000, %00011000, %00011100, %00111100, %00111110, %01111110 // TR
    .byte %01111110, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111 // BL
    .byte %01111110, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111 // BR

    // $8C-$8F: Ceiling Spikes DOWN (v)
    .byte %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %01111110 // TL
    .byte %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %01111110 // TR
    .byte %01111110, %01111100, %00111100, %00111000, %00011000, %00010000, %00000000, %00000000 // BL
    .byte %01111110, %00111110, %00111100, %00011100, %00011000, %00001000, %00000000, %00000000 // BR

    // $90-$93: Wall Spikes LEFT (<)
    .byte %00000011, %00001111, %00111111, %11111111, %11111111, %00111111, %00001111, %00000011 // TL
    .byte %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111 // TR
    .byte %00000011, %00001111, %00111111, %11111111, %11111111, %00111111, %00001111, %00000011 // BL
    .byte %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111 // BR

    // $94-$97: Wall Spikes RIGHT (>)
    .byte %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111 // TL
    .byte %11000000, %11110000, %11111100, %11111111, %11111111, %11111100, %11110000, %11000000 // TR
    .byte %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111, %11111111 // BL
    .byte %11000000, %11110000, %11111100, %11111111, %11111111, %11111100, %11110000, %11000000 // BR

    // $98-$9B: Gold Coin Frame 0 (full gleaming octagonal gold coin)
    .byte %00000000, %00000011, %00001111, %00011100, %00111011, %00111011, %00111011, %00111011 // TL
    .byte %00000000, %11000000, %11110000, %00111000, %11011100, %11011100, %11011100, %11011100 // TR
    .byte %00111011, %00111011, %00111011, %00111011, %00011100, %00001111, %00000011, %00000000 // BL
    .byte %11011100, %11011100, %11011100, %11011100, %00111000, %11110000, %11000000, %00000000 // BR

    // $9C-$9F: Gold Coin Frame 1 (spinning narrow glint)
    .byte %00000000, %00000001, %00000011, %00000110, %00000110, %00000111, %00000111, %00000111 // TL
    .byte %00000000, %10000000, %11000000, %01100000, %01100000, %11100000, %11100000, %11100000 // TR
    .byte %00000111, %00000111, %00000111, %00000110, %00000110, %00000011, %00000001, %00000000 // BL
    .byte %11100000, %11100000, %11100000, %01100000, %01100000, %11000000, %10000000, %00000000 // BR

    // $A0-$A3: Exit Portal LOCKED (barred stone dungeon arch)
    .byte %00001111, %00111111, %01110010, %01100010, %11100010, %11100010, %11100010, %11111111 // TL
    .byte %11110000, %11111100, %01001110, %01000110, %01000111, %01000111, %01000111, %11111111 // TR
    .byte %11100010, %11100010, %11100010, %11100010, %11100010, %11100010, %11111111, %11111111 // BL
    .byte %01000111, %01000111, %01000111, %01000111, %01000111, %01000111, %11111111, %11111111 // BR

    // $A4-$A7: Exit Portal OPEN Frame 0 (glowing swirling vortex)
    .byte %00001111, %00111111, %01100111, %01011000, %11010011, %11001100, %11010010, %11010101 // TL
    .byte %11110000, %11111100, %11100110, %00011010, %11001011, %00110011, %01001011, %10101011 // TR
    .byte %11010101, %11010010, %11001100, %11010011, %01011000, %01100111, %00111111, %00001111 // BL
    .byte %10101011, %01001011, %00110011, %11001011, %00011010, %11100110, %11111100, %11110000 // BR

    // $A8-$AB: Exit Portal OPEN Frame 1 (pulsing vortex phase 2)
    .byte %00001111, %00110011, %01101100, %01000011, %11011100, %11010011, %11001101, %11011010 // TL
    .byte %11110000, %11001100, %00110110, %11000010, %00111011, %11001011, %10110011, %01011011 // TR
    .byte %11011010, %11001101, %11010011, %11011100, %01000011, %01101100, %00110011, %00001111 // BL
    .byte %01011011, %10110011, %11001011, %00111011, %11000010, %00110110, %11001100, %11110000 // BR

    // $AC-$AF: Crumbling Cracked Stone Block (%)
    .byte %11111101, %10001001, %10110111, %10101111, %11011101, %10111011, %10110111, %11101110 // TL
    .byte %10111111, %10010001, %11101101, %11110101, %10111011, %11011101, %11101101, %01110111 // TR
    .byte %11101110, %10110111, %10111011, %11011101, %10101111, %10110111, %10001001, %11111101 // BL
    .byte %01110111, %11101101, %11011101, %10111011, %11110101, %11101101, %10010001, %10111111 // BR

    // $B0-$B3: Magic Teleporter Rune (1 <-> 2)
    .byte %00000011, %00001111, %00011001, %00110011, %01100110, %01001100, %11011001, %11011011 // TL
    .byte %11000000, %11110000, %10011000, %11001100, %01100110, %00110010, %10011011, %11011011 // TR
    .byte %11011011, %11011001, %01001100, %01100110, %00110011, %00011001, %00001111, %00000011 // BL
    .byte %11011011, %10011011, %00110010, %01100110, %11001100, %10011000, %11110000, %11000000 // BR

    // $B4-$B7: Anchor Stop-Ring (O)
    .byte %00000000, %00000011, %00001111, %00011100, %00111000, %00110001, %01100011, %01100011 // TL
    .byte %00000000, %11000000, %11110000, %00111000, %00011100, %10001100, %11000110, %11000110 // TR
    .byte %01100011, %01100011, %00110001, %00111000, %00011100, %00001111, %00000011, %00000000 // BL
    .byte %11000110, %11000110, %10001100, %00011100, %00111000, %11110000, %11000000, %00000000 // BR

    // $B8-$BB: All-Sides Spiked Iron Hazard Mine (X)
    .byte %10000010, %11000111, %01101111, %00111101, %00111001, %01111011, %11111111, %01111111 // TL
    .byte %01000001, %11100011, %11110110, %10111100, %10011100, %11011110, %11111111, %11111110 // TR
    .byte %01111111, %11111111, %01111011, %00111001, %00111101, %01101111, %11000111, %10000010 // BL
    .byte %11111110, %11111111, %11011110, %10011100, %10111100, %11110110, %11100011, %01000001 // BR

    // $BC-$BF: Padding (4 unused glyphs so sprites start cleanly at $C0)
    .fill 32, 0

    // --- Hardware Sprite Glyphs ($C0-$C8, rendered at 2x = 16x16 pixels!) ---
    // $C0: Explorer Idle (hooded adventurer with bright eyes & boots)
    .byte %00111100
    .byte %01111110
    .byte %01011010
    .byte %01111110
    .byte %00111100
    .byte %01111110
    .byte %01011010
    .byte %01100110

    // $C1: Explorer Dashing (streamlined agile dash pose)
    .byte %00011110
    .byte %00111111
    .byte %01110101
    .byte %11111110
    .byte %01111100
    .byte %00111110
    .byte %01100110
    .byte %00000000

    // $C2: Death Burst Frame 0
    .byte %10011001
    .byte %01011010
    .byte %00111100
    .byte %11100111
    .byte %11100111
    .byte %00111100
    .byte %01011010
    .byte %10011001

    // $C3: Death Burst Frame 1
    .byte %01000010
    .byte %10100101
    .byte %01000010
    .byte %00011000
    .byte %00011000
    .byte %01000010
    .byte %10100101
    .byte %01000010

    // $C4: Dungeon Bat ("Batz") Frame 0 — Wings UP
    .byte %11000011
    .byte %11100111
    .byte %11111111
    .byte %01100110
    .byte %00111100
    .byte %00011000
    .byte %00100100
    .byte %00000000

    // $C5: Dungeon Bat ("Batz") Frame 1 — Wings DOWN
    .byte %00000000
    .byte %00100100
    .byte %01111110
    .byte %11011011
    .byte %11111111
    .byte %11100111
    .byte %11000011
    .byte %00000000

    // $C6: Floating Skull ("Skullz") Frame 0
    .byte %00111100
    .byte %01111110
    .byte %11011011
    .byte %11011011
    .byte %11111111
    .byte %01100110
    .byte %01011010
    .byte %00111100

    // $C7: Floating Skull ("Skullz") Frame 1 (jaw chomp!)
    .byte %00111100
    .byte %01111110
    .byte %11011011
    .byte %11011011
    .byte %11111111
    .byte %01111110
    .byte %00100100
    .byte %01011010

    // $C8: Dash Dust / Sparkle Particle
    .byte %00010000
    .byte %01010100
    .byte %00111000
    .byte %11101110
    .byte %00111000
    .byte %01010100
    .byte %00010000
    .byte %00000000

// ============================================================================
// ============================================================================
// 200 Solver-Verified Old Dungeon Floors - 4-Bit Nibble Packed (90 B/Floor)
// Interior 18x10 (tx=1..18, ty=1..10); hi nibble = even col, lo = odd col
// Total Map Data: 200 * 90 = 18,000 bytes!
// ============================================================================
level_ptr_lo:
    .byte <lvl_000, <lvl_001, <lvl_002, <lvl_003, <lvl_004, <lvl_005, <lvl_006, <lvl_007, <lvl_008, <lvl_009
    .byte <lvl_010, <lvl_011, <lvl_012, <lvl_013, <lvl_014, <lvl_015, <lvl_016, <lvl_017, <lvl_018, <lvl_019
    .byte <lvl_020, <lvl_021, <lvl_022, <lvl_023, <lvl_024, <lvl_025, <lvl_026, <lvl_027, <lvl_028, <lvl_029
    .byte <lvl_030, <lvl_031, <lvl_032, <lvl_033, <lvl_034, <lvl_035, <lvl_036, <lvl_037, <lvl_038, <lvl_039
    .byte <lvl_040, <lvl_041, <lvl_042, <lvl_043, <lvl_044, <lvl_045, <lvl_046, <lvl_047, <lvl_048, <lvl_049
    .byte <lvl_050, <lvl_051, <lvl_052, <lvl_053, <lvl_054, <lvl_055, <lvl_056, <lvl_057, <lvl_058, <lvl_059
    .byte <lvl_060, <lvl_061, <lvl_062, <lvl_063, <lvl_064, <lvl_065, <lvl_066, <lvl_067, <lvl_068, <lvl_069
    .byte <lvl_070, <lvl_071, <lvl_072, <lvl_073, <lvl_074, <lvl_075, <lvl_076, <lvl_077, <lvl_078, <lvl_079
    .byte <lvl_080, <lvl_081, <lvl_082, <lvl_083, <lvl_084, <lvl_085, <lvl_086, <lvl_087, <lvl_088, <lvl_089
    .byte <lvl_090, <lvl_091, <lvl_092, <lvl_093, <lvl_094, <lvl_095, <lvl_096, <lvl_097, <lvl_098, <lvl_099
    .byte <lvl_100, <lvl_101, <lvl_102, <lvl_103, <lvl_104, <lvl_105, <lvl_106, <lvl_107, <lvl_108, <lvl_109
    .byte <lvl_110, <lvl_111, <lvl_112, <lvl_113, <lvl_114, <lvl_115, <lvl_116, <lvl_117, <lvl_118, <lvl_119
    .byte <lvl_120, <lvl_121, <lvl_122, <lvl_123, <lvl_124, <lvl_125, <lvl_126, <lvl_127, <lvl_128, <lvl_129
    .byte <lvl_130, <lvl_131, <lvl_132, <lvl_133, <lvl_134, <lvl_135, <lvl_136, <lvl_137, <lvl_138, <lvl_139
    .byte <lvl_140, <lvl_141, <lvl_142, <lvl_143, <lvl_144, <lvl_145, <lvl_146, <lvl_147, <lvl_148, <lvl_149
    .byte <lvl_150, <lvl_151, <lvl_152, <lvl_153, <lvl_154, <lvl_155, <lvl_156, <lvl_157, <lvl_158, <lvl_159
    .byte <lvl_160, <lvl_161, <lvl_162, <lvl_163, <lvl_164, <lvl_165, <lvl_166, <lvl_167, <lvl_168, <lvl_169
    .byte <lvl_170, <lvl_171, <lvl_172, <lvl_173, <lvl_174, <lvl_175, <lvl_176, <lvl_177, <lvl_178, <lvl_179
    .byte <lvl_180, <lvl_181, <lvl_182, <lvl_183, <lvl_184, <lvl_185, <lvl_186, <lvl_187, <lvl_188, <lvl_189
    .byte <lvl_190, <lvl_191, <lvl_192, <lvl_193, <lvl_194, <lvl_195, <lvl_196, <lvl_197, <lvl_198, <lvl_199
level_ptr_hi:
    .byte >lvl_000, >lvl_001, >lvl_002, >lvl_003, >lvl_004, >lvl_005, >lvl_006, >lvl_007, >lvl_008, >lvl_009
    .byte >lvl_010, >lvl_011, >lvl_012, >lvl_013, >lvl_014, >lvl_015, >lvl_016, >lvl_017, >lvl_018, >lvl_019
    .byte >lvl_020, >lvl_021, >lvl_022, >lvl_023, >lvl_024, >lvl_025, >lvl_026, >lvl_027, >lvl_028, >lvl_029
    .byte >lvl_030, >lvl_031, >lvl_032, >lvl_033, >lvl_034, >lvl_035, >lvl_036, >lvl_037, >lvl_038, >lvl_039
    .byte >lvl_040, >lvl_041, >lvl_042, >lvl_043, >lvl_044, >lvl_045, >lvl_046, >lvl_047, >lvl_048, >lvl_049
    .byte >lvl_050, >lvl_051, >lvl_052, >lvl_053, >lvl_054, >lvl_055, >lvl_056, >lvl_057, >lvl_058, >lvl_059
    .byte >lvl_060, >lvl_061, >lvl_062, >lvl_063, >lvl_064, >lvl_065, >lvl_066, >lvl_067, >lvl_068, >lvl_069
    .byte >lvl_070, >lvl_071, >lvl_072, >lvl_073, >lvl_074, >lvl_075, >lvl_076, >lvl_077, >lvl_078, >lvl_079
    .byte >lvl_080, >lvl_081, >lvl_082, >lvl_083, >lvl_084, >lvl_085, >lvl_086, >lvl_087, >lvl_088, >lvl_089
    .byte >lvl_090, >lvl_091, >lvl_092, >lvl_093, >lvl_094, >lvl_095, >lvl_096, >lvl_097, >lvl_098, >lvl_099
    .byte >lvl_100, >lvl_101, >lvl_102, >lvl_103, >lvl_104, >lvl_105, >lvl_106, >lvl_107, >lvl_108, >lvl_109
    .byte >lvl_110, >lvl_111, >lvl_112, >lvl_113, >lvl_114, >lvl_115, >lvl_116, >lvl_117, >lvl_118, >lvl_119
    .byte >lvl_120, >lvl_121, >lvl_122, >lvl_123, >lvl_124, >lvl_125, >lvl_126, >lvl_127, >lvl_128, >lvl_129
    .byte >lvl_130, >lvl_131, >lvl_132, >lvl_133, >lvl_134, >lvl_135, >lvl_136, >lvl_137, >lvl_138, >lvl_139
    .byte >lvl_140, >lvl_141, >lvl_142, >lvl_143, >lvl_144, >lvl_145, >lvl_146, >lvl_147, >lvl_148, >lvl_149
    .byte >lvl_150, >lvl_151, >lvl_152, >lvl_153, >lvl_154, >lvl_155, >lvl_156, >lvl_157, >lvl_158, >lvl_159
    .byte >lvl_160, >lvl_161, >lvl_162, >lvl_163, >lvl_164, >lvl_165, >lvl_166, >lvl_167, >lvl_168, >lvl_169
    .byte >lvl_170, >lvl_171, >lvl_172, >lvl_173, >lvl_174, >lvl_175, >lvl_176, >lvl_177, >lvl_178, >lvl_179
    .byte >lvl_180, >lvl_181, >lvl_182, >lvl_183, >lvl_184, >lvl_185, >lvl_186, >lvl_187, >lvl_188, >lvl_189
    .byte >lvl_190, >lvl_191, >lvl_192, >lvl_193, >lvl_194, >lvl_195, >lvl_196, >lvl_197, >lvl_198, >lvl_199

lvl_000: // Floor 001 (8 moves)
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $30, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $00, $00, $02
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $D0, $00, $00, $00, $01, $00, $00, $00, $00
lvl_001: // Floor 002 (12 moves)
    .byte $20, $00, $00, $00, $10, $00, $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $10, $00, $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $21, $00, $00
    .byte $00, $00, $01, $10, $00, $00, $00, $00, $00, $00, $D0, $01, $30, $00, $00, $01, $00, $00
    .byte $00, $00, $01, $01, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $11, $00, $00, $00
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $02
lvl_002: // Floor 003 (12 moves)
    .byte $20, $05, $55, $00, $00, $00, $55, $50, $02, $00, $10, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $10, $00, $10, $00, $00, $00, $00, $00, $20, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $30, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $20, $04, $44, $00, $00, $00, $44, $40, $02, $D0, $00, $00, $00, $01, $00, $00, $00, $00
lvl_003: // Floor 004 (8 moves)
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $00, $00, $00, $01, $00, $00, $00
    .byte $00, $00, $E0, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $10, $00, $00, $30, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $0E, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $20, $00, $00, $00, $20, $00, $00, $00, $02, $D0, $00, $00, $00, $01, $00, $00, $00, $00
lvl_004: // Floor 005 (6 moves)
    .byte $20, $00, $00, $00, $A0, $00, $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $04, $44, $00, $00, $00, $44, $40, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $A0, $00, $00, $30, $00, $00, $0A, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $05, $55, $00, $00, $00, $55, $50, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $20, $00, $00, $00, $A0, $00, $00, $00, $02, $D0, $00, $00, $00, $00, $00, $00, $00, $00
lvl_005: // Floor 006 (10 moves)
    .byte $20, $00, $00, $00, $09, $00, $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $10, $00, $00, $20, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $30, $00, $09, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $90, $00, $00, $00, $00, $00, $00
    .byte $20, $00, $00, $00, $20, $00, $00, $00, $02, $D0, $00, $00, $00, $01, $00, $00, $00, $00
lvl_006: // Floor 007 (13 moves)
    .byte $20, $00, $00, $00, $10, $00, $00, $00, $02, $00, $00, $00, $00, $10, $00, $03, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $20, $00, $00, $00, $10, $00, $00, $00, $02
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $D0, $00, $B0, $00, $10, $00, $0C, $10, $00
lvl_007: // Floor 008 (7 moves)
    .byte $20, $00, $0F, $00, $00, $00, $F0, $00, $02, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $E0, $00, $30, $00, $E0, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $A0, $00, $00, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $20, $00, $00, $00, $A0, $00, $00, $00, $02, $D0, $00, $00, $00, $A0, $00, $00, $00, $00
lvl_008: // Floor 009 (23 moves)
    .byte $20, $05, $55, $50, $00, $05, $55, $50, $02, $A0, $A0, $00, $00, $A0, $00, $00, $00, $0A
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $00, $00
    .byte $70, $0A, $00, $00, $30, $00, $0A, $00, $06, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $00, $0A, $00
    .byte $20, $04, $44, $40, $00, $04, $44, $40, $02, $D0, $A0, $00, $00, $00, $00, $00, $00, $00
lvl_009: // Floor 010 (13 moves)
    .byte $20, $00, $00, $10, $00, $00, $00, $00, $02, $00, $00, $00, $10, $00, $E0, $00, $00, $00
    .byte $00, $A0, $00, $10, $00, $00, $01, $00, $00, $00, $00, $00, $10, $00, $00, $03, $00, $00
    .byte $00, $00, $00, $10, $0A, $00, $00, $00, $00, $00, $90, $00, $10, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $10, $00, $E0, $00, $00, $00, $20, $00, $00, $10, $00, $00, $00, $00, $02
    .byte $00, $00, $00, $10, $04, $44, $40, $00, $00, $D0, $0B, $00, $10, $00, $00, $0C, $10, $00
lvl_010: // Floor 011 (11 moves)
    .byte $20, $00, $F0, $00, $A0, $00, $0F, $00, $02, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $00, $00, $01, $00, $00, $00, $10, $00, $00, $00, $A0, $00, $20, $00, $02, $00, $0A, $00
    .byte $00, $A0, $00, $00, $03, $00, $00, $0A, $00, $00, $00, $01, $00, $10, $00, $10, $00, $00
    .byte $00, $00, $00, $00, $E0, $00, $00, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $20, $00, $00, $00, $A0, $00, $00, $00, $02, $D0, $A0, $00, $00, $00, $00, $00, $00, $00
lvl_011: // Floor 012 (15 moves)
    .byte $20, $00, $09, $00, $A0, $00, $90, $00, $02, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $00, $80, $00, $00, $20, $00, $00, $08, $00, $00, $00, $00, $00, $90, $00, $00, $00, $00
    .byte $00, $A0, $00, $00, $30, $00, $00, $0A, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $80, $00, $00, $20, $00, $00, $08, $00, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $20, $00, $09, $00, $A0, $00, $90, $00, $02, $D0, $00, $00, $00, $A0, $00, $00, $00, $00
lvl_012: // Floor 013 (12 moves)
    .byte $20, $00, $00, $10, $11, $01, $00, $00, $02, $00, $A0, $00, $10, $11, $01, $00, $0A, $00
    .byte $00, $00, $00, $10, $11, $01, $00, $00, $00, $00, $E0, $00, $10, $11, $01, $00, $1E, $00
    .byte $00, $B0, $00, $10, $11, $01, $00, $03, $00, $00, $00, $00, $10, $11, $01, $00, $00, $00
    .byte $00, $00, $00, $10, $11, $01, $00, $0C, $00, $20, $00, $00, $10, $11, $01, $00, $00, $02
    .byte $00, $00, $44, $10, $11, $01, $44, $00, $00, $D0, $A0, $00, $10, $11, $01, $00, $0A, $00
lvl_013: // Floor 014 (10 moves)
    .byte $20, $00, $08, $00, $A0, $00, $80, $00, $02, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $80, $00, $01, $00, $10, $00, $08, $00
    .byte $00, $A0, $00, $00, $30, $00, $00, $0A, $00, $00, $00, $00, $01, $00, $10, $00, $00, $00
    .byte $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $80, $00, $00, $00, $00, $00, $08, $00
    .byte $20, $00, $0A, $00, $A0, $00, $A0, $00, $02, $D0, $00, $00, $00, $A0, $00, $00, $00, $00
lvl_014: // Floor 015 (8 moves)
    .byte $20, $00, $0F, $00, $A0, $00, $F0, $00, $02, $00, $00, $00, $E0, $00, $00, $00, $00, $00
    .byte $00, $10, $00, $00, $00, $00, $00, $01, $00, $00, $10, $0A, $00, $20, $00, $A0, $01, $00
    .byte $00, $A0, $00, $00, $30, $00, $00, $0A, $00, $00, $10, $0A, $01, $00, $00, $A0, $01, $00
    .byte $00, $10, $00, $00, $20, $00, $00, $01, $00, $00, $00, $00, $00, $00, $0E, $00, $00, $00
    .byte $20, $00, $0A, $00, $A0, $00, $A0, $00, $02, $D0, $00, $00, $04, $44, $40, $00, $00, $00
lvl_015: // Floor 016 (28 moves)
    .byte $20, $05, $50, $10, $00, $01, $05, $50, $02, $00, $A0, $00, $10, $00, $01, $00, $0A, $00
    .byte $00, $00, $00, $10, $20, $01, $00, $00, $00, $00, $B0, $00, $10, $00, $01, $00, $03, $00
    .byte $00, $A0, $00, $90, $A0, $09, $00, $0A, $00, $00, $A0, $00, $10, $00, $01, $00, $0C, $00
    .byte $00, $00, $00, $10, $20, $01, $00, $00, $00, $00, $A0, $00, $10, $00, $01, $00, $0A, $00
    .byte $20, $04, $40, $10, $A0, $01, $04, $40, $02, $D0, $A0, $00, $10, $00, $01, $00, $0A, $00
lvl_016: // Floor 017 (11 moves)
    .byte $20, $00, $10, $00, $00, $00, $01, $00, $02, $00, $00, $10, $0F, $00, $F0, $01, $00, $00
    .byte $00, $A0, $00, $00, $00, $00, $00, $0A, $00, $00, $00, $80, $00, $10, $00, $08, $00, $00
    .byte $00, $A0, $00, $00, $23, $00, $00, $0A, $00, $00, $00, $80, $00, $10, $00, $08, $00, $00
    .byte $00, $A0, $00, $00, $00, $00, $00, $0A, $00, $00, $00, $10, $00, $E0, $00, $01, $00, $00
    .byte $20, $00, $10, $00, $20, $00, $01, $00, $02, $D0, $00, $00, $00, $A0, $00, $00, $00, $00
lvl_017: // Floor 018 (8 moves)
    .byte $20, $00, $0F, $00, $A0, $00, $F0, $00, $02, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $00, $00, $08, $00, $20, $00, $80, $00, $00, $00, $90, $00, $00, $00, $00, $00, $09, $00
    .byte $00, $A0, $00, $00, $30, $00, $00, $0A, $00, $00, $90, $00, $01, $00, $00, $00, $09, $00
    .byte $00, $00, $08, $00, $20, $00, $80, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $0A, $00
    .byte $20, $00, $0E, $00, $90, $00, $00, $00, $02, $D0, $00, $00, $00, $A0, $00, $00, $00, $00
lvl_018: // Floor 019 (10 moves)
    .byte $20, $01, $00, $F0, $00, $0F, $00, $10, $02, $00, $B1, $00, $00, $00, $00, $00, $13, $00
    .byte $00, $01, $00, $A0, $00, $0A, $00, $10, $00, $00, $91, $00, $00, $88, $00, $00, $19, $00
    .byte $00, $A0, $00, $00, $22, $00, $00, $0A, $00, $00, $01, $00, $00, $00, $00, $00, $1C, $00
    .byte $00, $01, $00, $A0, $00, $0A, $00, $10, $00, $20, $01, $00, $00, $E0, $00, $00, $10, $02
    .byte $00, $01, $00, $44, $44, $44, $00, $10, $00, $D0, $01, $00, $00, $00, $00, $00, $10, $00
lvl_019: // Floor 020 (31 moves)
    .byte $20, $08, $00, $F0, $A0, $0F, $00, $80, $02, $00, $A0, $00, $00, $22, $00, $00, $0A, $00
    .byte $00, $00, $10, $00, $11, $00, $01, $00, $00, $00, $B0, $00, $00, $30, $00, $00, $0C, $00
    .byte $00, $90, $0A, $00, $11, $00, $A0, $09, $00, $00, $00, $E0, $00, $00, $00, $0E, $00, $00
    .byte $00, $80, $0A, $00, $22, $00, $A0, $08, $00, $00, $A0, $00, $00, $11, $00, $00, $0A, $00
    .byte $20, $04, $40, $00, $A0, $00, $04, $40, $02, $D0, $A0, $00, $00, $A0, $00, $00, $00, $00
lvl_020: // Floor 021 (11 moves)
    .byte $00, $00, $00, $00, $50, $00, $00, $00, $00, $0A, $00, $2B, $00, $00, $00, $00, $20, $A0
    .byte $00, $01, $10, $00, $11, $00, $09, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $DA, $00, $00, $00, $00, $00, $20, $00, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $02
    .byte $00, $01, $10, $00, $91, $00, $09, $10, $00, $00, $00, $00, $00, $00, $00, $00, $0E, $03
    .byte $00, $00, $00, $00, $00, $00, $C0, $00, $A0, $00, $00, $04, $00, $00, $00, $00, $00, $00
lvl_021: // Floor 022 (13 moves)
    .byte $00, $00, $0E, $00, $50, $00, $00, $00, $00, $0A, $F2, $00, $00, $00, $00, $00, $00, $A0
    .byte $70, $01, $10, $00, $99, $00, $01, $90, $03, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $DA, $00, $00, $00, $A0, $00, $00, $02, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $02, $01, $10, $00, $99, $00, $01, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $02
    .byte $00, $00, $00, $00, $00, $00, $00, $20, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $00
lvl_022: // Floor 023 (9 moves)
    .byte $D0, $00, $00, $B0, $1C, $A0, $00, $05, $00, $00, $00, $01, $00, $10, $00, $01, $00, $00
    .byte $00, $00, $00, $00, $10, $20, $10, $00, $06, $00, $00, $01, $00, $10, $00, $00, $00, $10
    .byte $00, $10, $00, $00, $10, $00, $00, $00, $00, $70, $01, $00, $00, $10, $00, $00, $00, $00
    .byte $70, $00, $00, $00, $10, $01, $00, $E0, $00, $00, $00, $00, $10, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $12, $10, $21, $00, $01, $00, $00, $20, $00, $03, $10, $00, $00, $02, $00
lvl_023: // Floor 024 (10 moves)
    .byte $00, $00, $00, $02, $03, $10, $0C, $A0, $00, $00, $00, $00, $00, $00, $10, $00, $01, $00
    .byte $00, $00, $00, $01, $00, $10, $00, $00, $00, $00, $10, $01, $00, $00, $10, $01, $00, $00
    .byte $00, $00, $00, $00, $10, $10, $00, $00, $06, $70, $00, $00, $00, $00, $10, $00, $00, $00
    .byte $00, $00, $01, $00, $00, $10, $00, $10, $10, $00, $00, $10, $00, $00, $10, $00, $00, $02
    .byte $00, $00, $0E, $00, $00, $10, $10, $00, $00, $D0, $B0, $00, $02, $00, $10, $02, $00, $00
lvl_024: // Floor 025 (12 moves)
    .byte $DB, $00, $00, $00, $21, $0C, $10, $00, $00, $00, $00, $01, $00, $01, $00, $00, $00, $00
    .byte $02, $00, $00, $01, $01, $00, $01, $00, $00, $00, $00, $00, $00, $01, $00, $00, $00, $06
    .byte $0E, $00, $00, $00, $01, $00, $10, $10, $00, $20, $00, $00, $00, $01, $00, $00, $10, $00
    .byte $00, $00, $00, $0F, $01, $00, $00, $00, $00, $01, $00, $00, $10, $01, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $21, $00, $00, $00, $00, $00, $00, $00, $40, $01, $00, $20, $00, $30
lvl_025: // Floor 026 (10 moves)
    .byte $00, $00, $00, $00, $00, $50, $00, $05, $00, $00, $A0, $00, $00, $A0, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00, $10, $00
    .byte $D2, $A0, $00, $00, $A0, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $A0, $00, $00, $02, $30, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $10, $02, $00, $00, $00, $00, $00, $00, $00, $40, $00, $F0
lvl_026: // Floor 027 (11 moves)
    .byte $00, $90, $50, $00, $00, $20, $03, $00, $00, $00, $00, $00, $02, $00, $00, $00, $0A, $00
    .byte $00, $00, $90, $10, $00, $00, $00, $00, $00, $00, $00, $00, $9A, $00, $00, $00, $20, $00
    .byte $D0, $00, $00, $00, $09, $A1, $00, $11, $00, $70, $00, $00, $00, $20, $10, $00, $01, $00
    .byte $70, $00, $0F, $90, $00, $00, $00, $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $09, $00, $00, $00, $00, $00, $00, $00
lvl_027: // Floor 028 (9 moves)
    .byte $00, $00, $00, $00, $00, $00, $E0, $00, $00, $30, $00, $00, $00, $00, $00, $00, $10, $00
    .byte $00, $00, $01, $00, $00, $00, $00, $10, $00, $00, $10, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $10, $10, $00, $20, $00, $00, $00, $0D, $00, $00, $10, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $10, $00, $12, $00, $00, $00, $00, $00, $02, $00, $00, $00
    .byte $00, $01, $00, $00, $00, $00, $00, $00, $00, $20, $40, $00, $00, $0E, $00, $40, $00, $00
lvl_028: // Floor 029 (11 moves)
    .byte $00, $00, $00, $00, $10, $00, $00, $02, $00, $00, $20, $00, $00, $10, $01, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $70, $00, $10, $03, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $12, $00, $00, $00, $00, $00, $00, $00, $00, $10, $01, $00, $00, $10
    .byte $00, $01, $00, $00, $10, $00, $00, $00, $00, $00, $00, $10, $10, $10, $00, $00, $20, $00
    .byte $00, $00, $00, $00, $10, $10, $00, $00, $00, $00, $C1, $0F, $00, $10, $00, $00, $B0, $0D
lvl_029: // Floor 030 (13 moves)
    .byte $D0, $00, $B0, $00, $01, $CA, $00, $00, $00, $00, $00, $0E, $10, $01, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $21, $00, $00, $00, $00, $00, $00, $10, $00, $01, $00, $00, $00, $06
    .byte $00, $01, $0E, $00, $01, $01, $00, $00, $00, $70, $01, $01, $00, $01, $00, $00, $10, $00
    .byte $70, $00, $01, $00, $01, $00, $00, $01, $10, $00, $00, $00, $00, $01, $00, $01, $00, $10
    .byte $00, $00, $00, $10, $01, $20, $00, $00, $00, $00, $20, $00, $00, $01, $00, $23, $00, $02
lvl_030: // Floor 031 (10 moves)
    .byte $00, $00, $00, $20, $10, $00, $00, $00, $30, $00, $10, $00, $E0, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $12, $00, $00, $01, $00, $00, $00, $10, $00, $10, $00, $01, $00, $00
    .byte $00, $00, $00, $00, $10, $11, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $70, $00, $00, $12, $10, $00, $00, $00, $00
    .byte $00, $01, $00, $00, $10, $01, $00, $10, $00, $D2, $00, $0B, $00, $10, $20, $00, $C1, $00
lvl_031: // Floor 032 (12 moves)
    .byte $00, $20, $00, $05, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $02, $00, $0A, $00
    .byte $70, $01, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $D0, $A0, $00, $00, $A1, $10, $00, $2A, $00, $00, $00, $00, $00, $00, $00, $00, $03, $00
    .byte $00, $00, $00, $01, $00, $00, $00, $10, $00, $70, $00, $00, $00, $A0, $00, $00, $0A, $00
    .byte $00, $20, $00, $00, $F0, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
lvl_032: // Floor 033 (10 moves)
    .byte $00, $00, $00, $00, $00, $00, $00, $03, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0
    .byte $00, $09, $10, $00, $11, $00, $01, $10, $06, $20, $00, $00, $20, $00, $00, $02, $00, $00
    .byte $D0, $00, $00, $F0, $A0, $20, $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $00, $06
    .byte $00, $01, $90, $00, $11, $00, $09, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $F0, $40, $00, $00
lvl_033: // Floor 034 (12 moves)
    .byte $00, $00, $00, $50, $00, $00, $00, $00, $00, $0A, $00, $00, $00, $00, $20, $00, $00, $A0
    .byte $00, $01, $10, $00, $99, $00, $01, $10, $06, $00, $00, $00, $02, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $A0, $00, $20, $00, $AD, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $26, $00, $00, $00, $00, $00, $0F, $00, $00, $06
    .byte $0A, $00, $00, $00, $00, $00, $00, $00, $00, $00, $03, $00, $00, $00, $00, $00, $00, $00
lvl_034: // Floor 035 (17 moves)
    .byte $00, $00, $02, $01, $00, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00, $00, $00, $03
    .byte $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $01, $00, $00, $E0, $00, $00, $70, $00, $01, $21, $00, $01, $00, $00, $00
    .byte $00, $00, $80, $01, $00, $E0, $00, $10, $10, $00, $10, $11, $01, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $01, $00, $00, $20, $01, $00, $D0, $00, $00, $B1, $24, $C1, $00, $02, $00
lvl_035: // Floor 036 (12 moves)
    .byte $D0, $2B, $00, $20, $10, $00, $00, $00, $00, $01, $00, $80, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $01, $00, $10, $00, $00, $00, $00, $00, $01, $02, $00, $10, $00, $E0, $00, $06
    .byte $70, $00, $10, $02, $10, $00, $01, $10, $00, $00, $00, $00, $10, $10, $00, $01, $01, $00
    .byte $00, $0F, $00, $00, $12, $00, $00, $00, $06, $00, $00, $00, $10, $10, $00, $00, $00, $00
    .byte $01, $00, $00, $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $1C, $A0, $00, $00, $03
lvl_036: // Floor 037 (13 moves)
    .byte $0F, $00, $00, $00, $00, $00, $00, $00, $30, $00, $A0, $20, $00, $A0, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $08, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00
    .byte $D0, $A0, $01, $00, $A0, $20, $00, $0A, $00, $20, $00, $00, $00, $00, $10, $00, $10, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $00, $0A, $F0
    .byte $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $00, $00, $04, $00, $00, $00, $00, $00
lvl_037: // Floor 038 (11 moves)
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $00, $1A, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $E6, $00, $00, $00, $00, $00, $00, $00, $03, $00
    .byte $D0, $A0, $02, $00, $00, $00, $02, $0A, $00, $00, $00, $00, $08, $00, $01, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $02, $06, $00, $A2, $00, $00, $A2, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $40, $00, $00, $00, $00, $00
lvl_038: // Floor 039 (9 moves)
    .byte $0F, $00, $00, $00, $00, $50, $50, $00, $00, $00, $00, $0B, $00, $00, $00, $00, $00, $00
    .byte $00, $09, $10, $00, $91, $00, $09, $90, $00, $20, $00, $00, $00, $E0, $00, $00, $00, $00
    .byte $0A, $00, $20, $02, $00, $00, $00, $00, $0D, $30, $00, $00, $08, $00, $00, $00, $00, $00
    .byte $00, $09, $10, $00, $19, $00, $01, $10, $06, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $02, $00, $C0, $00, $A0, $00, $00, $02, $00, $00, $00, $00, $00, $00
lvl_039: // Floor 040 (11 moves)
    .byte $00, $05, $00, $00, $05, $00, $00, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $00, $00
    .byte $70, $00, $00, $00, $00, $F0, $00, $20, $00, $00, $10, $00, $10, $00, $00, $00, $00, $20
    .byte $00, $00, $00, $20, $00, $00, $A0, $01, $0D, $00, $00, $01, $00, $00, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $A1, $02, $00, $00
    .byte $00, $00, $00, $00, $01, $00, $00, $08, $10, $00, $03, $00, $00, $00, $00, $00, $00, $00
lvl_040: // Floor 041 (10 moves)
    .byte $00, $00, $50, $00, $1C, $A0, $00, $00, $00, $00, $00, $00, $00, $12, $00, $0E, $00, $00
    .byte $00, $00, $00, $00, $13, $00, $01, $00, $10, $00, $00, $00, $00, $1F, $20, $00, $00, $00
    .byte $00, $01, $02, $00, $10, $00, $00, $00, $00, $20, $00, $00, $10, $10, $00, $00, $00, $00
    .byte $01, $00, $10, $00, $12, $00, $00, $10, $00, $00, $00, $10, $00, $10, $00, $01, $00, $00
    .byte $00, $10, $10, $02, $10, $00, $F0, $00, $10, $D0, $00, $0B, $00, $10, $00, $00, $40, $00
lvl_041: // Floor 042 (20 moves)
    .byte $00, $00, $00, $00, $01, $00, $00, $20, $00, $00, $10, $00, $00, $01, $00, $00, $00, $00
    .byte $00, $00, $00, $E0, $01, $00, $00, $00, $06, $00, $00, $10, $00, $01, $00, $00, $0F, $00
    .byte $00, $10, $00, $20, $01, $00, $00, $00, $06, $00, $00, $20, $11, $01, $00, $00, $00, $00
    .byte $00, $03, $00, $00, $01, $00, $02, $01, $16, $00, $10, $00, $00, $01, $00, $10, $00, $02
    .byte $00, $00, $00, $00, $21, $00, $80, $00, $10, $00, $0C, $A0, $00, $01, $00, $00, $0B, $0D
lvl_042: // Floor 043 (12 moves)
    .byte $20, $00, $E0, $00, $00, $00, $00, $00, $03, $00, $A0, $20, $00, $00, $00, $E0, $0A, $02
    .byte $00, $20, $00, $00, $00, $00, $00, $10, $00, $70, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $D0, $A0, $00, $01, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $08, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $10, $00, $00, $00, $00, $00, $00, $20, $40, $00, $00, $00, $00
lvl_043: // Floor 044 (11 moves)
    .byte $00, $90, $09, $00, $03, $00, $02, $00, $20, $00, $00, $01, $0A, $00, $10, $00, $00, $00
    .byte $00, $00, $0E, $20, $00, $00, $09, $01, $00, $0A, $00, $00, $00, $00, $00, $00, $00, $20
    .byte $0A, $10, $00, $00, $00, $80, $00, $00, $06, $00, $00, $00, $10, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $09, $00, $00, $00, $00, $09, $00, $00, $00, $9E, $00, $00
    .byte $00, $02, $00, $00, $00, $00, $00, $00, $00, $D0, $00, $04, $00, $00, $00, $00, $04, $00
lvl_044: // Floor 045 (10 moves)
    .byte $20, $00, $20, $00, $00, $00, $50, $00, $00, $00, $A0, $A0, $08, $00, $00, $00, $00, $00
    .byte $00, $01, $00, $00, $10, $00, $00, $00, $00, $01, $00, $02, $00, $20, $02, $00, $00, $02
    .byte $D0, $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00, $00, $00, $06
    .byte $00, $00, $00, $A0, $00, $00, $00, $0A, $06, $00, $00, $00, $00, $00, $00, $00, $00, $E0
    .byte $00, $00, $00, $0F, $F0, $00, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $30, $00
lvl_045: // Floor 046 (14 moves)
    .byte $00, $00, $00, $02, $00, $0E, $00, $00, $00, $0A, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $91, $00, $09, $10, $03, $00, $00, $00, $02, $00, $00, $00, $02, $00
    .byte $DA, $00, $00, $00, $A0, $00, $00, $00, $A0, $00, $00, $0E, $00, $00, $00, $00, $00, $20
    .byte $70, $01, $10, $00, $11, $00, $09, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0F, $00, $02, $00, $00, $00, $00, $00, $A0, $00, $00, $04, $40, $00, $00, $00, $04, $00
lvl_046: // Floor 047 (11 moves)
    .byte $D2, $0B, $00, $00, $01, $00, $00, $05, $00, $00, $00, $00, $00, $01, $00, $00, $00, $00
    .byte $00, $12, $10, $00, $01, $00, $00, $00, $00, $00, $01, $00, $00, $01, $00, $00, $00, $06
    .byte $00, $00, $00, $F8, $01, $00, $00, $00, $00, $00, $00, $00, $01, $01, $00, $00, $81, $00
    .byte $01, $00, $00, $00, $01, $00, $00, $10, $00, $00, $00, $0F, $00, $01, $00, $11, $00, $00
    .byte $01, $00, $00, $00, $01, $01, $00, $00, $02, $00, $02, $00, $02, $01, $04, $CA, $00, $03
lvl_047: // Floor 048 (12 moves)
    .byte $D0, $00, $02, $0B, $15, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $12
    .byte $00, $00, $00, $00, $10, $01, $00, $00, $00, $00, $00, $00, $00, $10, $00, $E0, $00, $00
    .byte $00, $01, $00, $00, $10, $00, $00, $00, $00, $01, $00, $00, $00, $10, $80, $00, $00, $13
    .byte $20, $10, $01, $00, $10, $10, $00, $01, $00, $00, $00, $01, $00, $10, $00, $E0, $00, $10
    .byte $00, $00, $00, $00, $10, $00, $02, $00, $00, $20, $00, $40, $04, $10, $20, $00, $00, $C1
lvl_048: // Floor 049 (11 moves)
    .byte $D0, $02, $00, $00, $B1, $00, $00, $00, $00, $00, $00, $0E, $00, $01, $00, $00, $00, $02
    .byte $71, $00, $00, $10, $01, $00, $00, $00, $00, $70, $80, $10, $00, $01, $20, $00, $00, $00
    .byte $70, $00, $00, $00, $01, $01, $00, $00, $00, $00, $00, $00, $00, $01, $00, $02, $10, $00
    .byte $00, $00, $00, $00, $01, $00, $00, $00, $10, $00, $01, $0F, $00, $01, $E0, $20, $00, $00
    .byte $00, $01, $01, $00, $01, $00, $00, $00, $10, $00, $00, $00, $00, $01, $0C, $A0, $00, $03
lvl_049: // Floor 050 (11 moves)
    .byte $00, $20, $92, $00, $05, $00, $00, $E0, $00, $00, $00, $00, $00, $00, $01, $00, $90, $00
    .byte $00, $00, $90, $00, $00, $E0, $00, $01, $00, $00, $00, $0A, $10, $E0, $00, $00, $00, $06
    .byte $D0, $00, $02, $90, $00, $00, $09, $0A, $10, $00, $00, $A0, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $10, $10, $00, $00, $00, $10, $00, $08, $00, $00, $00, $00, $00, $01, $06
    .byte $00, $A0, $00, $00, $00, $00, $00, $00, $10, $00, $02, $00, $30, $00, $00, $00, $00, $20
lvl_050: // Floor 051 (16 moves)
    .byte $00, $50, $00, $00, $00, $00, $00, $00, $00, $00, $0E, $00, $00, $00, $00, $00, $00, $A2
    .byte $00, $09, $10, $00, $11, $00, $01, $90, $00, $70, $80, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $A0, $00, $00, $00, $AD, $20, $00, $00, $F0, $00, $02, $00, $00, $00
    .byte $00, $01, $90, $00, $99, $00, $09, $10, $00, $00, $0E, $00, $00, $00, $00, $00, $00, $06
    .byte $0A, $00, $00, $00, $00, $00, $00, $00, $A2, $00, $00, $30, $00, $00, $00, $00, $20, $00
lvl_051: // Floor 052 (10 moves)
    .byte $20, $00, $52, $0E, $00, $00, $50, $00, $00, $00, $00, $00, $00, $01, $00, $0F, $00, $00
    .byte $00, $11, $00, $00, $01, $00, $00, $00, $10, $20, $02, $10, $00, $00, $E1, $00, $10, $00
    .byte $D0, $00, $10, $10, $01, $00, $11, $00, $00, $00, $00, $20, $10, $00, $00, $01, $00, $00
    .byte $00, $01, $00, $10, $00, $00, $08, $00, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $00, $03, $00, $00, $00, $00, $00, $00, $04, $00
lvl_052: // Floor 053 (12 moves)
    .byte $D0, $00, $00, $0B, $10, $02, $00, $2F, $00, $00, $11, $10, $02, $10, $00, $00, $00, $00
    .byte $00, $18, $00, $00, $10, $00, $00, $00, $00, $70, $00, $E0, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $10, $00, $1F, $10, $00, $00, $06, $70, $00, $10, $00, $10, $10, $00, $00, $00
    .byte $00, $00, $10, $00, $12, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $10, $11, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $03, $00, $00, $20, $00, $10, $CA, $00, $00, $00
lvl_053: // Floor 054 (14 moves)
    .byte $20, $00, $00, $00, $00, $10, $00, $00, $30, $00, $00, $00, $00, $00, $12, $0E, $00, $10
    .byte $00, $00, $00, $00, $E0, $10, $10, $00, $00, $70, $00, $01, $00, $00, $10, $00, $00, $00
    .byte $00, $00, $00, $01, $00, $10, $00, $00, $00, $00, $01, $00, $00, $00, $10, $02, $00, $00
    .byte $00, $00, $00, $00, $20, $10, $00, $01, $00, $00, $00, $00, $10, $00, $12, $00, $10, $00
    .byte $00, $00, $F0, $00, $00, $10, $00, $08, $00, $D0, $00, $0B, $00, $20, $10, $0C, $10, $00
lvl_054: // Floor 055 (12 moves)
    .byte $00, $00, $00, $09, $30, $00, $09, $00, $00, $00, $00, $00, $09, $00, $00, $00, $09, $00
    .byte $00, $00, $00, $01, $E0, $0F, $E0, $00, $00, $00, $0A, $00, $00, $02, $00, $00, $00, $00
    .byte $70, $00, $00, $08, $00, $10, $00, $0A, $00, $00, $02, $00, $00, $00, $00, $01, $00, $00
    .byte $70, $00, $11, $00, $00, $00, $10, $00, $00, $00, $00, $00, $02, $0A, $01, $00, $00, $90
    .byte $00, $10, $00, $A0, $00, $00, $00, $00, $00, $D0, $02, $00, $90, $02, $00, $40, $00, $00
lvl_055: // Floor 056 (12 moves)
    .byte $00, $09, $09, $02, $00, $00, $00, $00, $0D, $02, $00, $00, $00, $00, $00, $00, $00, $90
    .byte $30, $10, $00, $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $01, $00
    .byte $21, $00, $00, $10, $00, $00, $80, $00, $00, $00, $00, $00, $01, $10, $00, $00, $00, $06
    .byte $00, $02, $00, $09, $00, $00, $00, $00, $00, $0A, $80, $00, $F0, $00, $00, $01, $F0, $00
    .byte $00, $10, $00, $00, $00, $02, $A0, $01, $00, $00, $00, $00, $00, $94, $00, $00, $40, $00
lvl_056: // Floor 057 (10 moves)
    .byte $03, $00, $00, $00, $00, $00, $00, $00, $00, $0A, $00, $00, $00, $00, $0A, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $0A, $00, $00, $02, $70, $00, $00, $00, $00, $20, $01, $20, $00
    .byte $01, $00, $00, $00, $01, $00, $00, $A0, $0D, $00, $00, $10, $00, $00, $00, $00, $10, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $02, $00, $00, $00, $00, $8A, $00, $00, $00, $E0
    .byte $0A, $00, $00, $00, $80, $00, $00, $00, $00, $00, $00, $00, $00, $02, $E0, $00, $2F, $00
lvl_057: // Floor 058 (15 moves)
    .byte $00, $00, $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $10, $00, $00, $00
    .byte $70, $10, $00, $00, $00, $00, $00, $00, $00, $70, $01, $00, $00, $00, $00, $00, $00, $00
    .byte $D0, $01, $A0, $00, $00, $00, $00, $00, $02, $00, $01, $00, $00, $F2, $00, $01, $00, $00
    .byte $00, $00, $00, $00, $0A, $00, $02, $10, $00, $00, $A0, $01, $00, $80, $00, $00, $01, $00
    .byte $00, $0A, $A0, $20, $00, $00, $01, $00, $03, $00, $00, $00, $04, $0E, $00, $04, $00, $00
lvl_058: // Floor 059 (10 moves)
    .byte $DB, $00, $00, $05, $10, $50, $0C, $A0, $02, $00, $00, $00, $10, $10, $00, $00, $00, $00
    .byte $01, $00, $00, $00, $1E, $00, $E0, $00, $00, $00, $00, $00, $00, $12, $80, $00, $20, $10
    .byte $00, $01, $00, $10, $10, $10, $00, $10, $03, $00, $00, $F0, $00, $10, $00, $00, $81, $10
    .byte $00, $00, $10, $00, $10, $00, $00, $00, $00, $70, $00, $00, $00, $12, $00, $01, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $02, $00, $40, $00, $00, $10, $00, $20, $00, $00
lvl_059: // Floor 060 (10 moves)
    .byte $D0, $2B, $50, $00, $10, $0F, $00, $00, $00, $00, $01, $10, $00, $10, $00, $01, $00, $00
    .byte $00, $01, $00, $02, $10, $00, $00, $00, $03, $20, $F0, $00, $00, $10, $00, $01, $00, $10
    .byte $00, $00, $10, $00, $10, $00, $00, $10, $00, $00, $00, $00, $00, $10, $00, $00, $01, $20
    .byte $00, $00, $00, $10, $10, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $10, $00, $02, $00, $00, $00, $10, $00, $40, $0C, $A0
lvl_060: // Floor 061 (12 moves)
    .byte $02, $00, $00, $01, $00, $50, $0E, $00, $00, $00, $02, $00, $31, $00, $00, $00, $00, $00
    .byte $00, $00, $0E, $01, $F0, $00, $01, $00, $00, $01, $00, $00, $21, $00, $00, $00, $00, $06
    .byte $70, $00, $00, $01, $80, $00, $01, $00, $00, $01, $00, $00, $01, $01, $00, $00, $02, $00
    .byte $70, $00, $10, $01, $01, $00, $00, $00, $00, $00, $10, $00, $01, $00, $00, $00, $00, $00
    .byte $00, $10, $00, $01, $00, $00, $00, $00, $00, $DB, $00, $00, $01, $00, $02, $00, $0C, $10
lvl_061: // Floor 062 (14 moves)
    .byte $00, $50, $00, $00, $50, $50, $00, $00, $00, $00, $A0, $00, $10, $A1, $0F, $00, $02, $00
    .byte $30, $00, $00, $00, $80, $00, $00, $F0, $00, $20, $00, $10, $00, $10, $00, $00, $00, $02
    .byte $00, $A0, $01, $00, $A0, $00, $00, $0A, $0D, $00, $20, $00, $00, $00, $01, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $00, $00, $02
lvl_062: // Floor 063 (13 moves)
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $0B, $00, $00, $00, $00, $08, $A0
    .byte $70, $09, $10, $00, $19, $00, $09, $90, $06, $00, $00, $00, $00, $00, $8F, $00, $00, $00
    .byte $DA, $02, $00, $00, $00, $00, $00, $00, $A2, $70, $00, $00, $00, $00, $00, $E0, $00, $06
    .byte $02, $01, $10, $00, $11, $00, $09, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $0A, $00, $0E, $00, $00, $00, $C0, $00, $A0, $00, $00, $00, $00, $00, $23, $00, $20, $00
lvl_063: // Floor 064 (14 moves)
    .byte $00, $05, $00, $00, $00, $00, $00, $00, $00, $0A, $00, $00, $00, $00, $00, $00, $00, $20
    .byte $72, $01, $10, $00, $11, $00, $09, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $00, $02, $00, $00, $A0, $00, $00, $00, $AD, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $00, $81, $1F, $00, $11, $00, $09, $90, $26, $00, $00, $00, $00, $00, $00, $00, $08, $00
    .byte $3A, $0E, $00, $02, $00, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $20
lvl_064: // Floor 065 (14 moves)
    .byte $00, $05, $00, $05, $00, $00, $00, $00, $00, $00, $20, $0B, $00, $00, $00, $00, $80, $A0
    .byte $00, $09, $10, $F0, $91, $00, $01, $10, $20, $02, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $7A, $00, $00, $00, $20, $00, $02, $00, $AD, $00, $00, $80, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $09, $10, $00, $03, $00, $00, $00, $00, $0E, $00, $00, $00
    .byte $0A, $00, $00, $00, $00, $00, $C0, $00, $A0, $02, $00, $04, $40, $00, $00, $00, $00, $00
lvl_065: // Floor 066 (12 moves)
    .byte $00, $0C, $10, $00, $01, $00, $00, $02, $00, $00, $00, $00, $10, $01, $00, $00, $00, $00
    .byte $70, $00, $02, $00, $01, $00, $00, $00, $00, $00, $01, $00, $00, $01, $00, $01, $1F, $00
    .byte $00, $00, $00, $01, $01, $00, $00, $00, $00, $70, $00, $03, $01, $01, $00, $00, $80, $00
    .byte $70, $00, $02, $00, $E1, $00, $00, $11, $02, $70, $00, $00, $00, $01, $00, $00, $00, $00
    .byte $00, $11, $00, $01, $01, $00, $00, $02, $00, $00, $00, $00, $00, $01, $00, $00, $0B, $0D
lvl_066: // Floor 067 (13 moves)
    .byte $00, $55, $00, $00, $00, $00, $00, $05, $00, $00, $00, $00, $00, $A0, $00, $00, $0A, $02
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $01, $01, $01, $20, $F0, $00, $00, $00
    .byte $D0, $A0, $00, $00, $A0, $02, $00, $0A, $03, $70, $01, $00, $02, $00, $00, $01, $00, $00
    .byte $00, $F0, $F1, $00, $00, $00, $00, $00, $00, $70, $A0, $00, $10, $A0, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $01, $00, $02, $00, $00, $00, $00, $00, $00, $00, $04, $00
lvl_067: // Floor 068 (14 moves)
    .byte $00, $00, $05, $00, $00, $00, $05, $05, $00, $00, $00, $20, $00, $00, $0A, $00, $00, $00
    .byte $00, $10, $00, $80, $00, $00, $00, $00, $06, $01, $00, $00, $10, $01, $00, $00, $00, $00
    .byte $D0, $00, $A2, $00, $0F, $00, $00, $02, $00, $00, $00, $A0, $00, $0A, $10, $00, $00, $00
    .byte $00, $00, $00, $01, $00, $00, $A0, $00, $00, $00, $01, $20, $00, $02, $00, $00, $00, $10
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $02, $00, $00, $0F, $00, $40, $00, $03, $00, $00
lvl_068: // Floor 069 (13 moves)
    .byte $02, $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $0B, $00, $00, $02, $00, $00, $A0
    .byte $00, $F1, $10, $00, $11, $00, $01, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $00, $00, $20, $00, $AD, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $09, $10, $00, $11, $00, $01, $90, $06, $00, $08, $00, $00, $00, $0F, $00, $00, $00
    .byte $00, $00, $00, $00, $02, $F0, $C0, $20, $A0, $30, $40, $00, $00, $04, $00, $00, $04, $00
lvl_069: // Floor 070 (12 moves)
    .byte $00, $00, $50, $00, $00, $00, $00, $00, $00, $0A, $00, $00, $00, $00, $08, $00, $E0, $A2
    .byte $00, $01, $10, $00, $19, $00, $09, $10, $06, $00, $00, $00, $00, $00, $00, $00, $00, $36
    .byte $D2, $00, $00, $00, $A2, $00, $20, $00, $A0, $00, $00, $00, $00, $80, $00, $00, $00, $00
    .byte $00, $09, $90, $00, $11, $00, $01, $10, $00, $00, $00, $00, $F0, $00, $E0, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $20, $00, $A2, $00, $40, $00, $00, $00, $40, $00, $00, $00
lvl_070: // Floor 071 (15 moves)
    .byte $00, $50, $00, $00, $00, $10, $00, $03, $00, $01, $00, $00, $00, $00, $10, $11, $00, $00
    .byte $70, $00, $0E, $00, $00, $10, $08, $01, $00, $70, $00, $00, $00, $02, $10, $00, $00, $00
    .byte $70, $00, $00, $00, $00, $12, $01, $00, $00, $00, $00, $0F, $20, $10, $10, $00, $01, $00
    .byte $00, $10, $00, $00, $10, $10, $02, $00, $02, $01, $00, $00, $00, $00, $10, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $10, $00, $F0, $00, $D0, $00, $00, $B0, $00, $10, $00, $0C, $10
lvl_071: // Floor 072 (14 moves)
    .byte $00, $00, $00, $05, $00, $00, $00, $00, $00, $00, $A0, $10, $00, $00, $00, $00, $0A, $00
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $E0, $11, $01, $00, $00, $00, $06
    .byte $D0, $A0, $00, $00, $A0, $02, $00, $0A, $06, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $01, $A0, $00, $02, $0A, $00
    .byte $0F, $02, $18, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $20, $03, $00, $00, $00
lvl_072: // Floor 073 (14 moves)
    .byte $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $00, $0A, $00
    .byte $00, $00, $0E, $00, $0F, $01, $80, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $A0, $20, $00, $A0, $00, $00, $0A, $0D, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $00, $00, $01, $00, $00, $00, $00, $00, $00, $02, $A0, $00, $00, $01, $01, $00, $0A, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $20, $30, $20, $00, $00, $04, $40, $00, $00
lvl_073: // Floor 074 (11 moves)
    .byte $00, $00, $25, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $09, $00, $00, $10, $00
    .byte $70, $00, $00, $0A, $00, $00, $00, $00, $16, $00, $00, $E0, $00, $00, $00, $80, $00, $00
    .byte $09, $00, $00, $00, $00, $01, $A0, $10, $0D, $20, $02, $A0, $20, $02, $00, $00, $00, $02
    .byte $00, $00, $F0, $00, $00, $00, $10, $00, $00, $00, $00, $30, $00, $00, $00, $09, $00, $00
    .byte $01, $10, $00, $00, $00, $80, $00, $01, $00, $00, $40, $00, $04, $04, $00, $00, $00, $00
lvl_074: // Floor 075 (16 moves)
    .byte $00, $00, $02, $05, $00, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $70, $00, $00, $00, $00, $0E, $20, $00, $00, $00, $00, $10, $00, $00, $A0, $01, $00, $00
    .byte $D2, $00, $01, $20, $00, $00, $02, $F1, $00, $00, $00, $01, $00, $00, $00, $10, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $0E, $00, $00, $00
    .byte $00, $08, $A0, $20, $00, $A1, $00, $00, $03, $00, $40, $00, $00, $00, $00, $00, $00, $00
lvl_075: // Floor 076 (13 moves)
    .byte $00, $00, $05, $50, $00, $00, $F0, $00, $F0, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $70, $01, $10, $00, $11, $00, $01, $10, $00, $02, $00, $00, $00, $00, $00, $00, $00, $26
    .byte $DA, $00, $00, $00, $A0, $00, $00, $00, $A0, $00, $00, $00, $02, $00, $00, $00, $00, $06
    .byte $00, $01, $10, $00, $91, $00, $01, $1F, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $00, $00, $80, $00, $00, $00, $00, $00, $20, $00, $20, $03, $00, $02
lvl_076: // Floor 077 (12 moves)
    .byte $00, $00, $00, $00, $00, $00, $05, $00, $00, $0A, $20, $0B, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $F0, $91, $00, $09, $90, $06, $70, $00, $E0, $00, $00, $00, $00, $00, $20
    .byte $D0, $00, $20, $00, $00, $00, $00, $03, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $02, $01, $10, $00, $91, $80, $01, $10, $06, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $20, $00, $00, $00, $00, $C0, $20, $A0, $00, $00, $00, $00, $00, $00, $04, $00, $00
lvl_077: // Floor 078 (12 moves)
    .byte $D0, $00, $00, $0B, $01, $00, $00, $00, $20, $00, $00, $00, $00, $01, $00, $00, $00, $00
    .byte $70, $00, $00, $02, $01, $00, $00, $10, $00, $00, $00, $00, $00, $01, $00, $10, $00, $00
    .byte $00, $01, $00, $00, $01, $00, $00, $10, $00, $20, $02, $00, $00, $01, $00, $00, $00, $00
    .byte $70, $00, $00, $11, $81, $F1, $00, $00, $00, $70, $F0, $00, $00, $01, $00, $00, $02, $00
    .byte $00, $00, $10, $00, $01, $02, $00, $00, $00, $00, $00, $04, $00, $01, $CA, $00, $03, $00
lvl_078: // Floor 079 (11 moves)
    .byte $DB, $00, $00, $00, $00, $10, $00, $00, $00, $00, $00, $0E, $00, $00, $10, $00, $00, $10
    .byte $20, $02, $10, $00, $00, $10, $00, $01, $00, $01, $00, $00, $00, $00, $18, $00, $00, $06
    .byte $00, $00, $00, $20, $00, $10, $00, $01, $00, $70, $01, $00, $00, $02, $10, $00, $01, $00
    .byte $00, $00, $00, $00, $03, $10, $00, $00, $06, $00, $00, $00, $00, $10, $10, $00, $01, $06
    .byte $00, $00, $00, $00, $E2, $10, $00, $00, $10, $00, $00, $20, $00, $00, $10, $40, $4C, $10
lvl_079: // Floor 080 (11 moves)
    .byte $00, $00, $02, $00, $00, $00, $09, $50, $00, $00, $00, $00, $01, $00, $E0, $00, $00, $90
    .byte $00, $00, $00, $00, $10, $0A, $00, $0A, $00, $00, $A0, $01, $10, $01, $00, $02, $00, $00
    .byte $D0, $00, $02, $00, $02, $00, $01, $01, $00, $00, $00, $00, $90, $00, $00, $00, $00, $00
    .byte $00, $00, $0A, $09, $00, $00, $00, $00, $00, $00, $00, $00, $08, $00, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $00, $12, $30, $00, $00, $00, $40, $00, $00, $40, $90, $00, $00, $F0
lvl_080: // Floor 081 (13 moves)
    .byte $00, $00, $00, $00, $00, $F0, $00, $20, $00, $00, $02, $00, $01, $00, $A0, $00, $80, $00
    .byte $00, $00, $F0, $10, $00, $00, $00, $00, $00, $00, $10, $0A, $00, $00, $00, $00, $01, $06
    .byte $00, $00, $09, $00, $00, $02, $00, $00, $0D, $20, $0A, $00, $09, $90, $00, $00, $00, $06
    .byte $00, $00, $00, $20, $00, $00, $00, $90, $00, $00, $02, $90, $00, $00, $00, $00, $11, $00
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $30, $04, $00, $04, $09, $00, $00, $E0
lvl_081: // Floor 082 (12 moves)
    .byte $02, $00, $50, $00, $00, $00, $00, $00, $00, $0A, $00, $2B, $00, $00, $E0, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $09, $10, $00, $00, $00, $00, $00, $0E, $00, $00, $00, $20
    .byte $DA, $00, $20, $00, $00, $00, $00, $03, $A0, $00, $00, $00, $00, $0E, $00, $00, $08, $00
    .byte $00, $01, $90, $00, $99, $00, $01, $90, $06, $02, $00, $00, $00, $00, $F0, $00, $00, $20
    .byte $0A, $00, $00, $00, $00, $00, $C2, $00, $A0, $00, $00, $00, $00, $00, $40, $40, $00, $00
lvl_082: // Floor 083 (12 moves)
    .byte $00, $00, $05, $01, $00, $0F, $00, $03, $00, $00, $01, $00, $01, $00, $00, $10, $00, $00
    .byte $70, $00, $0F, $01, $00, $0E, $00, $00, $00, $71, $00, $00, $01, $00, $10, $00, $01, $00
    .byte $00, $00, $00, $01, $00, $00, $00, $00, $06, $00, $01, $00, $01, $00, $80, $00, $00, $00
    .byte $00, $00, $01, $01, $01, $00, $00, $00, $00, $00, $00, $F0, $01, $00, $00, $00, $00, $06
    .byte $01, $00, $00, $21, $00, $00, $12, $10, $00, $DB, $02, $00, $01, $20, $02, $CA, $02, $00
lvl_083: // Floor 084 (16 moves)
    .byte $00, $50, $00, $50, $00, $00, $00, $00, $00, $00, $01, $02, $00, $00, $10, $00, $0F, $00
    .byte $00, $00, $00, $00, $00, $10, $02, $10, $00, $00, $00, $00, $08, $01, $00, $00, $10, $00
    .byte $D0, $20, $00, $10, $F0, $00, $00, $00, $10, $00, $00, $20, $00, $00, $01, $00, $10, $00
    .byte $01, $00, $00, $00, $00, $01, $00, $00, $00, $00, $00, $E0, $01, $10, $00, $00, $00, $06
    .byte $20, $00, $01, $00, $00, $20, $00, $00, $00, $00, $00, $02, $00, $00, $00, $30, $04, $00
lvl_084: // Floor 085 (12 moves)
    .byte $20, $09, $00, $02, $03, $50, $90, $05, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $0E, $00, $08, $02, $00, $00, $00, $00, $00, $00, $09, $00, $00, $10, $00, $00, $00
    .byte $D2, $00, $00, $00, $10, $00, $00, $00, $06, $00, $00, $00, $00, $02, $00, $0A, $00, $00
    .byte $00, $00, $01, $00, $00, $01, $10, $00, $00, $00, $00, $00, $A1, $00, $00, $90, $08, $06
    .byte $20, $00, $01, $80, $F0, $09, $00, $01, $00, $00, $00, $00, $00, $20, $04, $00, $F0, $00
lvl_085: // Floor 086 (18 moves)
    .byte $00, $00, $00, $50, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $20, $00, $0A, $20
    .byte $00, $00, $00, $00, $00, $00, $01, $00, $06, $70, $00, $20, $00, $00, $00, $00, $00, $06
    .byte $00, $A0, $01, $00, $AF, $00, $00, $0A, $0D, $30, $00, $00, $10, $00, $0F, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $E0, $02, $00, $00, $A0, $20, $00, $A2, $00, $00, $0A, $02
    .byte $00, $00, $00, $00, $80, $00, $80, $10, $00, $00, $00, $00, $00, $00, $40, $04, $00, $00
lvl_086: // Floor 087 (12 moves)
    .byte $0F, $00, $00, $00, $00, $05, $00, $00, $00, $0A, $08, $0B, $00, $02, $00, $00, $00, $A0
    .byte $00, $01, $90, $00, $91, $80, $01, $10, $06, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $DA, $00, $02, $00, $02, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $E0, $00, $00, $30
    .byte $00, $01, $10, $00, $19, $00, $01, $90, $00, $02, $00, $00, $00, $00, $00, $00, $0E, $00
    .byte $00, $00, $00, $02, $00, $20, $C0, $00, $A2, $00, $00, $00, $0E, $40, $04, $00, $00, $00
lvl_087: // Floor 088 (12 moves)
    .byte $00, $50, $00, $5F, $00, $00, $00, $00, $00, $00, $00, $00, $00, $08, $00, $00, $00, $10
    .byte $70, $02, $00, $00, $00, $00, $00, $00, $06, $00, $00, $00, $00, $00, $02, $00, $01, $00
    .byte $D0, $0A, $00, $02, $00, $00, $10, $00, $06, $00, $00, $02, $00, $00, $0A, $02, $00, $00
    .byte $01, $F0, $00, $00, $10, $A0, $00, $00, $02, $00, $00, $00, $10, $10, $00, $0F, $10, $03
    .byte $00, $A0, $00, $00, $00, $10, $00, $00, $10, $00, $02, $00, $00, $00, $40, $04, $00, $00
lvl_088: // Floor 089 (14 moves)
    .byte $00, $50, $00, $00, $10, $00, $02, $00, $00, $00, $E0, $01, $00, $10, $00, $00, $00, $00
    .byte $00, $20, $00, $00, $12, $10, $00, $0E, $00, $00, $00, $00, $00, $10, $00, $00, $00, $10
    .byte $00, $00, $00, $00, $10, $00, $F0, $00, $00, $00, $01, $00, $00, $10, $00, $00, $10, $00
    .byte $70, $00, $00, $12, $10, $08, $00, $00, $00, $01, $00, $12, $00, $10, $00, $00, $00, $00
    .byte $03, $00, $E0, $00, $10, $10, $00, $00, $02, $00, $04, $CA, $00, $1B, $04, $00, $00, $0D
lvl_089: // Floor 090 (13 moves)
    .byte $20, $00, $00, $00, $00, $00, $00, $02, $00, $00, $00, $00, $02, $A0, $20, $00, $0A, $03
    .byte $00, $00, $00, $00, $00, $00, $00, $F0, $00, $00, $00, $00, $00, $00, $01, $00, $00, $00
    .byte $D0, $A0, $20, $00, $A0, $10, $00, $00, $06, $70, $28, $00, $00, $01, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $00, $00, $01, $00, $06, $00, $A0, $00, $00, $F0, $00, $00, $20, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $F0, $00, $04, $4E, $00, $00, $00
lvl_090: // Floor 091 (14 moves)
    .byte $00, $20, $00, $E0, $00, $00, $55, $50, $00, $00, $00, $00, $00, $20, $02, $00, $0A, $00
    .byte $00, $00, $20, $00, $10, $00, $00, $00, $00, $30, $01, $00, $00, $E8, $00, $00, $00, $00
    .byte $20, $A0, $10, $00, $A0, $00, $00, $0A, $0D, $00, $00, $00, $01, $00, $01, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $02, $06, $20, $A0, $00, $00, $A0, $00, $10, $FA, $06
    .byte $00, $00, $88, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
lvl_091: // Floor 092 (17 moves)
    .byte $00, $20, $00, $00, $0E, $00, $50, $00, $00, $00, $A0, $02, $00, $A0, $00, $00, $0A, $20
    .byte $70, $00, $00, $00, $00, $00, $10, $10, $06, $00, $21, $00, $00, $00, $00, $01, $00, $00
    .byte $D0, $A0, $00, $00, $00, $00, $08, $00, $00, $00, $00, $10, $10, $00, $00, $10, $00, $00
    .byte $70, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $02, $00, $AE, $00, $08, $0A, $20
    .byte $00, $00, $00, $10, $E0, $00, $00, $00, $03, $00, $24, $40, $00, $00, $00, $00, $04, $00
lvl_092: // Floor 093 (13 moves)
    .byte $00, $00, $00, $00, $50, $00, $00, $50, $20, $00, $02, $0B, $00, $00, $00, $00, $00, $A0
    .byte $03, $01, $90, $F0, $91, $00, $01, $10, $00, $00, $00, $00, $00, $00, $0E, $00, $00, $00
    .byte $7A, $00, $00, $00, $00, $00, $00, $00, $AD, $02, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $09, $18, $00, $00, $00, $00, $00, $E0, $E0, $00, $00, $06
    .byte $0A, $00, $00, $20, $02, $00, $C2, $00, $A0, $02, $00, $00, $04, $00, $00, $00, $00, $00
lvl_093: // Floor 094 (14 moves)
    .byte $00, $00, $E0, $00, $05, $00, $00, $00, $00, $0A, $00, $0B, $00, $00, $0E, $00, $00, $00
    .byte $00, $09, $10, $00, $11, $00, $01, $10, $20, $70, $00, $00, $00, $00, $80, $F0, $00, $06
    .byte $DA, $00, $00, $02, $00, $00, $00, $00, $00, $72, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $00, $00, $00, $00, $00, $00, $00, $00, $08, $03
    .byte $2A, $00, $00, $00, $80, $00, $C2, $00, $A0, $00, $00, $00, $00, $20, $00, $00, $00, $00
lvl_094: // Floor 095 (13 moves)
    .byte $00, $00, $00, $00, $00, $00, $50, $50, $00, $20, $E0, $0B, $20, $E0, $00, $00, $02, $A0
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $00, $70, $00, $00, $00, $00, $88, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $20, $00, $00, $AD, $0E, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $90, $00, $11, $00, $01, $10, $00, $00, $08, $00, $00, $00, $0F, $00, $00, $06
    .byte $3A, $00, $00, $00, $00, $00, $C0, $00, $A0, $00, $02, $00, $00, $00, $00, $02, $00, $00
lvl_095: // Floor 096 (17 moves)
    .byte $D0, $00, $02, $0B, $00, $10, $0C, $10, $20, $00, $10, $00, $00, $00, $10, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $10, $00, $00, $00, $00, $10, $00, $10, $00, $12, $01, $00, $06
    .byte $70, $00, $0E, $00, $00, $10, $00, $00, $10, $00, $01, $00, $10, $0F, $10, $01, $00, $00
    .byte $70, $10, $00, $00, $00, $10, $08, $00, $06, $00, $00, $F0, $F0, $00, $10, $00, $00, $00
    .byte $00, $08, $00, $00, $00, $10, $01, $02, $00, $00, $00, $20, $00, $00, $10, $00, $00, $32
lvl_096: // Floor 097 (12 moves)
    .byte $00, $05, $00, $00, $12, $00, $00, $50, $00, $00, $10, $00, $00, $10, $01, $00, $00, $00
    .byte $00, $10, $10, $00, $13, $00, $00, $10, $00, $00, $00, $01, $0F, $10, $00, $00, $00, $06
    .byte $00, $00, $00, $0E, $12, $00, $00, $00, $06, $70, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $2F, $00, $70, $00, $00, $00, $10, $01, $00, $01, $00
    .byte $00, $00, $01, $02, $10, $00, $08, $00, $00, $D2, $00, $B0, $00, $10, $20, $0C, $A2, $00
lvl_097: // Floor 098 (16 moves)
    .byte $30, $00, $00, $50, $00, $00, $00, $00, $00, $00, $A0, $80, $00, $00, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $02, $06, $00, $00, $01, $00, $80, $00, $01, $00, $06
    .byte $70, $A0, $00, $00, $A0, $00, $00, $1A, $0D, $00, $01, $00, $E2, $00, $00, $20, $12, $00
    .byte $00, $00, $00, $00, $10, $00, $00, $00, $06, $00, $A0, $00, $20, $02, $00, $00, $EA, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $0E, $00, $00, $40, $04, $00, $00, $00, $00, $00, $00
lvl_098: // Floor 099 (13 moves)
    .byte $00, $00, $00, $00, $00, $50, $05, $05, $00, $30, $00, $00, $0A, $20, $00, $02, $00, $00
    .byte $00, $E0, $00, $20, $00, $0E, $01, $00, $00, $00, $00, $F0, $A0, $10, $00, $00, $10, $00
    .byte $00, $00, $01, $00, $00, $00, $00, $00, $0D, $00, $00, $00, $02, $01, $10, $00, $00, $06
    .byte $00, $02, $00, $0A, $00, $00, $80, $00, $00, $00, $E0, $00, $00, $00, $08, $00, $00, $10
    .byte $00, $00, $00, $02, $00, $80, $00, $00, $00, $00, $40, $00, $00, $00, $00, $00, $00, $00
lvl_099: // Floor 100 (12 moves)
    .byte $00, $00, $00, $00, $00, $05, $00, $00, $00, $0A, $00, $EB, $00, $00, $00, $02, $00, $A2
    .byte $00, $01, $10, $00, $91, $00, $01, $10, $00, $00, $00, $00, $00, $80, $00, $F0, $00, $00
    .byte $D0, $00, $00, $00, $02, $00, $00, $00, $A0, $02, $00, $00, $00, $00, $00, $00, $00, $F0
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $00, $70, $00, $08, $00, $00, $00, $00, $00, $03
    .byte $00, $00, $00, $00, $00, $00, $C2, $00, $A0, $02, $00, $00, $04, $00, $04, $04, $00, $00
lvl_100: // Floor 101 (13 moves)
    .byte $00, $05, $00, $00, $00, $00, $05, $05, $00, $00, $00, $00, $00, $00, $80, $00, $00, $A0
    .byte $00, $01, $90, $00, $11, $00, $81, $10, $00, $00, $08, $00, $00, $00, $F0, $00, $00, $00
    .byte $D0, $00, $20, $00, $A0, $00, $F0, $00, $A2, $70, $00, $00, $00, $00, $02, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $90, $20, $00, $00, $00, $00, $00, $0F, $00, $00, $00
    .byte $00, $00, $02, $0E, $00, $00, $02, $00, $A0, $00, $00, $00, $04, $00, $00, $40, $00, $23
lvl_101: // Floor 102 (14 moves)
    .byte $0E, $00, $00, $00, $03, $E0, $20, $00, $00, $00, $00, $00, $00, $01, $00, $00, $0A, $00
    .byte $70, $00, $01, $10, $00, $20, $00, $00, $E0, $02, $00, $00, $00, $00, $01, $00, $00, $00
    .byte $D0, $A0, $00, $10, $00, $10, $00, $0A, $00, $00, $20, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $00, $00, $08, $00, $00, $00, $00, $20, $A0, $00, $00, $A1, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $40, $04, $00, $04, $40, $00, $00
lvl_102: // Floor 103 (19 moves)
    .byte $00, $F2, $00, $02, $00, $10, $20, $30, $00, $00, $00, $00, $00, $00, $10, $01, $00, $00
    .byte $00, $00, $10, $F0, $00, $10, $00, $12, $10, $70, $00, $00, $00, $10, $10, $00, $10, $06
    .byte $00, $E0, $00, $00, $00, $10, $00, $00, $00, $70, $00, $00, $00, $00, $10, $00, $00, $00
    .byte $70, $00, $00, $10, $00, $10, $00, $10, $26, $00, $00, $00, $00, $00, $12, $00, $11, $00
    .byte $00, $00, $80, $01, $10, $10, $02, $00, $00, $D0, $00, $0B, $00, $00, $10, $00, $C1, $00
lvl_103: // Floor 104 (15 moves)
    .byte $00, $50, $00, $52, $00, $50, $05, $00, $00, $20, $00, $2A, $A0, $10, $00, $00, $00, $00
    .byte $70, $00, $01, $00, $00, $00, $10, $08, $00, $00, $00, $00, $01, $01, $00, $00, $00, $06
    .byte $D0, $02, $0A, $1F, $00, $00, $00, $00, $06, $00, $00, $10, $F0, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $0A, $00, $00, $10, $00, $00, $00, $00, $A0, $00, $00, $00, $08, $01, $F0
    .byte $00, $00, $00, $00, $00, $02, $10, $00, $00, $00, $00, $20, $00, $03, $00, $00, $00, $00
lvl_104: // Floor 105 (15 moves)
    .byte $0E, $00, $00, $00, $05, $00, $00, $00, $00, $0A, $00, $80, $00, $00, $00, $00, $00, $00
    .byte $02, $09, $10, $00, $11, $00, $01, $10, $06, $00, $08, $00, $F0, $00, $08, $00, $00, $20
    .byte $DA, $00, $02, $00, $A2, $00, $00, $00, $A0, $70, $00, $00, $00, $E0, $00, $00, $00, $00
    .byte $70, $01, $10, $00, $11, $00, $01, $90, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $00, $00, $00, $00, $A3, $02, $00, $00, $E0, $00, $00, $04, $00, $20
lvl_105: // Floor 106 (13 moves)
    .byte $00, $00, $00, $00, $E5, $20, $00, $05, $00, $00, $00, $00, $00, $00, $00, $E0, $00, $00
    .byte $70, $01, $00, $00, $00, $00, $00, $01, $00, $70, $00, $00, $00, $00, $00, $00, $0F, $23
    .byte $D0, $00, $00, $00, $02, $A0, $20, $00, $10, $00, $00, $00, $00, $00, $00, $80, $00, $00
    .byte $70, $00, $00, $00, $80, $00, $00, $10, $00, $01, $0A, $00, $80, $01, $00, $21, $02, $00
    .byte $00, $A0, $00, $00, $0E, $10, $00, $00, $02, $00, $00, $04, $00, $00, $00, $04, $00, $00
lvl_106: // Floor 107 (14 moves)
    .byte $02, $00, $00, $00, $05, $10, $00, $00, $02, $00, $00, $00, $00, $00, $12, $00, $00, $00
    .byte $00, $00, $10, $00, $00, $10, $00, $00, $00, $00, $10, $00, $00, $10, $10, $00, $00, $10
    .byte $00, $00, $00, $00, $E0, $13, $00, $00, $10, $20, $00, $00, $0E, $00, $10, $10, $00, $00
    .byte $00, $00, $00, $00, $00, $10, $00, $01, $00, $00, $E2, $E0, $00, $00, $10, $00, $00, $06
    .byte $20, $00, $00, $80, $00, $12, $01, $00, $00, $D0, $0B, $04, $00, $00, $10, $04, $0C, $10
lvl_107: // Floor 108 (13 moves)
    .byte $00, $05, $00, $00, $25, $00, $00, $05, $00, $00, $00, $00, $00, $AF, $00, $00, $0A, $F0
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $02
    .byte $D0, $00, $00, $02, $A0, $00, $20, $0A, $03, $00, $00, $00, $00, $00, $0F, $00, $00, $00
    .byte $00, $00, $01, $00, $00, $00, $00, $00, $06, $00, $A0, $00, $81, $A0, $02, $00, $0A, $00
    .byte $00, $00, $00, $00, $20, $01, $00, $10, $00, $00, $F0, $40, $00, $00, $04, $00, $04, $00
lvl_108: // Floor 109 (14 moves)
    .byte $00, $00, $00, $00, $00, $00, $00, $50, $00, $00, $A0, $00, $00, $A0, $0F, $00, $0A, $00
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $06, $00, $00, $01, $00, $00, $00, $00, $00, $00
    .byte $D2, $A0, $00, $10, $A0, $00, $00, $0A, $06, $00, $00, $00, $01, $20, $02, $10, $00, $06
    .byte $00, $00, $0E, $00, $10, $00, $00, $00, $06, $00, $A0, $20, $00, $AE, $00, $00, $0A, $20
    .byte $00, $00, $00, $10, $00, $00, $80, $00, $00, $00, $00, $00, $00, $03, $00, $00, $00, $00
lvl_109: // Floor 110 (18 moves)
    .byte $20, $00, $0E, $00, $05, $00, $50, $00, $00, $00, $A0, $00, $02, $A0, $0F, $00, $0A, $00
    .byte $00, $F0, $00, $00, $00, $00, $00, $00, $00, $00, $21, $00, $00, $00, $00, $00, $00, $06
    .byte $00, $A0, $00, $10, $A8, $00, $00, $0A, $0D, $00, $00, $00, $00, $0E, $00, $01, $00, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $A0, $00, $00, $A0, $00, $10, $0A, $00
    .byte $00, $00, $01, $01, $00, $01, $10, $00, $00, $03, $00, $00, $20, $00, $00, $20, $00, $02
lvl_110: // Floor 111 (20 moves)
    .byte $00, $00, $00, $00, $00, $05, $00, $05, $00, $00, $00, $80, $00, $00, $00, $00, $00, $00
    .byte $70, $00, $00, $0F, $02, $01, $00, $00, $10, $00, $10, $00, $00, $00, $00, $00, $10, $00
    .byte $00, $02, $01, $00, $00, $00, $01, $00, $0D, $00, $00, $00, $08, $00, $0A, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $0A, $00, $00, $02, $00, $01, $0A, $02, $0A, $0A, $02, $10, $00
    .byte $00, $E0, $00, $00, $00, $02, $00, $00, $00, $00, $04, $3F, $00, $00, $00, $00, $00, $00
lvl_111: // Floor 112 (14 moves)
    .byte $00, $00, $00, $00, $00, $50, $00, $00, $00, $00, $00, $0B, $00, $00, $00, $00, $00, $A2
    .byte $00, $01, $10, $00, $11, $00, $09, $10, $06, $00, $00, $00, $0E, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $08, $00, $00, $00, $AD, $00, $00, $00, $00, $00, $00, $F0, $00, $06
    .byte $00, $01, $10, $00, $91, $00, $01, $10, $00, $32, $08, $00, $80, $00, $00, $00, $00, $00
    .byte $0A, $02, $00, $02, $00, $00, $C0, $20, $A0, $00, $00, $0E, $00, $00, $00, $04, $00, $20
lvl_112: // Floor 113 (13 moves)
    .byte $D0, $B2, $F0, $00, $00, $15, $00, $50, $C1, $21, $00, $00, $00, $00, $10, $00, $01, $00
    .byte $00, $00, $00, $00, $00, $10, $00, $01, $00, $00, $00, $00, $00, $00, $10, $10, $00, $00
    .byte $00, $20, $00, $80, $0F, $10, $00, $10, $06, $00, $00, $00, $00, $00, $10, $00, $80, $00
    .byte $00, $02, $10, $00, $08, $12, $30, $E0, $00, $20, $10, $00, $00, $00, $10, $01, $00, $16
    .byte $00, $00, $00, $01, $00, $10, $00, $10, $00, $00, $02, $00, $00, $04, $10, $00, $04, $00
lvl_113: // Floor 114 (18 moves)
    .byte $00, $00, $05, $05, $00, $00, $00, $50, $00, $00, $AF, $00, $00, $A0, $01, $00, $8A, $00
    .byte $00, $00, $20, $00, $00, $20, $10, $00, $00, $00, $80, $00, $00, $20, $00, $00, $00, $00
    .byte $70, $A1, $00, $00, $A0, $00, $00, $0A, $0D, $00, $00, $10, $00, $00, $00, $00, $00, $06
    .byte $00, $00, $82, $00, $02, $10, $00, $00, $00, $00, $A0, $01, $00, $A0, $00, $20, $00, $00
    .byte $00, $00, $00, $00, $00, $0E, $00, $00, $00, $30, $02, $00, $00, $00, $00, $00, $E0, $00
lvl_114: // Floor 115 (15 moves)
    .byte $00, $50, $00, $00, $25, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $20, $0A, $02
    .byte $70, $20, $00, $00, $00, $18, $00, $00, $00, $00, $08, $00, $E0, $00, $10, $80, $00, $00
    .byte $00, $A0, $00, $00, $A0, $10, $02, $0A, $0D, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $70, $00, $E0, $01, $00, $00, $00, $00, $00, $20, $A0, $00, $00, $A0, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $00, $01, $00, $00, $00, $00, $00, $30, $00, $04, $00, $0E, $00, $00
lvl_115: // Floor 116 (17 moves)
    .byte $00, $50, $00, $05, $20, $00, $00, $00, $00, $00, $A0, $10, $00, $A0, $00, $F0, $00, $20
    .byte $70, $00, $08, $00, $00, $00, $E0, $E0, $00, $00, $00, $00, $00, $20, $00, $00, $00, $00
    .byte $00, $A0, $08, $00, $A0, $00, $00, $0A, $0D, $00, $00, $00, $00, $00, $00, $01, $00, $06
    .byte $70, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $20, $02, $A0, $00, $21, $0A, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $04, $00, $00, $00, $04, $30, $00, $00
lvl_116: // Floor 117 (13 moves)
    .byte $02, $05, $00, $00, $00, $05, $00, $00, $00, $0A, $00, $0B, $00, $00, $20, $00, $20, $A0
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $00, $70, $00, $00, $00, $08, $00, $00, $E0, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $AD, $20, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $90, $00, $00, $F0, $00, $00, $00, $00, $00, $0E, $00
    .byte $3A, $00, $00, $00, $20, $E0, $C0, $02, $00, $00, $04, $00, $04, $04, $40, $00, $00, $00
lvl_117: // Floor 118 (16 moves)
    .byte $00, $20, $00, $50, $00, $F0, $E0, $00, $00, $00, $A0, $20, $00, $00, $20, $00, $00, $03
    .byte $00, $00, $F0, $00, $00, $00, $00, $00, $06, $00, $00, $00, $80, $00, $00, $00, $00, $00
    .byte $D0, $00, $00, $02, $00, $00, $0A, $00, $10, $70, $00, $00, $00, $00, $00, $00, $00, $10
    .byte $0A, $20, $00, $10, $00, $00, $0F, $02, $00, $70, $A0, $00, $00, $00, $00, $00, $10, $A6
    .byte $00, $00, $00, $00, $00, $A0, $01, $00, $00, $00, $00, $00, $00, $04, $04, $00, $00, $00
lvl_118: // Floor 119 (15 moves)
    .byte $0F, $00, $00, $00, $05, $13, $0E, $20, $00, $00, $00, $00, $00, $00, $10, $11, $00, $00
    .byte $00, $10, $80, $00, $00, $10, $80, $00, $E0, $00, $00, $00, $00, $10, $10, $00, $01, $06
    .byte $00, $10, $00, $00, $00, $12, $00, $00, $10, $00, $02, $00, $00, $00, $10, $02, $00, $00
    .byte $70, $00, $00, $00, $00, $10, $10, $01, $00, $00, $00, $01, $00, $00, $10, $00, $00, $E6
    .byte $00, $10, $00, $20, $00, $10, $02, $01, $00, $D0, $00, $0B, $00, $20, $10, $0C, $10, $00
lvl_119: // Floor 120 (14 moves)
    .byte $00, $00, $20, $01, $20, $0C, $10, $00, $00, $00, $00, $00, $31, $00, $10, $00, $00, $00
    .byte $00, $00, $00, $01, $00, $00, $00, $00, $16, $21, $01, $11, $01, $02, $00, $10, $F0, $00
    .byte $00, $00, $08, $01, $00, $81, $00, $00, $00, $70, $00, $00, $01, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $01, $20, $01, $00, $00, $00, $71, $00, $E0, $21, $00, $00, $00, $00, $06
    .byte $00, $00, $00, $01, $00, $01, $00, $0F, $E0, $D0, $0B, $00, $01, $00, $00, $44, $00, $00
lvl_120: // Floor 121 (16 moves)
    .byte $00, $00, $00, $02, $00, $00, $00, $00, $03, $00, $A0, $00, $00, $10, $00, $00, $00, $00
    .byte $70, $20, $10, $00, $00, $01, $00, $02, $00, $00, $00, $00, $F0, $10, $00, $00, $00, $00
    .byte $D0, $A0, $00, $00, $A0, $00, $02, $0A, $20, $70, $00, $00, $00, $20, $08, $00, $0E, $E6
    .byte $00, $01, $00, $00, $00, $08, $00, $00, $00, $00, $A0, $00, $18, $A0, $00, $00, $0A, $06
    .byte $00, $20, $00, $00, $00, $0E, $00, $00, $00, $00, $00, $E0, $04, $40, $00, $00, $00, $00
lvl_121: // Floor 122 (14 moves)
    .byte $02, $00, $00, $50, $50, $00, $00, $00, $00, $00, $1A, $00, $00, $00, $00, $00, $02, $00
    .byte $70, $20, $10, $10, $00, $F0, $00, $00, $00, $70, $0E, $0E, $00, $90, $0A, $00, $00, $90
    .byte $DA, $02, $00, $00, $00, $80, $00, $00, $93, $20, $01, $00, $81, $00, $00, $00, $00, $00
    .byte $09, $00, $00, $00, $00, $00, $01, $00, $00, $00, $20, $00, $00, $01, $01, $00, $00, $00
    .byte $00, $00, $00, $80, $00, $00, $E0, $00, $02, $00, $00, $40, $44, $00, $00, $00, $00, $90
lvl_122: // Floor 123 (17 moves)
    .byte $00, $00, $05, $00, $00, $20, $00, $05, $00, $00, $00, $10, $00, $00, $00, $0A, $00, $E0
    .byte $70, $00, $00, $00, $00, $00, $00, $10, $10, $70, $00, $00, $00, $0E, $00, $20, $00, $00
    .byte $70, $00, $00, $00, $01, $F0, $00, $00, $2D, $00, $A0, $00, $20, $00, $00, $00, $20, $00
    .byte $00, $30, $00, $18, $00, $00, $00, $00, $00, $00, $00, $00, $00, $2A, $F0, $A0, $00, $20
    .byte $00, $0E, $00, $00, $00, $10, $00, $00, $00, $00, $00, $00, $00, $40, $00, $20, $04, $00
lvl_123: // Floor 124 (14 moves)
    .byte $00, $00, $03, $00, $00, $00, $00, $02, $00, $0A, $02, $00, $00, $20, $00, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $02, $20, $F0, $00, $00, $00, $00, $0E, $00, $00
    .byte $0A, $00, $00, $00, $A0, $00, $02, $00, $0D, $70, $00, $00, $00, $20, $00, $80, $00, $06
    .byte $00, $01, $10, $00, $19, $0F, $09, $10, $06, $00, $00, $00, $00, $0E, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $08, $00, $A0, $00, $00, $04, $00, $40, $40, $00, $04, $00
lvl_124: // Floor 125 (19 moves)
    .byte $00, $E0, $00, $05, $05, $00, $05, $00, $00, $2A, $00, $00, $00, $00, $02, $00, $00, $20
    .byte $00, $09, $10, $00, $11, $00, $01, $10, $00, $00, $00, $02, $00, $00, $00, $00, $03, $00
    .byte $DA, $00, $00, $00, $A0, $02, $00, $02, $00, $00, $00, $00, $00, $20, $0F, $00, $00, $00
    .byte $00, $09, $10, $00, $91, $00, $01, $10, $06, $00, $80, $00, $00, $00, $00, $00, $00, $00
    .byte $2A, $00, $00, $00, $80, $00, $0E, $00, $A0, $00, $00, $00, $00, $00, $00, $00, $E4, $00
lvl_125: // Floor 126 (14 moves)
    .byte $D0, $0B, $05, $01, $00, $05, $00, $00, $C1, $20, $00, $10, $01, $00, $00, $00, $02, $F0
    .byte $00, $00, $20, $01, $20, $0E, $00, $00, $00, $0F, $01, $00, $01, $00, $01, $00, $08, $20
    .byte $00, $00, $00, $01, $01, $01, $00, $00, $10, $00, $00, $E0, $01, $20, $00, $00, $00, $00
    .byte $70, $E0, $00, $81, $00, $00, $00, $00, $16, $00, $00, $01, $01, $00, $00, $00, $10, $06
    .byte $01, $00, $00, $01, $20, $10, $00, $00, $00, $00, $00, $44, $01, $03, $00, $00, $00, $00
lvl_126: // Floor 127 (19 moves)
    .byte $00, $00, $00, $50, $20, $30, $50, $50, $00, $02, $A0, $00, $00, $00, $01, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $06, $00, $00, $00, $00, $00, $00, $8E, $00, $00
    .byte $D0, $A2, $00, $00, $00, $00, $00, $2A, $06, $00, $00, $00, $00, $00, $20, $00, $00, $00
    .byte $00, $20, $10, $00, $00, $0F, $00, $00, $06, $00, $A8, $00, $01, $A0, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $20, $00, $80, $00, $00, $00, $00, $00, $2E, $0E, $04, $04, $00
lvl_127: // Floor 128 (15 moves)
    .byte $00, $00, $00, $00, $00, $00, $50, $00, $02, $20, $A0, $00, $80, $00, $08, $00, $0A, $03
    .byte $00, $00, $00, $00, $01, $00, $00, $00, $00, $70, $00, $00, $00, $00, $00, $00, $00, $02
    .byte $D0, $A0, $0F, $00, $A0, $08, $00, $0A, $00, $00, $20, $00, $00, $10, $00, $00, $00, $00
    .byte $70, $00, $0F, $00, $02, $00, $02, $00, $00, $02, $A0, $00, $F0, $A0, $80, $00, $0A, $00
    .byte $00, $00, $00, $01, $00, $00, $00, $10, $00, $00, $24, $00, $00, $04, $00, $4F, $00, $00
lvl_128: // Floor 129 (16 moves)
    .byte $00, $00, $00, $00, $90, $02, $09, $02, $0D, $00, $01, $00, $00, $10, $00, $00, $00, $00
    .byte $70, $02, $00, $00, $00, $2E, $01, $00, $00, $00, $0A, $00, $00, $00, $00, $02, $00, $00
    .byte $00, $00, $0F, $00, $20, $02, $00, $10, $00, $00, $00, $09, $80, $00, $00, $10, $00, $00
    .byte $00, $08, $00, $09, $01, $0A, $00, $00, $06, $00, $00, $10, $01, $00, $00, $E0, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $09, $40, $00, $F0, $40, $43, $04, $00, $00
lvl_129: // Floor 130 (16 moves)
    .byte $00, $50, $00, $00, $50, $0E, $00, $50, $20, $2A, $00, $0B, $00, $00, $00, $00, $00, $A0
    .byte $70, $01, $10, $00, $19, $00, $01, $10, $30, $00, $00, $E0, $00, $00, $00, $00, $00, $06
    .byte $DA, $00, $20, $00, $00, $00, $00, $00, $A0, $70, $00, $08, $00, $00, $00, $E0, $00, $00
    .byte $00, $01, $90, $00, $19, $00, $01, $10, $20, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $0E, $E0, $00, $00, $20, $C0, $20, $A0, $00, $04, $00, $04, $00, $00, $00, $00, $20
lvl_130: // Floor 131 (18 moves)
    .byte $03, $00, $00, $00, $00, $0F, $00, $50, $00, $0A, $00, $0B, $0F, $00, $00, $80, $00, $A2
    .byte $72, $01, $10, $00, $19, $00, $01, $10, $00, $70, $00, $00, $00, $00, $00, $00, $00, $26
    .byte $2A, $00, $00, $00, $00, $20, $00, $00, $AD, $70, $00, $00, $00, $00, $E0, $00, $00, $00
    .byte $00, $09, $10, $00, $19, $00, $01, $10, $00, $00, $08, $00, $00, $0E, $00, $00, $00, $06
    .byte $2A, $00, $00, $00, $80, $00, $C2, $00, $00, $00, $F0, $00, $00, $00, $00, $04, $00, $20
lvl_131: // Floor 132 (14 moves)
    .byte $00, $50, $50, $50, $10, $00, $00, $0E, $20, $00, $00, $00, $02, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $10, $00, $F0, $00, $00, $70, $10, $08, $00, $10, $00, $01, $01, $00
    .byte $00, $00, $10, $00, $10, $00, $00, $00, $00, $70, $00, $F1, $00, $10, $00, $08, $08, $00
    .byte $00, $10, $20, $02, $10, $00, $08, $00, $23, $00, $00, $00, $00, $12, $01, $00, $F0, $00
    .byte $00, $00, $00, $00, $10, $10, $00, $00, $02, $D0, $00, $B0, $00, $10, $00, $00, $02, $C1
lvl_132: // Floor 133 (14 moves)
    .byte $00, $00, $00, $00, $50, $05, $00, $05, $00, $00, $AF, $2E, $02, $A0, $02, $10, $0A, $00
    .byte $00, $30, $00, $00, $01, $00, $0F, $00, $06, $00, $00, $01, $E0, $00, $00, $00, $00, $00
    .byte $00, $A0, $20, $02, $A0, $02, $00, $0A, $0D, $00, $08, $00, $00, $01, $81, $00, $00, $00
    .byte $70, $00, $00, $00, $00, $00, $00, $00, $06, $00, $A0, $20, $0E, $A0, $00, $00, $0A, $20
    .byte $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $04, $04, $00, $00, $00, $00, $00
lvl_133: // Floor 134 (16 moves)
    .byte $00, $00, $00, $05, $00, $00, $00, $05, $00, $00, $20, $02, $00, $A0, $02, $1F, $0A, $E0
    .byte $00, $80, $00, $00, $00, $00, $00, $00, $00, $70, $08, $00, $00, $00, $00, $00, $00, $00
    .byte $D0, $A0, $20, $00, $01, $00, $8F, $0A, $00, $70, $20, $00, $0E, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $28, $10, $00, $00, $70, $A0, $02, $00, $A0, $01, $00, $00, $00
    .byte $00, $0E, $00, $00, $00, $00, $10, $00, $00, $00, $20, $04, $00, $00, $30, $40, $00, $00
lvl_134: // Floor 135 (14 moves)
    .byte $00, $00, $00, $00, $00, $55, $00, $0E, $00, $20, $00, $0B, $00, $00, $00, $00, $20, $A0
    .byte $70, $01, $10, $00, $19, $80, $09, $10, $30, $70, $00, $00, $0E, $E0, $00, $00, $00, $00
    .byte $DA, $02, $00, $00, $20, $00, $00, $00, $A2, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $00, $01, $10, $F0, $19, $00, $01, $10, $06, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $00, $00, $02, $00, $00, $00, $C0, $20, $A0, $00, $00, $40, $00, $00, $00, $00, $00, $20
lvl_135: // Floor 136 (19 moves)
    .byte $00, $00, $05, $0F, $00, $00, $00, $0F, $00, $01, $20, $00, $00, $00, $00, $00, $80, $A0
    .byte $20, $00, $A0, $00, $00, $00, $00, $00, $06, $00, $A0, $A0, $00, $00, $00, $A0, $20, $00
    .byte $7A, $00, $00, $0F, $00, $20, $00, $00, $0D, $72, $18, $01, $00, $00, $00, $00, $00, $00
    .byte $70, $00, $00, $00, $00, $08, $00, $00, $00, $01, $00, $00, $00, $10, $00, $00, $00, $06
    .byte $01, $00, $20, $00, $00, $00, $00, $00, $00, $00, $23, $00, $E0, $02, $00, $00, $00, $00
lvl_136: // Floor 137 (15 moves)
    .byte $00, $00, $50, $05, $50, $00, $05, $00, $00, $0A, $00, $00, $00, $00, $02, $00, $00, $A0
    .byte $70, $09, $10, $00, $11, $00, $F1, $90, $00, $00, $00, $00, $00, $00, $80, $00, $00, $20
    .byte $DA, $00, $00, $00, $A0, $F0, $00, $00, $03, $00, $00, $02, $E0, $00, $00, $00, $20, $00
    .byte $00, $09, $10, $00, $91, $00, $01, $10, $20, $70, $00, $00, $00, $80, $00, $00, $E0, $00
    .byte $00, $00, $00, $00, $00, $80, $00, $00, $A0, $00, $00, $02, $00, $00, $00, $00, $00, $02
lvl_137: // Floor 138 (16 moves)
    .byte $00, $20, $00, $00, $20, $00, $30, $00, $00, $00, $A0, $01, $00, $AF, $0E, $00, $0A, $20
    .byte $70, $00, $00, $08, $00, $01, $0F, $00, $06, $00, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $D0, $A0, $00, $00, $20, $00, $F0, $0A, $20, $00, $00, $00, $10, $00, $20, $00, $10, $00
    .byte $00, $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $00, $06
    .byte $00, $00, $18, $00, $00, $00, $00, $00, $00, $00, $00, $40, $0F, $04, $00, $40, $00, $00
lvl_138: // Floor 139 (15 moves)
    .byte $00, $00, $00, $00, $00, $50, $00, $02, $00, $00, $01, $00, $00, $00, $00, $02, $00, $00
    .byte $70, $2E, $00, $08, $00, $00, $00, $A0, $00, $70, $F0, $00, $00, $00, $00, $00, $00, $00
    .byte $01, $00, $00, $00, $02, $00, $00, $00, $0D, $00, $00, $80, $00, $09, $01, $10, $00, $00
    .byte $70, $0A, $00, $1A, $00, $00, $00, $19, $00, $70, $00, $10, $00, $00, $01, $00, $00, $06
    .byte $00, $F0, $00, $00, $00, $00, $90, $90, $10, $20, $02, $03, $20, $90, $00, $2E, $00, $90
lvl_139: // Floor 140 (18 moves)
    .byte $00, $50, $00, $00, $2F, $00, $05, $50, $00, $20, $A0, $00, $00, $A0, $20, $00, $0A, $02
    .byte $00, $00, $00, $00, $00, $10, $10, $00, $00, $0E, $00, $00, $E0, $00, $00, $00, $02, $00
    .byte $70, $20, $00, $00, $00, $00, $00, $0A, $0D, $70, $00, $00, $00, $00, $10, $00, $00, $00
    .byte $00, $00, $88, $00, $00, $00, $10, $F0, $00, $02, $00, $00, $00, $A1, $00, $00, $0A, $06
    .byte $00, $00, $00, $00, $08, $00, $00, $00, $00, $30, $02, $00, $E0, $00, $00, $00, $04, $00
lvl_140: // Floor 141 (14 moves)
    .byte $00, $00, $00, $00, $00, $00, $5E, $E0, $00, $2A, $00, $00, $20, $00, $02, $00, $00, $A0
    .byte $00, $01, $90, $00, $19, $00, $01, $10, $00, $00, $08, $00, $F0, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $A0, $80, $00, $00, $AD, $70, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $70, $01, $90, $F0, $11, $00, $01, $10, $00, $00, $08, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $20, $00, $00, $20, $00, $00, $A2, $23, $40, $00, $00, $00, $00, $00, $40, $00
lvl_141: // Floor 142 (15 moves)
    .byte $00, $00, $50, $00, $00, $00, $00, $00, $00, $0A, $30, $0F, $00, $00, $02, $00, $00, $00
    .byte $02, $01, $10, $00, $91, $00, $01, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $20
    .byte $7A, $00, $00, $80, $A0, $00, $20, $00, $AD, $00, $00, $80, $00, $80, $00, $00, $00, $00
    .byte $00, $09, $90, $00, $91, $00, $01, $10, $06, $00, $00, $08, $00, $00, $00, $00, $00, $06
    .byte $0A, $00, $00, $00, $20, $F0, $00, $00, $A0, $02, $00, $00, $4F, $04, $F0, $04, $04, $20
lvl_142: // Floor 143 (17 moves)
    .byte $00, $C1, $03, $00, $01, $00, $B0, $00, $2D, $00, $20, $00, $00, $01, $00, $00, $00, $10
    .byte $00, $10, $00, $0F, $01, $20, $00, $00, $00, $70, $00, $80, $00, $01, $00, $02, $00, $00
    .byte $00, $00, $00, $00, $01, $00, $10, $01, $00, $70, $00, $00, $00, $01, $00, $00, $00, $F0
    .byte $00, $00, $10, $11, $01, $08, $01, $00, $02, $70, $01, $00, $00, $01, $20, $00, $00, $E0
    .byte $00, $18, $00, $E0, $01, $00, $00, $00, $00, $00, $40, $00, $40, $41, $E2, $00, $02, $00
lvl_143: // Floor 144 (14 moves)
    .byte $00, $20, $05, $00, $50, $00, $00, $00, $00, $00, $A0, $00, $00, $A1, $00, $00, $02, $00
    .byte $70, $00, $00, $01, $20, $00, $E0, $0E, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $D0, $A0, $00, $02, $A1, $00, $00, $80, $00, $00, $21, $00, $00, $10, $00, $01, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $20, $00, $00, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $E0, $0E, $10, $03, $00, $40, $00, $40, $40, $00, $44, $0F, $20
lvl_144: // Floor 145 (17 moves)
    .byte $00, $50, $00, $20, $00, $00, $50, $05, $00, $00, $A0, $00, $01, $00, $10, $08, $0A, $00
    .byte $00, $00, $00, $10, $00, $00, $01, $00, $00, $70, $00, $00, $0F, $00, $08, $00, $00, $00
    .byte $00, $00, $02, $0F, $A2, $00, $00, $0A, $0D, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $70, $01, $00, $00, $20, $F0, $00, $82, $00, $0E, $A2, $00, $00, $A0, $80, $00, $0A, $00
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $00, $03, $00, $00, $04, $40, $00, $00, $E0, $00
lvl_145: // Floor 146 (14 moves)
    .byte $0E, $00, $00, $50, $00, $50, $05, $00, $00, $00, $A0, $00, $00, $A0, $00, $01, $0A, $00
    .byte $00, $00, $00, $10, $00, $00, $00, $00, $00, $70, $01, $E0, $00, $20, $00, $00, $00, $06
    .byte $D0, $A0, $00, $00, $A8, $00, $00, $0A, $06, $00, $20, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $02, $00, $02, $E0, $00, $00, $20, $A0, $20, $00, $A2, $00, $10, $EA, $00
    .byte $00, $00, $80, $00, $00, $88, $00, $00, $02, $00, $00, $04, $00, $40, $00, $00, $00, $03
lvl_146: // Floor 147 (14 moves)
    .byte $00, $00, $50, $00, $50, $00, $00, $E0, $00, $0A, $20, $0B, $00, $00, $0F, $00, $00, $A2
    .byte $70, $01, $90, $00, $11, $00, $01, $10, $00, $02, $00, $00, $80, $00, $00, $00, $00, $36
    .byte $DA, $00, $00, $00, $00, $02, $00, $00, $A0, $70, $00, $00, $00, $00, $00, $00, $00, $F0
    .byte $00, $01, $1F, $00, $91, $00, $01, $10, $00, $00, $80, $00, $00, $00, $00, $00, $00, $20
    .byte $00, $02, $00, $00, $00, $00, $C0, $00, $A0, $02, $40, $00, $00, $E0, $00, $00, $00, $00
lvl_147: // Floor 148 (14 moves)
    .byte $00, $E0, $00, $02, $00, $00, $00, $32, $00, $00, $80, $0B, $00, $00, $02, $00, $00, $A0
    .byte $00, $F9, $10, $00, $19, $00, $01, $10, $00, $72, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $DA, $00, $00, $00, $00, $00, $00, $00, $06, $00, $08, $00, $00, $00, $0E, $00, $00, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $00, $0E, $00, $08, $00, $00, $00, $00, $00, $00
    .byte $0A, $02, $00, $00, $00, $00, $C0, $80, $A2, $02, $40, $0E, $00, $00, $00, $00, $40, $00
lvl_148: // Floor 149 (14 moves)
    .byte $00, $00, $00, $50, $55, $00, $05, $00, $00, $0A, $00, $02, $00, $00, $00, $E0, $00, $A0
    .byte $00, $01, $10, $00, $19, $00, $01, $10, $00, $00, $00, $08, $00, $00, $00, $00, $00, $F0
    .byte $DA, $00, $00, $02, $A0, $00, $00, $02, $A0, $70, $00, $00, $8F, $00, $00, $02, $30, $00
    .byte $00, $01, $90, $00, $19, $00, $09, $90, $00, $70, $00, $00, $00, $00, $0E, $00, $00, $06
    .byte $0A, $20, $0E, $00, $20, $00, $00, $00, $A2, $00, $04, $00, $00, $00, $00, $00, $00, $00
lvl_149: // Floor 150 (18 moves)
    .byte $00, $50, $00, $00, $05, $05, $5F, $00, $00, $00, $A0, $00, $00, $A2, $00, $10, $0A, $20
    .byte $00, $00, $01, $01, $00, $00, $00, $00, $00, $2E, $03, $20, $00, $00, $20, $00, $00, $00
    .byte $00, $A0, $00, $00, $A0, $00, $00, $0A, $0D, $00, $00, $00, $E0, $20, $00, $00, $00, $00
    .byte $70, $00, $81, $00, $00, $00, $00, $00, $06, $00, $00, $00, $10, $A2, $00, $20, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $80, $00, $00, $00, $40, $00, $00, $00, $0E, $04, $00, $00
lvl_150: // Floor 151 (18 moves)
    .byte $00, $00, $00, $00, $00, $50, $E0, $00, $00, $00, $00, $02, $00, $00, $00, $00, $00, $00
    .byte $70, $90, $00, $01, $08, $1E, $00, $00, $00, $70, $00, $20, $10, $00, $20, $80, $00, $06
    .byte $D0, $00, $00, $00, $00, $00, $00, $F0, $02, $01, $A0, $00, $00, $02, $A0, $00, $00, $A0
    .byte $00, $00, $01, $F0, $00, $00, $00, $00, $06, $00, $01, $00, $00, $F0, $00, $00, $00, $00
    .byte $00, $20, $01, $00, $00, $09, $01, $00, $20, $00, $00, $00, $00, $02, $09, $04, $40, $03
lvl_151: // Floor 152 (17 moves)
    .byte $00, $00, $00, $00, $00, $50, $00, $E0, $00, $20, $A0, $20, $E0, $00, $00, $00, $0A, $00
    .byte $00, $08, $00, $10, $20, $00, $00, $00, $00, $70, $00, $00, $00, $00, $0E, $00, $00, $06
    .byte $D0, $20, $00, $00, $00, $F1, $00, $1A, $02, $00, $00, $00, $00, $00, $00, $00, $02, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $80, $00, $00, $A0, $00, $00, $2A, $00
    .byte $00, $00, $0F, $80, $00, $11, $00, $00, $00, $00, $40, $00, $00, $00, $00, $00, $43, $00
lvl_152: // Floor 153 (19 moves)
    .byte $00, $05, $00, $50, $50, $0E, $00, $00, $00, $2A, $00, $20, $00, $00, $F0, $00, $00, $A2
    .byte $00, $01, $90, $00, $19, $00, $01, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $20
    .byte $00, $02, $00, $00, $A0, $00, $00, $00, $AD, $00, $03, $EE, $00, $00, $02, $00, $20, $00
    .byte $00, $F1, $10, $00, $99, $00, $09, $10, $00, $70, $00, $08, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $02, $00, $00, $00, $00, $00, $00, $00, $40, $00, $00, $44, $00, $00, $00
lvl_153: // Floor 154 (14 moves)
    .byte $0F, $00, $50, $00, $00, $00, $00, $00, $00, $2A, $00, $00, $02, $00, $0F, $00, $00, $A0
    .byte $70, $01, $10, $00, $11, $00, $01, $10, $20, $70, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $7A, $20, $00, $20, $A0, $00, $00, $00, $AD, $00, $00, $20, $00, $00, $00, $00, $00, $06
    .byte $00, $09, $10, $00, $11, $F0, $01, $10, $00, $00, $00, $00, $E8, $00, $00, $00, $00, $00
    .byte $2A, $00, $00, $0E, $00, $00, $02, $00, $A0, $30, $00, $40, $00, $00, $00, $00, $00, $00
lvl_154: // Floor 155 (14 moves)
    .byte $00, $00, $00, $0E, $00, $00, $05, $00, $20, $20, $00, $0B, $00, $00, $00, $00, $00, $A0
    .byte $70, $09, $10, $00, $11, $00, $01, $90, $00, $02, $00, $00, $00, $00, $E0, $80, $00, $03
    .byte $DA, $02, $00, $20, $00, $F0, $00, $02, $A0, $70, $00, $00, $00, $00, $00, $E0, $00, $00
    .byte $70, $01, $10, $00, $99, $00, $01, $10, $00, $00, $80, $00, $00, $00, $00, $00, $00, $06
    .byte $0A, $E0, $00, $00, $00, $80, $C0, $00, $A2, $00, $00, $00, $00, $40, $04, $00, $00, $00
lvl_155: // Floor 156 (15 moves)
    .byte $00, $00, $05, $00, $00, $50, $00, $00, $00, $00, $A0, $20, $00, $10, $00, $00, $10, $00
    .byte $70, $00, $00, $00, $00, $0E, $00, $00, $00, $00, $00, $00, $10, $00, $00, $00, $02, $00
    .byte $D0, $A2, $00, $00, $A0, $02, $00, $0A, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $00, $20, $F0, $00, $00, $00, $00, $00, $06, $00, $A0, $00, $02, $A0, $00, $00, $03, $02
    .byte $0F, $00, $00, $00, $10, $00, $00, $10, $00, $00, $00, $0E, $04, $00, $44, $00, $00, $00
lvl_156: // Floor 157 (18 moves)
    .byte $00, $00, $00, $00, $50, $00, $00, $00, $00, $02, $A8, $00, $0F, $A0, $00, $00, $0A, $00
    .byte $00, $00, $00, $00, $00, $00, $80, $00, $06, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $70, $A0, $00, $02, $A0, $10, $00, $0A, $0D, $00, $20, $00, $00, $00, $00, $00, $00, $00
    .byte $70, $00, $00, $01, $00, $00, $20, $00, $02, $30, $A0, $00, $00, $A1, $00, $00, $10, $00
    .byte $00, $0F, $00, $10, $80, $10, $0E, $E0, $00, $00, $00, $20, $00, $00, $00, $E0, $20, $00
lvl_157: // Floor 158 (16 moves)
    .byte $00, $00, $00, $55, $02, $00, $03, $00, $20, $00, $80, $00, $12, $A0, $00, $00, $1A, $00
    .byte $70, $00, $80, $00, $0E, $01, $00, $F0, $00, $70, $00, $00, $08, $00, $00, $00, $02, $00
    .byte $D0, $A0, $20, $00, $A0, $00, $00, $0A, $00, $00, $00, $00, $F0, $00, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $0E, $00, $00, $00, $00, $0E, $02, $00, $00, $A0, $20, $00, $0A, $06
    .byte $00, $00, $01, $00, $00, $08, $00, $00, $00, $00, $00, $04, $40, $00, $00, $00, $40, $00
lvl_158: // Floor 159 (16 moves)
    .byte $20, $00, $00, $00, $23, $00, $50, $00, $00, $01, $20, $00, $00, $00, $00, $0F, $00, $00
    .byte $70, $00, $00, $01, $00, $00, $00, $00, $00, $20, $A0, $21, $00, $00, $00, $00, $00, $00
    .byte $D0, $A0, $00, $0F, $20, $01, $80, $00, $00, $00, $00, $00, $00, $00, $01, $00, $00, $00
    .byte $00, $20, $00, $00, $00, $20, $00, $0E, $06, $70, $00, $0A, $00, $E0, $00, $00, $E0, $00
    .byte $00, $00, $00, $00, $A0, $00, $80, $10, $A0, $00, $00, $40, $00, $40, $00, $40, $00, $00
lvl_159: // Floor 160 (14 moves)
    .byte $00, $00, $00, $F0, $50, $00, $00, $00, $20, $0A, $00, $00, $20, $00, $00, $02, $00, $A0
    .byte $00, $01, $90, $00, $11, $00, $09, $98, $00, $30, $00, $00, $00, $02, $00, $20, $00, $00
    .byte $0A, $00, $00, $00, $A0, $00, $00, $00, $0D, $02, $00, $0F, $00, $00, $00, $00, $E0, $00
    .byte $00, $01, $10, $F0, $11, $00, $01, $10, $00, $70, $00, $08, $00, $00, $0F, $00, $00, $06
    .byte $02, $00, $00, $00, $00, $00, $00, $00, $00, $00, $04, $00, $00, $44, $00, $40, $00, $00
lvl_160: // Floor 161 (14 moves)
    .byte $D0, $B0, $20, $01, $CA, $20, $00, $00, $02, $00, $00, $00, $01, $00, $F0, $80, $10, $00
    .byte $70, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $10, $01, $02, $00, $00, $00, $00
    .byte $70, $10, $00, $01, $00, $00, $10, $00, $06, $70, $00, $01, $01, $E0, $F0, $00, $0E, $10
    .byte $00, $10, $00, $21, $03, $00, $00, $10, $06, $01, $00, $10, $01, $20, $00, $00, $00, $00
    .byte $00, $00, $00, $01, $00, $08, $80, $00, $10, $20, $02, $00, $01, $00, $00, $4E, $00, $00
lvl_161: // Floor 162 (17 moves)
    .byte $20, $30, $50, $00, $20, $00, $00, $05, $00, $00, $A0, $02, $00, $00, $00, $00, $00, $00
    .byte $0F, $00, $00, $08, $00, $E0, $00, $00, $00, $00, $00, $00, $00, $00, $00, $F0, $00, $06
    .byte $00, $A1, $00, $00, $A2, $00, $20, $0A, $0D, $00, $00, $E0, $E0, $00, $00, $00, $02, $06
    .byte $00, $20, $81, $00, $01, $10, $00, $00, $00, $70, $A0, $00, $E0, $A0, $00, $80, $0A, $06
    .byte $00, $00, $10, $00, $20, $00, $00, $10, $00, $00, $40, $40, $00, $00, $00, $00, $00, $00
lvl_162: // Floor 163 (16 moves)
    .byte $00, $05, $00, $55, $01, $03, $00, $00, $00, $00, $00, $80, $00, $01, $20, $00, $0F, $00
    .byte $70, $00, $10, $01, $01, $00, $81, $00, $00, $01, $08, $00, $00, $01, $0F, $00, $00, $00
    .byte $01, $00, $00, $00, $01, $00, $00, $80, $00, $00, $00, $00, $0E, $01, $01, $00, $00, $06
    .byte $70, $00, $11, $00, $01, $0E, $00, $00, $20, $00, $02, $00, $0F, $21, $00, $01, $00, $00
    .byte $00, $00, $80, $00, $01, $02, $E0, $00, $00, $D0, $20, $0B, $00, $01, $4C, $10, $20, $02
lvl_163: // Floor 164 (14 moves)
    .byte $00, $05, $00, $00, $00, $00, $00, $00, $00, $00, $A2, $00, $02, $A1, $00, $10, $0A, $02
    .byte $00, $00, $00, $E0, $E0, $00, $00, $08, $00, $00, $00, $00, $00, $00, $00, $0E, $00, $03
    .byte $D0, $00, $00, $00, $A0, $00, $00, $0A, $F0, $70, $00, $00, $00, $00, $00, $00, $00, $02
    .byte $70, $E0, $00, $00, $00, $00, $01, $00, $00, $7F, $A0, $02, $00, $A1, $00, $20, $0A, $00
    .byte $00, $00, $00, $00, $08, $00, $00, $02, $00, $00, $04, $00, $00, $04, $00, $00, $40, $02
lvl_164: // Floor 165 (14 moves)
    .byte $00, $20, $00, $00, $32, $90, $00, $50, $00, $01, $00, $00, $0A, $0A, $02, $00, $00, $00
    .byte $00, $0A, $00, $02, $00, $00, $01, $00, $00, $70, $00, $00, $00, $00, $00, $10, $90, $06
    .byte $D0, $00, $00, $20, $00, $10, $00, $00, $00, $00, $00, $00, $00, $21, $00, $00, $F0, $00
    .byte $00, $02, $E0, $0A, $F0, $00, $FF, $00, $06, $70, $00, $00, $00, $00, $0E, $00, $00, $00
    .byte $01, $80, $00, $00, $00, $00, $90, $01, $00, $00, $40, $00, $02, $09, $00, $40, $00, $00
lvl_165: // Floor 166 (17 moves)
    .byte $00, $00, $00, $00, $00, $0F, $05, $00, $20, $2A, $00, $0B, $00, $00, $00, $E0, $80, $00
    .byte $00, $F1, $10, $00, $11, $00, $01, $90, $06, $00, $00, $80, $00, $00, $00, $00, $00, $06
    .byte $7A, $30, $00, $02, $00, $00, $00, $02, $AD, $02, $00, $00, $00, $00, $F0, $00, $00, $00
    .byte $70, $01, $10, $00, $11, $00, $01, $90, $00, $00, $00, $00, $FF, $00, $00, $00, $00, $00
    .byte $2A, $00, $00, $00, $00, $00, $C2, $00, $00, $00, $40, $00, $00, $00, $00, $00, $00, $20
lvl_166: // Floor 167 (18 moves)
    .byte $00, $50, $00, $00, $00, $0E, $00, $00, $00, $0A, $02, $0B, $00, $0E, $00, $00, $00, $A2
    .byte $72, $01, $10, $00, $91, $00, $01, $10, $00, $70, $00, $0E, $00, $00, $00, $00, $00, $00
    .byte $DA, $00, $00, $20, $00, $00, $00, $00, $A2, $00, $00, $00, $E0, $00, $00, $00, $00, $00
    .byte $02, $01, $10, $00, $19, $00, $01, $10, $00, $70, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $2A, $00, $80, $00, $00, $00, $C0, $00, $A2, $00, $F0, $40, $00, $00, $00, $40, $00, $30
lvl_167: // Floor 168 (18 moves)
    .byte $00, $05, $00, $00, $00, $05, $00, $00, $00, $0E, $A0, $02, $00, $00, $0F, $10, $02, $00
    .byte $00, $00, $00, $00, $2E, $00, $00, $80, $06, $70, $00, $10, $10, $E0, $00, $00, $00, $00
    .byte $D0, $A0, $00, $00, $A0, $20, $00, $0A, $00, $70, $28, $00, $00, $00, $0F, $00, $02, $00
    .byte $00, $00, $00, $00, $00, $00, $10, $00, $06, $00, $A0, $00, $00, $A0, $00, $0E, $0A, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $02, $00, $00, $00, $00, $02, $30, $00, $04, $00, $00
lvl_168: // Floor 169 (18 moves)
    .byte $00, $00, $02, $01, $20, $00, $50, $00, $00, $00, $00, $00, $31, $0E, $00, $00, $01, $00
    .byte $00, $00, $0E, $01, $00, $00, $E1, $00, $06, $70, $F0, $00, $01, $00, $00, $00, $00, $06
    .byte $00, $00, $00, $01, $00, $00, $E0, $10, $06, $00, $00, $11, $21, $01, $00, $01, $80, $06
    .byte $00, $00, $00, $01, $00, $0F, $20, $00, $20, $20, $00, $01, $01, $00, $01, $00, $00, $00
    .byte $00, $01, $00, $01, $00, $01, $00, $00, $00, $D0, $02, $B0, $21, $CA, $04, $00, $00, $00
lvl_169: // Floor 170 (19 moves)
    .byte $00, $50, $05, $00, $00, $50, $00, $00, $00, $00, $A2, $00, $00, $A0, $00, $00, $00, $00
    .byte $70, $00, $00, $01, $00, $00, $20, $02, $00, $70, $00, $80, $00, $00, $20, $01, $00, $00
    .byte $00, $A2, $00, $10, $A0, $00, $01, $0A, $2D, $00, $E0, $00, $00, $00, $00, $00, $00, $00
    .byte $7E, $00, $00, $00, $00, $00, $00, $00, $00, $00, $A0, $E0, $00, $A0, $00, $00, $2A, $00
    .byte $00, $00, $0E, $0F, $00, $00, $00, $00, $00, $00, $23, $00, $00, $00, $00, $04, $00, $00
lvl_170: // Floor 171 (9 moves)
    .byte $00, $50, $00, $00, $0F, $50, $00, $50, $00, $09, $00, $00, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $10, $00, $02, $06, $00, $00, $00, $00, $00, $00, $00, $00, $10
    .byte $00, $00, $F0, $00, $00, $09, $02, $00, $0D, $71, $02, $00, $00, $20, $00, $A0, $F0, $10
    .byte $00, $10, $00, $00, $00, $A0, $90, $02, $06, $70, $00, $00, $0E, $00, $00, $00, $00, $00
    .byte $00, $00, $80, $00, $00, $80, $00, $0E, $00, $00, $30, $02, $00, $00, $20, $00, $00, $02
lvl_171: // Floor 172 (15 moves)
    .byte $30, $05, $50, $00, $00, $00, $05, $00, $00, $0A, $00, $02, $00, $00, $00, $F2, $00, $02
    .byte $00, $01, $10, $00, $91, $00, $09, $10, $00, $00, $00, $00, $02, $00, $00, $00, $00, $26
    .byte $0A, $00, $00, $0F, $A2, $0F, $20, $00, $AD, $70, $00, $00, $00, $00, $08, $E0, $00, $00
    .byte $00, $09, $10, $00, $11, $00, $01, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $26
    .byte $0A, $08, $00, $00, $00, $00, $00, $00, $A0, $00, $00, $00, $00, $00, $00, $00, $0E, $00
lvl_172: // Floor 173 (14 moves)
    .byte $00, $00, $00, $05, $50, $00, $00, $00, $00, $2A, $00, $0B, $00, $00, $20, $00, $0E, $00
    .byte $70, $01, $10, $00, $11, $08, $01, $10, $00, $03, $00, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $20, $00, $20, $00, $20, $00, $00, $AD, $00, $00, $0E, $00, $00, $00, $00, $00, $06
    .byte $00, $01, $10, $00, $11, $00, $09, $10, $00, $0F, $00, $00, $00, $80, $00, $E0, $00, $06
    .byte $2A, $00, $02, $00, $00, $00, $C2, $0E, $A0, $00, $04, $00, $00, $00, $00, $00, $00, $00
lvl_173: // Floor 174 (17 moves)
    .byte $00, $00, $30, $0F, $20, $1C, $10, $05, $00, $01, $00, $02, $F0, $0E, $12, $00, $10, $00
    .byte $02, $01, $00, $00, $08, $10, $00, $00, $00, $7F, $00, $00, $00, $00, $10, $01, $00, $06
    .byte $00, $00, $00, $00, $00, $10, $00, $01, $06, $02, $00, $00, $01, $00, $10, $10, $00, $00
    .byte $00, $00, $00, $10, $00, $10, $00, $00, $00, $00, $10, $00, $08, $00, $12, $00, $00, $00
    .byte $20, $00, $00, $01, $1F, $10, $F0, $00, $00, $DB, $00, $02, $00, $04, $10, $00, $04, $00
lvl_174: // Floor 175 (15 moves)
    .byte $32, $00, $00, $02, $00, $00, $20, $00, $00, $00, $00, $80, $00, $00, $00, $00, $0A, $20
    .byte $70, $00, $08, $00, $00, $00, $00, $00, $00, $00, $00, $01, $00, $10, $00, $F2, $00, $02
    .byte $00, $0F, $00, $08, $0F, $00, $10, $0A, $0D, $70, $00, $01, $00, $00, $00, $08, $00, $00
    .byte $00, $00, $08, $00, $F0, $00, $00, $F0, $00, $70, $A0, $00, $00, $A0, $10, $00, $1A, $02
    .byte $00, $00, $00, $00, $00, $01, $00, $02, $E0, $00, $00, $40, $40, $00, $00, $00, $00, $00
lvl_175: // Floor 176 (14 moves)
    .byte $00, $00, $00, $00, $05, $0F, $50, $00, $00, $00, $00, $00, $08, $00, $80, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $E0, $70, $90, $1E, $00, $00, $00, $00, $00, $16
    .byte $D0, $01, $0A, $00, $00, $00, $00, $08, $00, $70, $20, $10, $00, $00, $09, $00, $01, $10
    .byte $00, $10, $20, $02, $00, $20, $AE, $00, $06, $20, $00, $00, $00, $0F, $09, $90, $08, $00
    .byte $00, $A0, $09, $E0, $00, $00, $00, $00, $00, $00, $09, $20, $00, $02, $00, $30, $02, $00
lvl_176: // Floor 177 (15 moves)
    .byte $02, $00, $00, $05, $00, $50, $55, $00, $00, $0A, $00, $00, $FE, $00, $00, $00, $02, $A0
    .byte $00, $01, $10, $00, $91, $08, $01, $10, $00, $70, $00, $00, $00, $00, $00, $08, $00, $00
    .byte $0A, $00, $02, $00, $A2, $00, $00, $00, $0D, $00, $20, $00, $0F, $00, $00, $00, $20, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $10, $00, $00, $00, $0E, $0E, $00, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $00, $00, $0E, $00, $A0, $30, $00, $20, $00, $00, $00, $00, $00, $20
lvl_177: // Floor 178 (14 moves)
    .byte $00, $05, $00, $00, $00, $00, $00, $50, $00, $0A, $00, $80, $00, $00, $00, $00, $00, $20
    .byte $02, $01, $10, $00, $11, $F0, $01, $90, $00, $00, $00, $80, $00, $00, $00, $00, $00, $00
    .byte $DA, $20, $00, $00, $A2, $00, $00, $02, $A0, $00, $00, $00, $00, $00, $00, $00, $00, $06
    .byte $70, $01, $10, $00, $91, $00, $01, $10, $00, $0F, $00, $00, $00, $00, $00, $E0, $00, $36
    .byte $0A, $00, $00, $0F, $00, $20, $00, $0E, $02, $02, $04, $00, $E0, $00, $00, $00, $04, $00
lvl_178: // Floor 179 (14 moves)
    .byte $0F, $50, $25, $00, $01, $02, $00, $00, $02, $00, $00, $00, $E0, $01, $30, $01, $00, $00
    .byte $70, $80, $00, $00, $21, $00, $00, $00, $10, $00, $01, $01, $00, $01, $20, $10, $00, $00
    .byte $70, $00, $20, $00, $01, $00, $00, $10, $00, $00, $00, $F8, $01, $01, $00, $00, $01, $06
    .byte $00, $00, $00, $0F, $01, $01, $00, $00, $10, $70, $00, $20, $10, $01, $00, $80, $0E, $00
    .byte $00, $00, $00, $E0, $01, $00, $00, $00, $00, $D0, $00, $B2, $00, $01, $C1, $00, $40, $00
lvl_179: // Floor 180 (15 moves)
    .byte $D0, $00, $B0, $01, $02, $C1, $00, $00, $00, $00, $02, $00, $21, $00, $00, $F0, $00, $00
    .byte $70, $10, $10, $01, $20, $00, $00, $00, $06, $00, $0F, $00, $01, $00, $20, $00, $01, $00
    .byte $70, $01, $10, $21, $00, $00, $00, $00, $10, $00, $00, $00, $01, $00, $00, $00, $0F, $E6
    .byte $00, $00, $00, $31, $00, $10, $00, $00, $10, $00, $00, $00, $01, $00, $00, $0F, $00, $06
    .byte $00, $01, $10, $21, $81, $1E, $00, $00, $00, $00, $02, $00, $01, $00, $00, $00, $00, $00
lvl_180: // Floor 181 (16 moves)
    .byte $DB, $02, $00, $01, $F0, $00, $00, $50, $00, $02, $00, $E0, $21, $F0, $00, $01, $00, $00
    .byte $00, $00, $00, $01, $20, $E0, $00, $00, $00, $20, $00, $00, $01, $E0, $00, $00, $00, $06
    .byte $00, $00, $01, $01, $00, $00, $00, $00, $10, $01, $00, $00, $21, $00, $10, $00, $00, $06
    .byte $70, $08, $20, $01, $00, $E0, $00, $00, $06, $00, $01, $00, $01, $00, $01, $00, $00, $00
    .byte $00, $00, $10, $01, $00, $00, $00, $02, $00, $00, $00, $40, $01, $00, $03, $00, $0C, $10
lvl_181: // Floor 182 (19 moves)
    .byte $00, $00, $50, $05, $00, $55, $00, $E0, $00, $00, $00, $00, $00, $00, $10, $10, $00, $00
    .byte $00, $00, $00, $0A, $80, $00, $10, $10, $20, $70, $00, $00, $00, $01, $02, $00, $00, $00
    .byte $00, $00, $F0, $00, $08, $00, $00, $01, $0D, $00, $00, $00, $10, $01, $00, $00, $00, $A0
    .byte $70, $00, $00, $08, $F0, $20, $00, $E1, $02, $00, $00, $00, $00, $08, $00, $00, $00, $00
    .byte $30, $00, $00, $00, $20, $00, $0E, $2A, $A0, $00, $20, $00, $E0, $00, $20, $00, $00, $00
lvl_182: // Floor 183 (14 moves)
    .byte $00, $55, $00, $20, $0E, $00, $55, $05, $00, $00, $E0, $0E, $00, $00, $00, $00, $10, $00
    .byte $70, $00, $80, $00, $00, $00, $00, $01, $00, $00, $00, $00, $00, $00, $00, $00, $10, $00
    .byte $D2, $00, $20, $00, $A1, $00, $00, $80, $00, $0A, $00, $00, $00, $21, $00, $00, $00, $06
    .byte $20, $0E, $00, $00, $00, $00, $20, $3F, $00, $00, $00, $00, $A0, $AA, $00, $81, $00, $00
    .byte $00, $10, $00, $00, $02, $00, $01, $00, $00, $0E, $00, $00, $20, $00, $00, $00, $04, $00
lvl_183: // Floor 184 (17 moves)
    .byte $02, $00, $E0, $00, $0E, $00, $50, $00, $20, $00, $00, $00, $00, $80, $00, $00, $00, $A0
    .byte $00, $01, $10, $08, $19, $00, $01, $10, $00, $70, $00, $00, $00, $20, $00, $00, $00, $00
    .byte $3A, $00, $02, $0F, $A0, $02, $00, $00, $0D, $70, $00, $00, $F0, $00, $F0, $00, $00, $26
    .byte $70, $01, $10, $80, $11, $00, $09, $10, $06, $00, $0E, $00, $00, $00, $00, $00, $00, $00
    .byte $0A, $00, $00, $00, $00, $00, $02, $00, $A0, $02, $00, $00, $00, $00, $00, $40, $04, $00
lvl_184: // Floor 185 (16 moves)
    .byte $D0, $0B, $00, $05, $00, $10, $20, $02, $00, $00, $00, $00, $00, $F0, $10, $00, $00, $00
    .byte $00, $02, $10, $00, $08, $10, $00, $00, $00, $00, $0E, $00, $00, $00, $10, $00, $10, $06
    .byte $00, $00, $00, $00, $80, $10, $00, $10, $06, $20, $01, $00, $00, $10, $10, $01, $2F, $00
    .byte $00, $00, $00, $00, $00, $10, $10, $3F, $06, $00, $01, $00, $10, $00, $12, $00, $01, $00
    .byte $20, $00, $00, $00, $00, $10, $00, $20, $00, $00, $00, $40, $00, $0F, $1C, $A0, $0E, $00
lvl_185: // Floor 186 (21 moves)
    .byte $00, $00, $00, $50, $20, $50, $00, $20, $03, $00, $00, $00, $00, $A0, $00, $00, $00, $02
    .byte $00, $20, $00, $00, $00, $00, $0F, $00, $00, $00, $00, $00, $01, $00, $00, $00, $00, $00
    .byte $D0, $A0, $02, $00, $A0, $F2, $01, $0A, $00, $00, $00, $00, $00, $01, $00, $0F, $10, $06
    .byte $70, $00, $1F, $00, $00, $00, $80, $00, $00, $70, $A0, $00, $08, $A0, $00, $00, $0A, $06
    .byte $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $04, $00, $00, $20, $0E, $00, $02, $00
lvl_186: // Floor 187 (14 moves)
    .byte $00, $50, $00, $0E, $51, $00, $50, $00, $00, $01, $00, $00, $00, $01, $20, $00, $01, $00
    .byte $70, $E0, $00, $00, $01, $00, $10, $00, $00, $71, $18, $00, $00, $01, $00, $00, $00, $00
    .byte $00, $00, $0F, $00, $01, $38, $00, $18, $10, $00, $18, $00, $00, $01, $0E, $20, $00, $06
    .byte $00, $00, $00, $00, $01, $21, $00, $00, $06, $00, $00, $11, $00, $01, $00, $00, $00, $10
    .byte $00, $12, $00, $00, $01, $F0, $00, $00, $00, $D2, $00, $B2, $00, $01, $20, $02, $C1, $00
lvl_187: // Floor 188 (14 moves)
    .byte $00, $25, $00, $00, $50, $00, $00, $50, $00, $00, $00, $00, $20, $A0, $00, $02, $0A, $00
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $E0, $00, $01, $00, $00, $06
    .byte $00, $A0, $02, $00, $A2, $00, $00, $00, $0D, $00, $00, $00, $F0, $01, $00, $00, $00, $00
    .byte $00, $00, $00, $00, $80, $00, $00, $00, $00, $00, $A0, $00, $00, $A0, $00, $02, $0A, $02
    .byte $0E, $00, $00, $E0, $01, $00, $00, $00, $00, $00, $30, $00, $40, $0E, $E0, $40, $04, $00
lvl_188: // Floor 189 (6 moves)
    .byte $02, $00, $00, $02, $00, $20, $E3, $20, $02, $00, $A0, $00, $00, $00, $00, $81, $A0, $00
    .byte $00, $00, $00, $20, $0F, $01, $00, $E0, $06, $70, $00, $00, $00, $00, $00, $10, $00, $06
    .byte $D0, $00, $00, $00, $00, $01, $01, $00, $06, $00, $01, $00, $00, $E0, $90, $00, $01, $06
    .byte $20, $00, $00, $00, $00, $00, $00, $00, $10, $00, $00, $09, $00, $00, $0E, $00, $00, $00
    .byte $00, $00, $00, $20, $00, $09, $00, $00, $00, $00, $00, $00, $09, $40, $40, $00, $00, $00
lvl_189: // Floor 190 (17 moves)
    .byte $03, $00, $00, $F0, $E5, $00, $00, $00, $00, $0A, $00, $00, $20, $00, $00, $20, $02, $00
    .byte $00, $01, $10, $00, $11, $00, $01, $90, $00, $00, $0E, $00, $02, $00, $00, $00, $00, $06
    .byte $7A, $00, $00, $00, $A0, $02, $00, $00, $AD, $70, $00, $E0, $00, $00, $00, $00, $80, $00
    .byte $72, $01, $10, $00, $11, $F0, $01, $10, $06, $00, $00, $00, $00, $00, $00, $80, $00, $00
    .byte $0A, $20, $00, $00, $00, $00, $E0, $00, $A0, $00, $04, $00, $00, $00, $00, $00, $00, $20
lvl_190: // Floor 191 (14 moves)
    .byte $D0, $00, $20, $0B, $10, $02, $CA, $00, $00, $00, $00, $00, $02, $10, $00, $00, $00, $02
    .byte $01, $00, $00, $00, $10, $E0, $00, $20, $00, $00, $00, $00, $00, $12, $80, $01, $00, $06
    .byte $71, $00, $01, $00, $10, $10, $01, $00, $00, $70, $0F, $08, $00, $1E, $00, $00, $01, $00
    .byte $0F, $00, $11, $00, $10, $00, $00, $01, $00, $00, $00, $10, $00, $10, $00, $00, $00, $00
    .byte $00, $00, $0E, $02, $10, $00, $20, $00, $00, $00, $40, $00, $00, $13, $00, $04, $04, $00
lvl_191: // Floor 192 (15 moves)
    .byte $D2, $00, $B2, $00, $01, $00, $C1, $55, $00, $00, $00, $00, $00, $01, $00, $20, $00, $00
    .byte $00, $00, $00, $00, $01, $01, $00, $00, $10, $00, $20, $01, $00, $21, $0F, $00, $00, $00
    .byte $00, $00, $10, $00, $01, $20, $01, $00, $00, $70, $00, $00, $00, $01, $00, $21, $00, $00
    .byte $00, $00, $00, $00, $01, $E0, $00, $00, $E0, $71, $00, $01, $00, $31, $F0, $00, $00, $E6
    .byte $00, $00, $10, $00, $01, $00, $18, $08, $00, $20, $00, $00, $00, $01, $40, $40, $00, $E0
lvl_192: // Floor 193 (16 moves)
    .byte $00, $50, $05, $00, $10, $02, $0C, $A3, $02, $00, $F1, $01, $00, $10, $00, $12, $00, $00
    .byte $70, $E0, $00, $10, $10, $00, $00, $00, $E6, $70, $00, $00, $00, $12, $00, $00, $00, $00
    .byte $00, $00, $0E, $10, $10, $00, $00, $00, $00, $01, $00, $00, $E0, $10, $00, $00, $20, $E0
    .byte $00, $00, $80, $00, $10, $01, $00, $01, $00, $70, $00, $00, $00, $10, $00, $20, $11, $00
    .byte $01, $00, $00, $00, $10, $00, $00, $01, $00, $D0, $20, $00, $0B, $10, $02, $00, $00, $00
lvl_193: // Floor 194 (16 moves)
    .byte $00, $00, $00, $00, $20, $00, $00, $00, $00, $00, $0F, $02, $00, $A0, $00, $02, $EA, $20
    .byte $70, $00, $00, $00, $00, $00, $00, $00, $06, $00, $00, $00, $10, $20, $00, $00, $E0, $00
    .byte $00, $01, $01, $00, $A0, $10, $00, $2A, $0D, $70, $00, $01, $00, $00, $00, $00, $00, $00
    .byte $00, $0E, $00, $00, $20, $00, $00, $00, $06, $02, $00, $0E, $00, $A0, $00, $00, $08, $00
    .byte $00, $00, $0E, $00, $00, $01, $00, $00, $00, $00, $40, $00, $00, $30, $40, $00, $00, $00
lvl_194: // Floor 195 (10 moves)
    .byte $00, $00, $00, $00, $90, $00, $02, $00, $20, $0F, $00, $09, $80, $00, $00, $01, $00, $00
    .byte $00, $00, $10, $80, $00, $F0, $01, $00, $00, $70, $00, $08, $09, $0A, $0A, $00, $00, $00
    .byte $00, $00, $00, $00, $00, $01, $02, $00, $2D, $00, $00, $00, $18, $00, $00, $00, $00, $00
    .byte $70, $00, $00, $00, $03, $F2, $E0, $20, $02, $0A, $00, $01, $00, $1A, $00, $00, $00, $06
    .byte $00, $00, $00, $00, $00, $00, $01, $00, $00, $00, $40, $09, $49, $04, $4E, $20, $0E, $00
lvl_195: // Floor 196 (14 moves)
    .byte $00, $00, $00, $00, $50, $00, $00, $00, $00, $00, $00, $00, $20, $00, $00, $02, $00, $A2
    .byte $70, $01, $10, $00, $91, $00, $09, $1F, $06, $70, $00, $0E, $00, $00, $00, $00, $00, $00
    .byte $D0, $00, $02, $00, $A0, $00, $20, $00, $A0, $02, $00, $00, $00, $00, $00, $00, $02, $00
    .byte $70, $01, $10, $F0, $11, $00, $01, $10, $00, $70, $E0, $00, $00, $00, $00, $00, $00, $02
    .byte $00, $08, $00, $00, $00, $88, $00, $E0, $A0, $00, $00, $00, $00, $00, $04, $00, $00, $30
lvl_196: // Floor 197 (18 moves)
    .byte $02, $00, $00, $00, $05, $00, $00, $00, $20, $0A, $E0, $2B, $00, $08, $00, $00, $00, $A0
    .byte $70, $01, $10, $00, $11, $00, $89, $10, $00, $00, $00, $00, $00, $00, $00, $00, $00, $30
    .byte $DA, $20, $00, $00, $00, $00, $00, $20, $A6, $00, $00, $80, $00, $00, $00, $00, $00, $06
    .byte $70, $01, $10, $00, $11, $00, $09, $10, $26, $70, $F0, $00, $00, $00, $F0, $00, $00, $00
    .byte $2A, $00, $00, $00, $00, $00, $C0, $E0, $A0, $00, $40, $00, $00, $00, $E0, $00, $00, $20
lvl_197: // Floor 198 (17 moves)
    .byte $00, $00, $00, $00, $00, $10, $02, $00, $00, $01, $00, $00, $00, $00, $12, $01, $F0, $10
    .byte $70, $00, $00, $00, $00, $10, $01, $00, $00, $7E, $00, $00, $00, $00, $10, $00, $30, $02
    .byte $00, $00, $00, $E0, $00, $10, $02, $00, $00, $70, $00, $01, $00, $80, $12, $00, $00, $00
    .byte $00, $0E, $00, $08, $F0, $10, $00, $10, $06, $70, $00, $00, $80, $00, $10, $10, $00, $02
    .byte $00, $10, $01, $00, $F0, $12, $00, $21, $00, $D0, $B0, $00, $04, $00, $1C, $A0, $00, $00
lvl_198: // Floor 199 (14 moves)
    .byte $30, $50, $00, $00, $00, $00, $50, $00, $00, $20, $A0, $0E, $00, $A2, $00, $02, $0A, $00
    .byte $00, $01, $00, $10, $00, $00, $00, $02, $00, $00, $E0, $08, $00, $00, $00, $00, $00, $06
    .byte $70, $00, $10, $10, $A0, $0F, $00, $2A, $0D, $00, $28, $00, $08, $00, $00, $00, $E0, $00
    .byte $00, $00, $00, $01, $00, $00, $0E, $00, $00, $00, $A0, $08, $00, $A0, $00, $00, $2A, $06
    .byte $00, $28, $00, $00, $10, $10, $01, $00, $00, $00, $00, $00, $00, $04, $00, $00, $00, $00
lvl_199: // Floor 200 (15 moves)
    .byte $00, $00, $90, $00, $00, $00, $00, $02, $30, $20, $02, $00, $00, $80, $E0, $00, $00, $00
    .byte $00, $90, $10, $00, $00, $00, $92, $00, $96, $01, $00, $00, $00, $00, $10, $00, $00, $06
    .byte $D2, $0A, $00, $A8, $01, $00, $00, $00, $00, $00, $00, $00, $00, $00, $00, $02, $00, $06
    .byte $00, $02, $00, $00, $0A, $E0, $00, $80, $00, $00, $00, $00, $00, $F0, $00, $FA, $00, $06
    .byte $00, $00, $00, $10, $00, $10, $00, $02, $00, $00, $00, $00, $00, $04, $E0, $00, $00, $90

// ============================================================================
// 6502 Hardware Vectors ($FFFA-$FFFF)
// ============================================================================
* = $FFFA "6502 Hardware Vectors"
    .word nmi_handler           // $FFFA: NMI
    .word reset_entry           // $FFFC: RESET (self-boot!)
    .word irq_handler           // $FFFE: IRQ/BRK
