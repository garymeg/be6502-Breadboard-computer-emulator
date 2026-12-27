// ============================================================================
// PRISM LAB — Laser & Mirror Optical Puzzle Game (65C02 RAM Edition)
// ============================================================================
// Target:     be6502 (W65C02S + VIC 40x25 $4000-$4FFF + 6581 SID + ACIA + LCD)
// Assembler:  KickAssembler v5.25 (.cpu _65c02)
// Origin:     $0300 (User RAM — returns cleanly to Action Replay Monitor on Q)
//
// Features:
//   - 50 exact-solver-verified optical puzzles across 5 progressive Chapters:
//       Ch 1 (01-10): OPTICS BAY   — Mirrors, bulkheads & reflection chains
//       Ch 2 (11-20): HAZARD CORE  — Overload Mines & locked Fixed Mirrors
//       Ch 3 (21-30): PRISM ARRAY  — Half-silvered Beam Splitters (multi-beam)
//       Ch 4 (31-40): WARP NEXUS   — Quantum Portals & Dual Laser Emitters
//       Ch 5 (41-50): MASTER LAB   — All optical devices combined!
//   - Full 16x10 optical lab grid rendered in crisp 16x16 custom VIC tiles
//   - Real-time loop-safe multi-beam raytracer with crossing (+), splitter,
//     portal warp, pass-through crystal targets & overload detection
//   - Hardware Sprite 0 animated 16x16 targeting reticle
//   - 6581 SID sound effects (optic click, rising target chimes, overload buzz,
//     level-clear fanfare) + live HD44780 16x2 LCD & VIA LED indicators
//   - Cleanly saves & restores Zero Page ($20-$4F), VIC palette/charset, and
//     SID registers on Q exit back to the Action Replay Monitor
//
// Controls:
//   Title:  LEFT/RIGHT (A/D) = Pick Start Level, SPACE/ENTER = Play, Q = Quit
//   Game:   ARROWS / WASD = Move Reticle, TAB = Jump to Next Mirror/Splitter
//           SPACE / ENTER = Rotate Mirror/Splitter (/ <-> \)
//           R = Reset Level, [ / ] = Prev/Next Level, M = Toggle SID SFX
//           ESC = Title Screen, Q = Quit to Monitor
//
// Build:
//   java -jar KickAss.jar prism_lab.asm -odir .
// Run in Monitor:
//   Paste prism_lab_monitor.txt into terminal, or run: G 0300
// ============================================================================

.cpu _65c02
.encoding "ascii"

#import "../asm/be6502_kernal.asm"

.file [name="prism_lab.bin", type="bin", segments="CODE"]
.segmentdef CODE [start=$0300]
.segment CODE

// ----------------------------------------------------------------------------
// Constants & Tile IDs
// ----------------------------------------------------------------------------
.const GRID_W      = 16
.const GRID_H      = 10
.const GRID_CELLS  = 160
.const NUM_LEVELS  = 50
.const VIC_MODE_40 = $01        // Enable 40x25, cursor & serial mirror OFF

// Game States
.const ST_TITLE    = 0
.const ST_PLAY     = 1
.const ST_SOLVED   = 2
.const ST_VICTORY  = 3

// Directions (N=0, E=1, S=2, W=3)
.const DIR_N       = 0
.const DIR_E       = 1
.const DIR_S       = 2
.const DIR_W       = 3

// Tile IDs (0..15)
.const T_EMPTY     = 0
.const T_WALL      = 1
.const T_EMIT_N    = 2
.const T_EMIT_E    = 3
.const T_EMIT_S    = 4
.const T_EMIT_W    = 5
.const T_MIR_F     = 6          // '/' rotatable (EOR 1 -> T_MIR_B)
.const T_MIR_B     = 7          // '\' rotatable (EOR 1 -> T_MIR_F)
.const T_FIX_F     = 8          // '/' fixed bolted mirror
.const T_FIX_B     = 9          // '\' fixed bolted mirror
.const T_SPL_F     = 10         // '/' rotatable beam splitter (EOR 1 -> T_SPL_B)
.const T_SPL_B     = 11         // '\' rotatable beam splitter (EOR 1 -> T_SPL_F)
.const T_TARGET    = 12         // Pass-through target core (all must be lit)
.const T_MINE      = 13         // Overload hazard mine (must NOT be hit)
.const T_PORT_A    = 14         // Quantum warp portal pair A
.const T_PORT_B    = 15         // Quantum warp portal pair B

// Custom Charset Glyph Indices ($80-$CB -> uploaded to VIC_CHARRAM $4C00)
.const G_FLOOR     = $80        // Subtle 1px alignment grid dot
.const G_BEAM_HT   = $81        // Horizontal laser beam top half
.const G_BEAM_HB   = $82        // Horizontal laser beam bottom half
.const G_BEAM_VL   = $83        // Vertical laser beam left half
.const G_BEAM_VR   = $84        // Vertical laser beam right half
.const G_BEAM_X0   = $85        // Crossing laser beam (+), 4 quadrants
.const G_WALL0     = $89        // Lab bulkhead wall (4 quadrants)
.const G_EMIT_N0   = $8D        // Emitter pointing N (4 quadrants)
.const G_EMIT_E0   = $91        // Emitter pointing E (4 quadrants)
.const G_EMIT_S0   = $95        // Emitter pointing S (4 quadrants)
.const G_EMIT_W0   = $99        // Emitter pointing W (4 quadrants)
.const G_MIRF0     = $9D        // Rotatable Mirror '/' (4 quadrants)
.const G_MIRB0     = $A1        // Rotatable Mirror '\' (4 quadrants)
.const G_FIXF0     = $A5        // Fixed Mirror '/' (4 quadrants)
.const G_FIXB0     = $A9        // Fixed Mirror '\' (4 quadrants)
.const G_SPLF0     = $AD        // Beam Splitter '/' (4 quadrants)
.const G_SPLB0     = $B1        // Beam Splitter '\' (4 quadrants)
.const G_TGT0      = $B5        // Target Core unlit (4 quadrants)
.const G_TGTL0     = $B9        // Target Core LIT (4 quadrants)
.const G_MINE0     = $BD        // Overload Mine (4 quadrants)
.const G_PORT0     = $C1        // Quantum Warp Portal (4 quadrants)
.const G_RETICLE   = $C5        // Sprite 0: 16x16 corner-bracket reticle (2x)
.const G_BOX_H     = $C6        // Double horizontal bezel (═)
.const G_BOX_V     = $C7        // Double vertical bezel (║)
.const G_BOX_TL    = $C8        // Double top-left (╔)
.const G_BOX_TR    = $C9        // Double top-right (╗)
.const G_BOX_BL    = $CA        // Double bottom-left (╚)
.const G_BOX_BR    = $CB        // Double bottom-right (╝)

// ----------------------------------------------------------------------------
// Zero-Page Variables ($20-$4F — 48 bytes saved & restored on exit)
// ----------------------------------------------------------------------------
.label ZP_PTR_L    = $20
.label ZP_PTR_H    = $21
.label ZP_PTR2_L   = $22
.label ZP_PTR2_H   = $23
.label ZP_SCR_L    = $24
.label ZP_SCR_H    = $25
.label ZP_COL_L    = $26
.label ZP_COL_H    = $27

.label ZP_STATE    = $28        // ST_TITLE..ST_VICTORY
.label ZP_LEVEL    = $29        // Active level (0..49)
.label ZP_CUR_X    = $2A        // Reticle grid X (0..15)
.label ZP_CUR_Y    = $2B        // Reticle grid Y (0..9)
.label ZP_MOVES    = $2C        // Moves made on current level
.label ZP_PAR      = $2D        // Exact par moves for current level
.label ZP_TGT_TOT  = $2E        // Total targets on current level
.label ZP_TGT_LIT  = $2F        // Lit targets on current level
.label ZP_PREV_LIT = $30        // Previous lit count (for chime detection)
.label ZP_OVERLOAD = $31        // 1 if any Overload Mine is hit

.label ZP_PORT_A0  = $32        // Cell index of Portal A #1 ($FF if none)
.label ZP_PORT_A1  = $33        // Cell index of Portal A #2
.label ZP_PORT_B0  = $34        // Cell index of Portal B #1
.label ZP_PORT_B1  = $35        // Cell index of Portal B #2

.label ZP_Q_HEAD   = $36        // Raytrace queue head (0..63)
.label ZP_Q_TAIL   = $37        // Raytrace queue tail (0..63)
.label ZP_RAY_IDX  = $38        // Current ray cell index
.label ZP_RAY_DIR  = $39        // Current ray direction (0..3)

.label ZP_TICK     = $3A        // 60 Hz animation frame counter
.label ZP_LAST_FR  = $3B        // Last observed VIC_FRAME
.label ZP_ATTR     = $3C        // Current VIC color attribute
.label ZP_ROW      = $3D        // Scratch row
.label ZP_COL      = $3E        // Scratch col
.label ZP_TMP0     = $3F        // Scratch 0
.label ZP_TMP1     = $40        // Scratch 1
.label ZP_TMP2     = $41        // Scratch 2
.label ZP_TMP3     = $42        // Scratch 3

.label ZP_SFX_ON   = $43        // 1 = SID SFX ON, 0 = muted
.label ZP_SFX_TMR  = $44        // Active SFX gate countdown
.label ZP_SFX_STEP = $45        // Multi-note fanfare step counter
.label ZP_TITLE_LV = $46        // Selected start level on Title (0..49)
.label ZP_PULSE    = $47        // Beam shimmer phase (0 or 1)
.label ZP_NEED_BEAM= $48        // 1 if beam pulse color refresh needed

// ============================================================================
// Entry Point ($0300)
// ============================================================================
* = USER_RAM "Prism Lab"

main:
    // Save Zero Page $20-$4F cleanly
    ldx #$2F
!sv_zp:
    lda $20,x
    sta sav_zp,x
    dex
    bpl !sv_zp-

    // Save VIC registers & 48-byte RGB palette
    lda VIC_CTRL;   sta sav_ctrl
    lda VIC_BORDER; sta sav_border
    lda VIC_BGCOL;  sta sav_bg
    lda VIC_FGCOL;  sta sav_fg
    ldx #47
!sv_pal:
    lda VIC_PALETTE,x
    sta sav_palette,x
    dex
    bpl !sv_pal-

    // Print startup banner on serial terminal before disabling VIC mirror
    ldx #<str_ser_boot
    ldy #>str_ser_boot
    jsr ser_putstr

    // Initialize VIC 40x25 graphics mode + vivid neon optical palette
    jsr hide_all_sprites
    lda #COL_DKGREY
    sta VIC_BORDER
    lda #COL_BLACK
    sta VIC_BGCOL
    lda #COL_WHITE
    sta VIC_FGCOL
    lda #VIC_MODE_40
    sta VIC_CTRL

    ldx #47
!ld_pal:
    lda prism_palette,x
    sta VIC_PALETTE,x
    dex
    bpl !ld_pal-

    jsr load_custom_charset
    jsr sid_init
    jsr lcd_init

    // Clear per-level completion badges
    ldx #(NUM_LEVELS - 1)
!clr_done:
    stz lvl_done,x
    dex
    bpl !clr_done-

    lda #$01
    sta ZP_SFX_ON
    stz ZP_SFX_TMR
    stz ZP_SFX_STEP
    stz ZP_TITLE_LV
    stz ZP_LEVEL
    stz ZP_TICK
    lda VIC_FRAME
    sta ZP_LAST_FR

    jsr enter_title

// ============================================================================
// Main 60 Hz Game Loop
// ============================================================================
main_loop:
    jsr wait_vsync
    inc ZP_TICK
    jsr sfx_tick

    lda ZP_STATE
    beq !st_title+
    cmp #ST_PLAY
    beq !st_play+
    cmp #ST_SOLVED
    beq !st_solved+
    jsr update_victory
    bra main_loop
!st_title:
    jsr update_title
    bra main_loop
!st_play:
    jsr update_play
    bra main_loop
!st_solved:
    jsr update_solved
    bra main_loop

// ============================================================================
// Clean Exit Back to Action Replay Monitor
// ============================================================================
do_quit:
    jsr sid_silence
    jsr hide_all_sprites
    stz VIA_ORB

    // Restore original VIC palette & upper-128 ROM charset
    ldx #47
!rs_pal:
    lda sav_palette,x
    sta VIC_PALETTE,x
    dex
    bpl !rs_pal-

    lda #VIC_CMD_ROM_HI
    sta VIC_CMD
    lda sav_border; sta VIC_BORDER
    lda sav_bg;     sta VIC_BGCOL
    lda sav_fg;     sta VIC_FGCOL
    lda sav_ctrl;   sta VIC_CTRL
    lda #VIC_CMD_CLS
    sta VIC_CMD

    // Restore Zero Page $20-$4F
    ldx #$2F
!rs_zp:
    lda sav_zp,x
    sta $20,x
    dex
    bpl !rs_zp-

    ldx #<str_ser_bye
    ldy #>str_ser_bye
    jsr ser_putstr
    rts

// ============================================================================
// Title Screen (ST_TITLE)
// ============================================================================
enter_title:
    lda #ST_TITLE
    sta ZP_STATE
    lda #COL_BLUE
    sta VIC_BORDER
    lda #VIC_CMD_CLS
    sta VIC_CMD
    jsr hide_all_sprites
    stz VIA_ORB

    // Draw outer double-line lab bezel (rows 0..24, cols 1..38)
    jsr draw_title_frame

    // Decorative laser emitters flanking title (cols 2..3 and 36..37)
    lda #2;  sta ZP_COL; lda #2; sta ZP_ROW; lda #T_EMIT_E; jsr draw_tile_at_rc
    lda #36; sta ZP_COL; lda #2; sta ZP_ROW; lda #T_EMIT_W; jsr draw_tile_at_rc

    // Big crisp "PRISM LAB" title banner (rows 2..4, col 5..34)
    lda #2; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_t_bn1; ldy #>str_t_bn1; lda #5; jsr draw_str_at

    lda #3; jsr set_row_ptrs
    lda #COL_LTBLUE; sta ZP_ATTR
    ldx #<str_t_bn2; ldy #>str_t_bn2; lda #5; jsr draw_str_at

    lda #4; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_t_bn3; ldy #>str_t_bn3; lda #5; jsr draw_str_at

    // Subtitle
    lda #6; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_t_sub; ldy #>str_t_sub; lda #6; jsr draw_str_at

    // Optical Device Visual Legend (rows 8..13) using real 16x16 tiles!
    // Row 8-9: Mirror + Splitter
    lda #4;  sta ZP_COL; lda #8; sta ZP_ROW; lda #T_MIR_F; jsr draw_tile_at_rc
    lda #8;  jsr set_row_ptrs; lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_lg_mir; ldy #>str_lg_mir; lda #7; jsr draw_str_at
    lda #9;  jsr set_row_ptrs; lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_lg_mir2; ldy #>str_lg_mir2; lda #7; jsr draw_str_at

    lda #21; sta ZP_COL; lda #8; sta ZP_ROW; lda #T_SPL_F; jsr draw_tile_at_rc
    lda #8;  jsr set_row_ptrs; lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_lg_spl; ldy #>str_lg_spl; lda #24; jsr draw_str_at
    lda #9;  jsr set_row_ptrs; lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_lg_spl2; ldy #>str_lg_spl2; lda #24; jsr draw_str_at

    // Row 11-12: Target + Mine + Portal
    lda #4;  sta ZP_COL; lda #11; sta ZP_ROW; lda #T_TARGET; jsr draw_tile_at_rc
    lda #11; jsr set_row_ptrs; lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_lg_tgt; ldy #>str_lg_tgt; lda #7; jsr draw_str_at
    lda #12; jsr set_row_ptrs; lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_lg_tgt2; ldy #>str_lg_tgt2; lda #7; jsr draw_str_at

    lda #21; sta ZP_COL; lda #11; sta ZP_ROW; lda #T_MINE; jsr draw_tile_at_rc
    lda #11; jsr set_row_ptrs; lda #COL_ORANGE; sta ZP_ATTR
    ldx #<str_lg_min; ldy #>str_lg_min; lda #24; jsr draw_str_at
    lda #12; jsr set_row_ptrs; lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_lg_min2; ldy #>str_lg_min2; lda #24; jsr draw_str_at

    // Row 14: Portal hint
    lda #14; jsr set_row_ptrs
    lda #COL_LTBLUE; sta ZP_ATTR
    ldx #<str_lg_prt; ldy #>str_lg_prt; lda #5; jsr draw_str_at

    // Interactive Level Selector (rows 16..17)
    jsr draw_title_lvl_sel

    // Start prompt & controls
    lda #19; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_t_start; ldy #>str_t_start; lda #9; jsr draw_str_at

    lda #21; jsr set_row_ptrs
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_t_ctl1; ldy #>str_t_ctl1; lda #4; jsr draw_str_at

    lda #22; jsr set_row_ptrs
    lda #COL_MDGREY; sta ZP_ATTR
    ldx #<str_t_ctl2; ldy #>str_t_ctl2; lda #4; jsr draw_str_at

    // LCD Title
    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    ldx #<str_lcd_t0; ldy #>str_lcd_t0; jsr lcd_putstr
    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_t1; ldy #>str_lcd_t1; jsr lcd_putstr
    rts

draw_title_frame:
    lda #COL_LTBLUE; sta ZP_ATTR
    // Top row (0) & bottom row (24)
    lda #0; jsr set_row_ptrs
    ldy #1; lda #G_BOX_TL; jsr plot_y
    ldy #2
!dtf_t:
    lda #G_BOX_H; jsr plot_y
    iny; cpy #38; bcc !dtf_t-
    lda #G_BOX_TR; jsr plot_y

    lda #24; jsr set_row_ptrs
    ldy #1; lda #G_BOX_BL; jsr plot_y
    ldy #2
!dtf_b:
    lda #G_BOX_H; jsr plot_y
    iny; cpy #38; bcc !dtf_b-
    lda #G_BOX_BR; jsr plot_y

    // Sides (rows 1..23)
    lda #1; sta ZP_ROW
!dtf_s:
    lda ZP_ROW; jsr set_row_ptrs
    ldy #1;  lda #G_BOX_V; jsr plot_y
    ldy #38; lda #G_BOX_V; jsr plot_y
    inc ZP_ROW
    lda ZP_ROW; cmp #24; bcc !dtf_s-
    rts

draw_title_lvl_sel:
    lda #16; jsr set_row_ptrs
    lda #COL_BLACK; sta ZP_ATTR
    ldy #3; lda #' '
!cl16:
    jsr plot_y; iny; cpy #37; bcc !cl16-

    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_t_sel; ldy #>str_t_sel; lda #8; jsr draw_str_at
    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_TITLE_LV
    inc
    ldy #23
    jsr print_dec2

    // Show completion badge if already solved
    ldx ZP_TITLE_LV
    lda lvl_done,x
    beq !no_bdg+
    cmp #$02
    beq !par_bdg+
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_bdg_ok; ldy #>str_bdg_ok; lda #31; jsr draw_str_at
    bra !no_bdg+
!par_bdg:
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_bdg_par; ldy #>str_bdg_par; lda #31; jsr draw_str_at
!no_bdg:

    // Chapter name on row 17
    lda #17; jsr set_row_ptrs
    lda #COL_BLACK; sta ZP_ATTR
    ldy #3; lda #' '
!cl17:
    jsr plot_y; iny; cpy #37; bcc !cl17-

    lda ZP_TITLE_LV
    jsr calc_chapter            // X = 0..4
    lda chap_col_tbl,x
    sta ZP_ATTR
    lda chap_name_lo,x
    pha
    lda chap_name_hi,x
    tay
    pla
    tax
    lda #12
    jsr draw_str_at
    rts

update_title:
    // Gently pulse "PRESS [SPACE] TO PLAY!"
    lda #19; jsr set_row_ptrs
    lda ZP_TICK
    and #$10
    bne !ut_hi+
    lda #COL_LTGREY
    bra !ut_c+
!ut_hi:
    lda #COL_WHITE
!ut_c:
    ldy #9
!ut_lp:
    sta (ZP_COL_L),y
    iny
    cpy #31
    bcc !ut_lp-

    jsr poll_key
    bcc !ut_done+
    cmp #'Q'
    beq !ut_quit+
    cmp #' '
    beq !ut_go+
    cmp #$0D
    beq !ut_go+
    cmp #$0A
    beq !ut_go+
    cmp #$83                    // Left Arrow
    beq !ut_prev+
    cmp #'A'
    beq !ut_prev+
    cmp #'['
    beq !ut_prev+
    cmp #$84                    // Right Arrow
    beq !ut_next+
    cmp #'D'
    beq !ut_next+
    cmp #']'
    beq !ut_next+
    cmp #'M'
    beq !ut_mute+
!ut_done:
    rts
!ut_quit:
    // Pop update_title return address and jump cleanly to do_quit
    pla
    pla
    jmp do_quit
!ut_mute:
    lda ZP_SFX_ON
    eor #$01
    sta ZP_SFX_ON
    bne !ut_m1+
    jsr sid_silence
!ut_m1:
    rts
!ut_prev:
    lda ZP_TITLE_LV
    bne !up_dec+
    lda #NUM_LEVELS
!up_dec:
    dec
    sta ZP_TITLE_LV
    jsr draw_title_lvl_sel
    jsr sfx_move
    rts
!ut_next:
    lda ZP_TITLE_LV
    inc
    cmp #NUM_LEVELS
    bcc !un_ok+
    lda #$00
!un_ok:
    sta ZP_TITLE_LV
    jsr draw_title_lvl_sel
    jsr sfx_move
    rts
!ut_go:
    lda ZP_TITLE_LV
    sta ZP_LEVEL
    jsr sfx_rotate
    jmp load_level

// ============================================================================
// Level Loader & Unpacker (Sparse + Wall RLE Format)
// ============================================================================
load_level:
    lda #ST_PLAY
    sta ZP_STATE
    stz ZP_MOVES
    stz ZP_OVERLOAD
    stz ZP_TGT_TOT
    stz ZP_TGT_LIT
    stz ZP_PREV_LIT
    stz ZP_SFX_STEP
    lda #$FF
    sta ZP_PORT_A0
    sta ZP_PORT_A1
    sta ZP_PORT_B0
    sta ZP_PORT_B1

    // Clear GRID_MAP (160 bytes)
    ldx #GRID_CELLS
!cl_g:
    dex
    stz GRID_MAP,x
    bne !cl_g-

    // Look up packed level pointer
    ldx ZP_LEVEL
    lda lvl_ptr_lo,x
    sta ZP_PTR_L
    lda lvl_ptr_hi,x
    sta ZP_PTR_H

    // Byte 0 = par
    ldy #$00
    lda (ZP_PTR_L),y
    sta ZP_PAR
    iny

    // Unpack commands until $FF
!ll_lp:
    lda (ZP_PTR_L),y
    cmp #$FF
    beq !ll_done+
    cmp #$FE                    // Horizontal wall run (yx, len)
    beq !ll_hwall+
    cmp #$FD                    // Vertical wall run (yx, len)
    beq !ll_vwall+

    // Single tile: A = yx, next byte = tile_id
    tax                         // X = cell idx
    iny
    lda (ZP_PTR_L),y
    sta GRID_MAP,x
    iny
    bra !ll_lp-

!ll_hwall:
    iny
    lda (ZP_PTR_L),y            // yx
    tax
    iny
    lda (ZP_PTR_L),y            // len
    sta ZP_TMP0
    iny
    lda #T_WALL
!ll_hw_lp:
    sta GRID_MAP,x
    inx
    dec ZP_TMP0
    bne !ll_hw_lp-
    bra !ll_lp-

!ll_vwall:
    iny
    lda (ZP_PTR_L),y            // yx
    tax
    iny
    lda (ZP_PTR_L),y            // len
    sta ZP_TMP0
    iny
!ll_vw_lp:
    lda #T_WALL
    sta GRID_MAP,x
    txa
    clc
    adc #16
    tax
    dec ZP_TMP0
    bne !ll_vw_lp-
    bra !ll_lp-

!ll_done:
    // Scan GRID_MAP for targets, portals, and first rotatable tile (start cursor!)
    lda #$FF
    sta ZP_TMP1                 // First rotatable idx
    ldx #$00
!sc_lp:
    lda GRID_MAP,x
    cmp #T_TARGET
    bne !sc_pa+
    inc ZP_TGT_TOT
    bra !sc_nx+
!sc_pa:
    cmp #T_PORT_A
    bne !sc_pb+
    lda ZP_PORT_A0
    cmp #$FF
    bne !sc_pa1+
    stx ZP_PORT_A0
    bra !sc_nx+
!sc_pa1:
    stx ZP_PORT_A1
    bra !sc_nx+
!sc_pb:
    cmp #T_PORT_B
    bne !sc_rot+
    lda ZP_PORT_B0
    cmp #$FF
    bne !sc_pb1+
    stx ZP_PORT_B0
    bra !sc_nx+
!sc_pb1:
    stx ZP_PORT_B1
    bra !sc_nx+
!sc_rot:
    jsr is_tile_rotatable
    bcc !sc_nx+
    lda ZP_TMP1
    cmp #$FF
    bne !sc_nx+
    stx ZP_TMP1
!sc_nx:
    inx
    cpx #GRID_CELLS
    bcc !sc_lp-

    // Place reticle on first rotatable mirror/splitter (fallback: 7,5)
    lda ZP_TMP1
    cmp #$FF
    bne !set_cur+
    lda #$57
!set_cur:
    pha
    and #$0F
    sta ZP_CUR_X
    pla
    lsr; lsr; lsr; lsr
    sta ZP_CUR_Y

    // Draw entire game screen frame & initial optical trace!
    lda ZP_LEVEL
    jsr calc_chapter
    lda chap_bdr_tbl,x
    sta VIC_BORDER
    lda #VIC_CMD_CLS
    sta VIC_CMD

    jsr draw_game_frame
    jsr trace_all_beams
    lda ZP_TGT_LIT
    sta ZP_PREV_LIT
    jsr render_full_grid
    jsr update_hud
    jsr update_tile_info
    jsr update_reticle_sprite
    jsr update_lcd_play
    jsr update_via_leds
    rts

// ============================================================================
// Real-Time Loop-Safe Optical Raytracer
// ============================================================================
trace_all_beams:
    // Clear BEAM_VIS, BEAM_DRW, queue, counters (160 bytes)
    ldx #GRID_CELLS
!tb_clr:
    dex
    stz BEAM_VIS,x
    stz BEAM_DRW,x
    bne !tb_clr-

    stz ZP_Q_HEAD
    stz ZP_Q_TAIL
    stz ZP_TGT_LIT
    stz ZP_OVERLOAD

    // Enqueue initial rays from every Emitter on GRID_MAP
    ldx #$00
!tb_em:
    lda GRID_MAP,x
    cmp #T_EMIT_N
    bcc !tb_enx+
    cmp #(T_EMIT_W + 1)
    bcs !tb_enx+
    sec
    sbc #T_EMIT_N               // A = direction (0..3)
    stx ZP_RAY_IDX
    sta ZP_RAY_DIR
    phx
    jsr step_and_enqueue
    plx
!tb_enx:
    inx
    cpx #GRID_CELLS
    bcc !tb_em-

    // Process ray queue until empty
!ray_loop:
    lda ZP_Q_HEAD
    cmp ZP_Q_TAIL
    bne !ray_pop+
    jmp !ray_finish+

!ray_pop:
    tax
    lda RAY_Q_IDX,x
    sta ZP_RAY_IDX
    lda RAY_Q_DIR,x
    sta ZP_RAY_DIR
    inc ZP_Q_HEAD
    lda ZP_Q_HEAD
    and #$3F
    sta ZP_Q_HEAD

    // Loop protection: check BEAM_VIS[idx] & dir_bit[dir]
    ldx ZP_RAY_DIR
    lda dir_bit_tbl,x
    sta ZP_TMP0
    ldx ZP_RAY_IDX
    lda BEAM_VIS,x
    and ZP_TMP0
    bne !ray_loop-              // Already traced this cell in this direction!
    lda BEAM_VIS,x
    ora ZP_TMP0
    sta BEAM_VIS,x

    // Mark BEAM_DRW[idx] with energized ($04) + H($01) or V($02)
    lda ZP_RAY_DIR
    and #$01
    bne !drw_h+
    lda #$06                    // Energized + Vertical
    bra !drw_or+
!drw_h:
    lda #$05                    // Energized + Horizontal
!drw_or:
    ora BEAM_DRW,x
    sta BEAM_DRW,x

    // Dispatch on tile type GRID_MAP[idx]
    lda GRID_MAP,x
    beq !rt_straight+           // T_EMPTY (0)
    cmp #T_WALL
    beq !ray_loop-              // T_WALL stops beam
    cmp #T_MIR_F
    bcc !ray_loop-              // Emitters (2..5) stop incoming beam
    beq !rt_mir_f+              // T_MIR_F (6)
    cmp #T_MIR_B
    beq !rt_mir_b+              // T_MIR_B (7)
    cmp #T_FIX_F
    beq !rt_mir_f+              // T_FIX_F (8)
    cmp #T_FIX_B
    beq !rt_mir_b+              // T_FIX_B (9)
    cmp #T_SPL_F
    beq !rt_spl_f+              // T_SPL_F (10)
    cmp #T_SPL_B
    beq !rt_spl_b+              // T_SPL_B (11)
    cmp #T_TARGET
    beq !rt_straight+           // T_TARGET: energized & pass straight through!
    cmp #T_MINE
    beq !rt_mine+               // T_MINE: overload!
    cmp #T_PORT_A
    beq !rt_port_a+             // T_PORT_A: warp!
    cmp #T_PORT_B
    beq !rt_port_b+             // T_PORT_B: warp!
    jmp !ray_loop-

!rt_straight:
    jsr step_and_enqueue
    jmp !ray_loop-

!rt_mir_f:                      // '/' reflects dir ^= 1
    lda ZP_RAY_DIR
    eor #$01
    sta ZP_RAY_DIR
    jsr step_and_enqueue
    jmp !ray_loop-

!rt_mir_b:                      // '\' reflects dir ^= 3
    lda ZP_RAY_DIR
    eor #$03
    sta ZP_RAY_DIR
    jsr step_and_enqueue
    jmp !ray_loop-

!rt_spl_f:                      // Splitter '/': straight + (dir ^ 1)
    lda ZP_RAY_DIR
    pha
    jsr step_and_enqueue        // Straight beam
    pla
    eor #$01
    sta ZP_RAY_DIR
    jsr step_and_enqueue        // Reflected beam
    jmp !ray_loop-

!rt_spl_b:                      // Splitter '\': straight + (dir ^ 3)
    lda ZP_RAY_DIR
    pha
    jsr step_and_enqueue        // Straight beam
    pla
    eor #$03
    sta ZP_RAY_DIR
    jsr step_and_enqueue        // Reflected beam
    jmp !ray_loop-

!rt_mine:
    lda #$01
    sta ZP_OVERLOAD
    jmp !ray_loop-

!rt_port_a:
    lda ZP_PORT_A1
    cmp #$FF
    beq !rt_p_done+
    lda ZP_RAY_IDX
    cmp ZP_PORT_A0
    bne !pa_to0+
    lda ZP_PORT_A1
    bra !pa_go+
!pa_to0:
    lda ZP_PORT_A0
!pa_go:
    sta ZP_RAY_IDX
    tax
    lda BEAM_DRW,x
    ora #$04                    // Energize destination portal visually
    sta BEAM_DRW,x
    jsr step_and_enqueue
!rt_p_done:
    jmp !ray_loop-

!rt_port_b:
    lda ZP_PORT_B1
    cmp #$FF
    beq !rt_p_done-
    lda ZP_RAY_IDX
    cmp ZP_PORT_B0
    bne !pb_to0+
    lda ZP_PORT_B1
    bra !pb_go+
!pb_to0:
    lda ZP_PORT_B0
!pb_go:
    sta ZP_RAY_IDX
    tax
    lda BEAM_DRW,x
    ora #$04
    sta BEAM_DRW,x
    jsr step_and_enqueue
    jmp !ray_loop-

!ray_finish:
    // Count how many T_TARGET cells have BEAM_DRW != 0
    ldx #$00
!cnt_t:
    lda GRID_MAP,x
    cmp #T_TARGET
    bne !cnt_nx+
    lda BEAM_DRW,x
    beq !cnt_nx+
    inc ZP_TGT_LIT
!cnt_nx:
    inx
    cpx #GRID_CELLS
    bcc !cnt_t-
    rts

// Advance ZP_RAY_IDX one step in ZP_RAY_DIR; if in bounds, push to ray queue
step_and_enqueue:
    lda ZP_RAY_DIR
    beq !st_n+
    cmp #DIR_E
    beq !st_e+
    cmp #DIR_S
    beq !st_s+
    // DIR_W: check (idx & $0F) > 0
    lda ZP_RAY_IDX
    and #$0F
    beq !st_oob+
    lda ZP_RAY_IDX
    dec
    bra !st_push+
!st_n:
    lda ZP_RAY_IDX
    cmp #16
    bcc !st_oob+
    sec
    sbc #16
    bra !st_push+
!st_e:
    lda ZP_RAY_IDX
    and #$0F
    cmp #15
    bcs !st_oob+
    lda ZP_RAY_IDX
    inc
    bra !st_push+
!st_s:
    lda ZP_RAY_IDX
    cmp #144                    // row 9 starts at 9*16 = 144
    bcs !st_oob+
    clc
    adc #16
!st_push:
    pha
    // Check queue not full: ((tail + 1) & 63) != head
    lda ZP_Q_TAIL
    inc
    and #$3F
    cmp ZP_Q_HEAD
    beq !st_full+
    ldx ZP_Q_TAIL
    sta ZP_Q_TAIL
    pla
    sta RAY_Q_IDX,x
    lda ZP_RAY_DIR
    sta RAY_Q_DIR,x
    rts
!st_full:
    pla
!st_oob:
    rts

// ============================================================================
// Gameplay Loop (ST_PLAY)
// ============================================================================
update_play:
    // Animate reticle pulse & laser beam shimmer at 60 Hz
    jsr update_reticle_sprite

    lda ZP_TICK
    and #$07
    bne !no_shim+
    lda ZP_PULSE
    eor #$01
    sta ZP_PULSE
    jsr animate_active_beams
!no_shim:

    jsr poll_key
    bcs !got_key+
    rts

!got_key:
    cmp #'Q'
    beq !up_quit+
    cmp #$1B                    // ESC -> Title Screen
    beq !up_title+
    cmp #'R'
    beq !up_reset+
    cmp #'['
    beq !up_prev+
    cmp #']'
    beq !up_next+
    cmp #'M'
    beq !up_mute+
    cmp #$09                    // TAB -> Jump to next rotatable mirror/splitter
    bne !gk_nr1+
    jmp up_tab_hdl
!gk_nr1:
    cmp #' '
    beq !gk_rot+
    cmp #$0D
    beq !gk_rot+
    cmp #$0A
    bne !gk_mv+
!gk_rot:
    jmp up_rot_hdl
!gk_mv:
    cmp #$81; beq !mv_u+        // Arrow Up
    cmp #'W'; beq !mv_u+
    cmp #$82; beq !mv_d+        // Arrow Down
    cmp #'S'; beq !mv_d+
    cmp #$83; beq !mv_l+        // Arrow Left
    cmp #'A'; beq !mv_l+
    cmp #$84; beq !mv_r+        // Arrow Right
    cmp #'D'; beq !mv_r+
    rts

!up_quit:
    pla; pla
    jmp do_quit
!up_title:
    jsr sfx_move
    jmp enter_title
!up_reset:
    jsr sfx_move
    jmp load_level
!up_prev:
    lda ZP_LEVEL
    bne !up_p1+
    lda #NUM_LEVELS
!up_p1:
    dec
    sta ZP_LEVEL
    jsr sfx_move
    jmp load_level
!up_next:
    lda ZP_LEVEL
    inc
    cmp #NUM_LEVELS
    bcc !up_n1+
    lda #$00
!up_n1:
    sta ZP_LEVEL
    jsr sfx_move
    jmp load_level
!up_mute:
    lda ZP_SFX_ON
    eor #$01
    sta ZP_SFX_ON
    bne !um_on+
    jsr sid_silence
!um_on:
    jsr update_tile_info
    rts

!mv_u:
    lda ZP_CUR_Y
    bne !mu_d+
    lda #GRID_H
!mu_d:
    dec
    sta ZP_CUR_Y
    bra !after_mv+
!mv_d:
    lda ZP_CUR_Y
    inc
    cmp #GRID_H
    bcc !md_s+
    lda #$00
!md_s:
    sta ZP_CUR_Y
    bra !after_mv+
!mv_l:
    lda ZP_CUR_X
    bne !ml_d+
    lda #GRID_W
!ml_d:
    dec
    sta ZP_CUR_X
    bra !after_mv+
!mv_r:
    lda ZP_CUR_X
    inc
    cmp #GRID_W
    bcc !mr_s+
    lda #$00
!mr_s:
    sta ZP_CUR_X
!after_mv:
    jsr sfx_move
    jsr update_reticle_sprite
    jsr update_tile_info
    rts

up_tab_hdl:
    jsr jump_next_rotatable
    jsr sfx_move
    jsr update_reticle_sprite
    jsr update_tile_info
    rts

up_rot_hdl:
    // Rotate tile under cursor if rotatable (T_MIR_F/B or T_SPL_F/B)
    jsr get_cur_idx             // X = (Y<<4)|X
    lda GRID_MAP,x
    jsr is_tile_rotatable
    bcs !do_rot+
    jsr sfx_bump
    rts

!do_rot:
    lda GRID_MAP,x
    eor #$01                    // Flip '/' <-> '\'
    sta GRID_MAP,x
    lda ZP_MOVES
    cmp #255
    beq !no_incm+
    inc ZP_MOVES
!no_incm:
    lda ZP_TGT_LIT
    sta ZP_PREV_LIT

    jsr trace_all_beams
    jsr render_full_grid
    jsr update_hud
    jsr update_tile_info
    jsr update_lcd_play
    jsr update_via_leds

    // Check Win condition: TGT_LIT == TGT_TOT && OVERLOAD == 0
    lda ZP_OVERLOAD
    bne !hit_mine+
    lda ZP_TGT_LIT
    cmp ZP_TGT_TOT
    beq !level_won+

    // Not yet won: play rising chime if more targets lit, else optic click
    cmp ZP_PREV_LIT
    beq !play_clk+
    bcc !play_clk+
    jsr sfx_target
    rts
!play_clk:
    jsr sfx_rotate
    rts
!hit_mine:
    jsr sfx_overload
    rts

!level_won:
    // Record completion badge (2 = at/under Par, 1 = solved)
    ldx ZP_LEVEL
    lda ZP_MOVES
    cmp ZP_PAR
    beq !mk_par+
    bcc !mk_par+
    lda lvl_done,x
    bne !keep_bdg+
    lda #$01
    sta lvl_done,x
    bra !keep_bdg+
!mk_par:
    lda #$02
    sta lvl_done,x
!keep_bdg:
    lda #ST_SOLVED
    sta ZP_STATE
    jsr sfx_win_start
    jsr draw_solved_banner
    jsr update_lcd_solved
    rts

// ============================================================================
// Level Solved Celebration State (ST_SOLVED)
// ============================================================================
draw_solved_banner:
    // Show glowing green banner on Row 22 bezel & prompt on Row 23
    lda #22; jsr set_row_ptrs
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_solved_b; ldy #>str_solved_b; lda #9; jsr draw_str_at

    lda #23; jsr set_row_ptrs
    lda #COL_BLACK; sta ZP_ATTR
    ldy #1; lda #' '
!dsb_c:
    jsr plot_y; iny; cpy #39; bcc !dsb_c-

    lda ZP_MOVES
    cmp ZP_PAR
    beq !dsb_par+
    bcc !dsb_par+
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_next_prm; ldy #>str_next_prm; lda #5; jsr draw_str_at
    rts
!dsb_par:
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_par_prm; ldy #>str_par_prm; lda #4; jsr draw_str_at
    rts

update_solved:
    // Shimmer beams & flash VIA LEDs triumphantly
    lda ZP_TICK
    and #$07
    bne !us_key+
    lda ZP_PULSE
    eor #$01
    sta ZP_PULSE
    jsr animate_active_beams
    lda ZP_PULSE
    beq !us_l0+
    lda #$AA
    bra !us_lw+
!us_l0:
    lda #$55
!us_lw:
    sta VIA_ORB

!us_key:
    jsr poll_key
    bcc !us_done+
    cmp #'Q'
    beq !us_quit+
    cmp #$1B
    beq !us_title+
    cmp #'R'
    beq !us_replay+
    cmp #' '
    beq !us_next+
    cmp #$0D
    beq !us_next+
    cmp #$0A
    beq !us_next+
!us_done:
    rts
!us_quit:
    pla; pla
    jmp do_quit
!us_title:
    jmp enter_title
!us_replay:
    jmp load_level
!us_next:
    lda ZP_LEVEL
    inc
    cmp #NUM_LEVELS
    bcs !us_vic+
    sta ZP_LEVEL
    jmp load_level
!us_vic:
    jmp enter_victory

// ============================================================================
// All 50 Levels Conquered — Victory Screen (ST_VICTORY)
// ============================================================================
enter_victory:
    lda #ST_VICTORY
    sta ZP_STATE
    lda #COL_GREEN
    sta VIC_BORDER
    lda #VIC_CMD_CLS
    sta VIC_CMD
    jsr hide_all_sprites
    jsr draw_title_frame

    lda #5; jsr set_row_ptrs
    lda #COL_YELLOW; sta ZP_ATTR
    ldx #<str_vic1; ldy #>str_vic1; lda #6; jsr draw_str_at

    lda #8; jsr set_row_ptrs
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_vic2; ldy #>str_vic2; lda #5; jsr draw_str_at

    lda #11; jsr set_row_ptrs
    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_vic3; ldy #>str_vic3; lda #7; jsr draw_str_at

    // Count total PAR badges earned
    stz ZP_TMP0
    ldx #(NUM_LEVELS - 1)
!vc_cnt:
    lda lvl_done,x
    cmp #$02
    bne !vc_nx+
    inc ZP_TMP0
!vc_nx:
    dex
    bpl !vc_cnt-

    lda #14; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_vic_par; ldy #>str_vic_par; lda #10; jsr draw_str_at
    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_TMP0
    ldy #22
    jsr print_dec2

    lda #19; jsr set_row_ptrs
    lda #COL_WHITE; sta ZP_ATTR
    ldx #<str_vic_key; ldy #>str_vic_key; lda #8; jsr draw_str_at

    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    ldx #<str_lcd_v0; ldy #>str_lcd_v0; jsr lcd_putstr
    ldx #0; ldy #1; jsr lcd_goto
    ldx #<str_lcd_v1; ldy #>str_lcd_v1; jsr lcd_putstr
    jsr sfx_win_start
    rts

update_victory:
    jsr poll_key
    bcc !uv_done+
    cmp #'Q'
    beq !uv_quit+
    cmp #' '
    beq !uv_t+
    cmp #$0D
    beq !uv_t+
    cmp #$1B
    beq !uv_t+
!uv_done:
    rts
!uv_quit:
    pla; pla
    jmp do_quit
!uv_t:
    jmp enter_title

// ============================================================================
// Screen Rendering — Frame, 16x10 Optical Grid, Beams, HUD & Reticle
// ============================================================================
draw_game_frame:
    // Top bezel (row 1, cols 3..36) with Chapter name embedded!
    lda #COL_LTBLUE; sta ZP_ATTR
    lda #1; jsr set_row_ptrs
    ldy #3; lda #G_BOX_TL; jsr plot_y
    ldy #4
!dgf_t:
    lda #G_BOX_H; jsr plot_y
    iny; cpy #36; bcc !dgf_t-
    lda #G_BOX_TR; jsr plot_y

    // Embed Chapter Title cleanly in Row 1 bezel (cols 10..29)
    lda ZP_LEVEL
    jsr calc_chapter
    lda chap_col_tbl,x
    sta ZP_ATTR
    lda chap_hdr_lo,x
    pha
    lda chap_hdr_hi,x
    tay
    pla
    tax
    lda #11
    jsr draw_str_at

    // Side bezels (rows 2..21, cols 3 and 36)
    lda #COL_LTBLUE; sta ZP_ATTR
    lda #2; sta ZP_ROW
!dgf_s:
    lda ZP_ROW; jsr set_row_ptrs
    ldy #3;  lda #G_BOX_V; jsr plot_y
    ldy #36; lda #G_BOX_V; jsr plot_y
    inc ZP_ROW
    lda ZP_ROW; cmp #22; bcc !dgf_s-

    // Bottom bezel (row 22, cols 3..36)
    jsr draw_bottom_bezel

    // Static controls bar (row 24)
    lda #24; jsr set_row_ptrs
    lda #COL_MDGREY; sta ZP_ATTR
    ldx #<str_hud_ctl; ldy #>str_hud_ctl; lda #0; jsr draw_str_at
    rts

draw_bottom_bezel:
    lda #22; jsr set_row_ptrs
    lda #COL_LTBLUE; sta ZP_ATTR
    ldy #3; lda #G_BOX_BL; jsr plot_y
    ldy #4
!dbb_lp:
    lda #G_BOX_H; jsr plot_y
    iny; cpy #36; bcc !dbb_lp-
    lda #G_BOX_BR; jsr plot_y

    lda ZP_OVERLOAD
    beq !dbb_ok+
    lda #COL_RED; sta ZP_ATTR
    ldx #<str_ovl_b; ldy #>str_ovl_b; lda #11; jsr draw_str_at
!dbb_ok:
    rts

// Render all 160 tiles (16x10) to VIC screen + color RAM
render_full_grid:
    ldx #$00
!rfg_lp:
    phx
    jsr render_cell_x
    plx
    inx
    cpx #GRID_CELLS
    bcc !rfg_lp-
    jsr draw_bottom_bezel
    rts

// Render single grid cell X (0..159) at screen char (col = (x&15)*2 + 4, row = (x>>4)*2 + 2)
render_cell_x:
    txa
    and #$0F
    asl
    clc
    adc #4
    sta ZP_COL
    txa
    lsr; lsr; lsr; lsr
    asl
    clc
    adc #2
    sta ZP_ROW

    lda GRID_MAP,x
    beq !rc_empty+
    jmp !rc_object+

!rc_empty:
    lda BEAM_DRW,x
    and #$03
    beq !rc_floor+
    cmp #$01
    beq !rc_bh+
    cmp #$02
    beq !rc_bv+

    // Crossing laser beam (+)
    jsr get_beam_color
    sta ZP_ATTR
    lda #G_BEAM_X0
    jmp draw_quad_at_rc

!rc_bh:
    jsr get_beam_color
    sta ZP_ATTR
    lda ZP_ROW; jsr set_row_ptrs
    ldy ZP_COL
    lda #G_BEAM_HT; jsr plot_y; iny; jsr plot_y
    lda ZP_ROW; inc; jsr set_row_ptrs
    ldy ZP_COL
    lda #G_BEAM_HB; jsr plot_y; iny; jsr plot_y
    rts

!rc_bv:
    jsr get_beam_color
    sta ZP_ATTR
    lda ZP_ROW; jsr set_row_ptrs
    ldy ZP_COL
    lda #G_BEAM_VL; jsr plot_y; iny; lda #G_BEAM_VR; jsr plot_y
    lda ZP_ROW; inc; jsr set_row_ptrs
    ldy ZP_COL
    lda #G_BEAM_VL; jsr plot_y; iny; lda #G_BEAM_VR; jsr plot_y
    rts

!rc_floor:
    lda #COL_DKGREY; sta ZP_ATTR
    lda ZP_ROW; jsr set_row_ptrs
    ldy ZP_COL
    lda #G_FLOOR; jsr plot_y; iny; lda #' '; jsr plot_y
    lda ZP_ROW; inc; jsr set_row_ptrs
    ldy ZP_COL
    lda #' '; jsr plot_y; iny; jsr plot_y
    rts

!rc_object:
    sta ZP_TMP2                 // Tile ID (1..15)
    lda BEAM_DRW,x
    sta ZP_TMP3                 // Energized flags

    ldy ZP_TMP2
    // Special glyph for LIT Target Core!
    cpy #T_TARGET
    bne !rc_norm_g+
    lda ZP_TMP3
    beq !rc_norm_g+
    lda #G_TGTL0
    sta ZP_TMP0
    lda ZP_PULSE
    beq !rc_tg1+
    lda #COL_WHITE
    bra !rc_draw+
!rc_tg1:
    lda #COL_LTGREEN
    bra !rc_draw+

!rc_norm_g:
    lda tile_glyph_tbl,y
    sta ZP_TMP0

    // Choose color (brighter / flashing when energized!)
    lda ZP_TMP3
    bne !rc_lit_col+
    lda tile_col_tbl,y
    bra !rc_draw+
!rc_lit_col:
    cpy #T_MINE
    bne !rc_l2+
    lda ZP_PULSE
    beq !rc_m0+
    lda #COL_YELLOW
    bra !rc_draw+
!rc_m0:
    lda #COL_RED
    bra !rc_draw+
!rc_l2:
    lda tile_lit_col_tbl,y
!rc_draw:
    sta ZP_ATTR
    lda ZP_TMP0
    jmp draw_quad_at_rc

// Helper: draw object tile ID in A at arbitrary (ZP_COL, ZP_ROW) for Title Legend
draw_tile_at_rc:
    tay
    lda tile_col_tbl,y
    sta ZP_ATTR
    lda tile_glyph_tbl,y
    // Fall through to draw_quad_at_rc

// Draw 4 consecutive glyphs A, A+1, A+2, A+3 at (ZP_COL, ZP_ROW) with ZP_ATTR
draw_quad_at_rc:
    sta ZP_TMP0
    lda ZP_ROW; jsr set_row_ptrs
    ldy ZP_COL
    lda ZP_TMP0; jsr plot_y
    iny
    inc ZP_TMP0; lda ZP_TMP0; jsr plot_y
    lda ZP_ROW; inc; jsr set_row_ptrs
    ldy ZP_COL
    inc ZP_TMP0; lda ZP_TMP0; jsr plot_y
    iny
    inc ZP_TMP0; lda ZP_TMP0; jsr plot_y
    rts

get_beam_color:
    lda ZP_OVERLOAD
    beq !gbc_ok+
    lda ZP_PULSE
    beq !gbc_r+
    lda #COL_ORANGE
    rts
!gbc_ok:
    lda ZP_STATE
    cmp #ST_SOLVED
    bne !gbc_norm+
    lda ZP_PULSE
    beq !gbc_g+
    lda #COL_WHITE
    rts
!gbc_g:
    lda #COL_LTGREEN
    rts
!gbc_norm:
    lda ZP_PULSE
    beq !gbc_r+
    lda #COL_LTRED
    rts
!gbc_r:
    lda #COL_RED
    rts

// Fast 60 Hz color-only shimmer pass over energized beams, lit targets & hit mines
animate_active_beams:
    ldx #$00
!ab_lp:
    lda BEAM_DRW,x
    beq !ab_nx+
    lda GRID_MAP,x
    beq !ab_beam+
    cmp #T_TARGET
    beq !ab_re+
    cmp #T_MINE
    beq !ab_re+
    bra !ab_nx+
!ab_beam:
    phx
    jsr get_beam_color
    jsr recolor_cell_x
    plx
    bra !ab_nx+
!ab_re:
    phx
    jsr render_cell_x
    plx
!ab_nx:
    inx
    cpx #GRID_CELLS
    bcc !ab_lp-

    // Flash OVERLOAD banner if mine is hit
    lda ZP_OVERLOAD
    beq !ab_dn+
    lda #22; jsr set_row_ptrs
    lda ZP_PULSE
    beq !ab_ov0+
    lda #COL_YELLOW
    bra !ab_ov1+
!ab_ov0:
    lda #COL_RED
!ab_ov1:
    ldy #11
!ab_ovlp:
    sta (ZP_COL_L),y
    iny
    cpy #28
    bcc !ab_ovlp-
!ab_dn:
    rts

// Recolor 2x2 cell X to color attribute in A (fast color-RAM only update)
recolor_cell_x:
    sta ZP_ATTR
    txa
    and #$0F
    asl
    clc
    adc #4
    sta ZP_COL
    txa
    lsr; lsr; lsr; lsr
    asl
    clc
    adc #2
    sta ZP_ROW
    jsr set_row_ptrs
    lda ZP_ATTR
    ldy ZP_COL
    sta (ZP_COL_L),y; iny; sta (ZP_COL_L),y
    lda ZP_ROW; inc; jsr set_row_ptrs
    lda ZP_ATTR
    ldy ZP_COL
    sta (ZP_COL_L),y; iny; sta (ZP_COL_L),y
    rts

// Update Top HUD Row 0: " PRISM LAB  LV:01/50  TGT:0/2  MOV:00  "
update_hud:
    lda #0; jsr set_row_ptrs
    lda #COL_BLACK; sta ZP_ATTR
    ldy #0; lda #' '
!uh_clr:
    jsr plot_y; iny; cpy #40; bcc !uh_clr-

    lda #COL_CYAN; sta ZP_ATTR
    ldx #<str_hud_nm; ldy #>str_hud_nm; lda #1; jsr draw_str_at

    lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_hud_lv; ldy #>str_hud_lv; lda #12; jsr draw_str_at
    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_LEVEL; inc; ldy #15; jsr print_dec2
    lda #COL_MDGREY; sta ZP_ATTR
    ldx #<str_hud_50; ldy #>str_hud_50; lda #17; jsr draw_str_at

    lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_hud_tg; ldy #>str_hud_tg; lda #22; jsr draw_str_at
    lda ZP_TGT_LIT
    cmp ZP_TGT_TOT
    beq !uh_tg_ok+
    lda #COL_LTRED
    bra !uh_tg_c+
!uh_tg_ok:
    lda #COL_LTGREEN
!uh_tg_c:
    sta ZP_ATTR
    lda ZP_TGT_LIT; clc; adc #'0'; ldy #26; jsr plot_y
    lda #COL_MDGREY; sta ZP_ATTR
    lda #'/'; ldy #27; jsr plot_y
    lda #COL_WHITE; sta ZP_ATTR
    lda ZP_TGT_TOT; clc; adc #'0'; ldy #28; jsr plot_y

    lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_hud_mv; ldy #>str_hud_mv; lda #31; jsr draw_str_at
    lda ZP_MOVES
    cmp ZP_PAR
    beq !uh_mv_ok+
    bcc !uh_mv_ok+
    lda #COL_ORANGE
    bra !uh_mv_c+
!uh_mv_ok:
    lda #COL_WHITE
!uh_mv_c:
    sta ZP_ATTR
    lda ZP_MOVES; ldy #35; jsr print_dec2
    rts

// Update Row 23 contextual tile info + Par + SFX badge
update_tile_info:
    lda #23; jsr set_row_ptrs
    lda #COL_BLACK; sta ZP_ATTR
    ldy #0; lda #' '
!uti_c:
    jsr plot_y; iny; cpy #40; bcc !uti_c-

    jsr get_cur_idx
    ldy GRID_MAP,x
    lda tile_col_tbl,y
    bne !uti_hc+
    lda #COL_MDGREY
!uti_hc:
    sta ZP_ATTR
    lda tname_lo,y
    pha
    lda tname_hi,y
    tay
    pla
    tax
    lda #1
    jsr draw_str_at

    // Par display
    lda #COL_LTGREY; sta ZP_ATTR
    ldx #<str_par_lbl; ldy #>str_par_lbl; lda #24; jsr draw_str_at
    lda #COL_YELLOW; sta ZP_ATTR
    lda ZP_PAR; ldy #28; jsr print_dec2

    // SFX indicator
    lda ZP_SFX_ON
    beq !uti_off+
    lda #COL_LTGREEN; sta ZP_ATTR
    ldx #<str_sfx_on; ldy #>str_sfx_on; lda #33; jsr draw_str_at
    rts
!uti_off:
    lda #COL_DKGREY; sta ZP_ATTR
    ldx #<str_sfx_off; ldy #>str_sfx_off; lda #33; jsr draw_str_at
    rts

// Update Hardware Sprite 0 (16x16 targeting reticle) at (ZP_CUR_X, ZP_CUR_Y)
update_reticle_sprite:
    // Pixel X = (ZP_CUR_X + 2) * 16 (16-bit!)
    stz ZP_TMP1                 // X_HI
    lda ZP_CUR_X
    clc
    adc #2
    asl; rol ZP_TMP1
    asl; rol ZP_TMP1
    asl; rol ZP_TMP1
    asl; rol ZP_TMP1
    sta VIC_SPRITES + SPR_X_LO
    lda ZP_TMP1
    sta VIC_SPRITES + SPR_X_HI

    // Pixel Y = (ZP_CUR_Y + 1) * 16
    lda ZP_CUR_Y
    inc
    asl; asl; asl; asl
    sta VIC_SPRITES + SPR_Y

    lda #G_RETICLE
    sta VIC_SPRITES + SPR_GLYPH

    // Highlight Cyan/White on rotatable mirrors/splitters, Yellow/Grey elsewhere
    jsr get_cur_idx
    lda GRID_MAP,x
    jsr is_tile_rotatable
    bcc !ur_non+
    lda ZP_TICK
    and #$08
    beq !ur_c1+
    lda #COL_WHITE
    bra !ur_sc+
!ur_c1:
    lda #COL_YELLOW
    bra !ur_sc+
!ur_non:
    lda ZP_TICK
    and #$10
    beq !ur_n1+
    lda #COL_LTGREY
    bra !ur_sc+
!ur_n1:
    lda #COL_MDGREY
!ur_sc:
    sta VIC_SPRITES + SPR_COLOR
    lda #$03                    // EN + 2x (16x16 pixels!)
    sta VIC_SPRITES + SPR_FLAGS
    rts

// ============================================================================
// Helpers: Cursor, Rotatability, Chapter Calc, LCD & VIA LEDs
// ============================================================================
get_cur_idx:
    lda ZP_CUR_Y
    asl; asl; asl; asl
    ora ZP_CUR_X
    tax
    rts

// Return C=1 if tile ID in A is rotatable (T_MIR_F/B or T_SPL_F/B), else C=0
is_tile_rotatable:
    cmp #T_MIR_F
    beq !itr_y+
    cmp #T_MIR_B
    beq !itr_y+
    cmp #T_SPL_F
    beq !itr_y+
    cmp #T_SPL_B
    beq !itr_y+
    clc
    rts
!itr_y:
    sec
    rts

// Jump cursor to next rotatable mirror/splitter in reading order (wraps)
jump_next_rotatable:
    jsr get_cur_idx             // X = current idx
    ldy #GRID_CELLS
!jnr_lp:
    inx
    cpx #GRID_CELLS
    bcc !jnr_ok+
    ldx #$00
!jnr_ok:
    lda GRID_MAP,x
    jsr is_tile_rotatable
    bcs !jnr_found+
    dey
    bne !jnr_lp-
    rts
!jnr_found:
    txa
    and #$0F
    sta ZP_CUR_X
    txa
    lsr; lsr; lsr; lsr
    sta ZP_CUR_Y
    rts

// Compute chapter index X (0..4) from level A (0..49)
calc_chapter:
    ldx #$00
!cc_lp:
    cmp #10
    bcc !cc_dn+
    sec
    sbc #10
    inx
    bra !cc_lp-
!cc_dn:
    rts

update_lcd_play:
    jsr lcd_clear
    ldx #0; ldy #0; jsr lcd_goto
    lda #'L'; jsr lcd_putch
    lda #'V'; jsr lcd_putch
    lda ZP_LEVEL; inc; jsr lcd_put_dec2
    lda #' '; jsr lcd_putch
    lda ZP_LEVEL; jsr calc_chapter
    lda chap_lcd_lo,x; pha
    lda chap_lcd_hi,x; tay
    pla; tax
    jsr lcd_putstr

    ldx #0; ldy #1; jsr lcd_goto
    lda ZP_OVERLOAD
    beq !ulp_ok+
    ldx #<str_lcd_ovl; ldy #>str_lcd_ovl; jsr lcd_putstr
    rts
!ulp_ok:
    lda #'T'; jsr lcd_putch
    lda #'G'; jsr lcd_putch
    lda #'T'; jsr lcd_putch
    lda #':'; jsr lcd_putch
    lda ZP_TGT_LIT; clc; adc #'0'; jsr lcd_putch
    lda #'/'; jsr lcd_putch
    lda ZP_TGT_TOT; clc; adc #'0'; jsr lcd_putch
    lda #' '; jsr lcd_putch
    lda #'M'; jsr lcd_putch
    lda #'V'; jsr lcd_putch
    lda #':'; jsr lcd_putch
    lda ZP_MOVES; jsr lcd_put_dec2
    rts

update_lcd_solved:
    ldx #0; ldy #1; jsr lcd_goto
    lda ZP_MOVES
    cmp ZP_PAR
    beq !uls_p+
    bcc !uls_p+
    ldx #<str_lcd_clr; ldy #>str_lcd_clr; jsr lcd_putstr
    rts
!uls_p:
    ldx #<str_lcd_par; ldy #>str_lcd_par; jsr lcd_putstr
    rts

update_via_leds:
    lda ZP_OVERLOAD
    beq !uvl_ok+
    lda #$FF
    sta VIA_ORB
    rts
!uvl_ok:
    ldx ZP_TGT_LIT
    cpx #9
    bcc !uvl_t+
    ldx #8
!uvl_t:
    lda led_bar_tbl,x
    sta VIA_ORB
    rts

// ============================================================================
// 6581 SID Sound Effects (Voice 1: Chimes/Clicks, Voice 2: Overload Buzz)
// ============================================================================
sid_init:
    jsr sid_silence
    lda #$0F
    sta SID_MODE_VOL
    rts

sid_silence:
    ldx #$18
!ss_lp:
    stz SID_BASE,x
    dex
    bpl !ss_lp-
    stz ZP_SFX_TMR
    stz ZP_SFX_STEP
    rts

sfx_move:
    lda ZP_SFX_ON; beq !sfx_r+
    lda #$00; sta SID_V1_AD
    lda #$20; sta SID_V1_SR
    lda #$00; sta SID_V1_FREQL
    lda #$14; sta SID_V1_FREQH
    lda #$11; sta SID_V1_CTRL   // Soft triangle tick
    lda #2;   sta ZP_SFX_TMR
!sfx_r:
    rts

sfx_bump:
    lda ZP_SFX_ON; beq !sfx_r-
    lda #$01; sta SID_V1_AD
    lda #$20; sta SID_V1_SR
    lda #$00; sta SID_V1_FREQL
    lda #$06; sta SID_V1_FREQH
    lda #$21; sta SID_V1_CTRL   // Low sawtooth thud
    lda #4;   sta ZP_SFX_TMR
    rts

sfx_rotate:
    lda ZP_SFX_ON; beq !sfx_r-
    lda #$02; sta SID_V1_AD
    lda #$42; sta SID_V1_SR
    lda #$00; sta SID_V1_PWL
    lda #$06; sta SID_V1_PWH
    lda #$40; sta SID_V1_FREQL
    lda #$22; sta SID_V1_FREQH
    lda #$41; sta SID_V1_CTRL   // Crisp optic pulse click
    lda #4;   sta ZP_SFX_TMR
    rts

sfx_target:
    lda ZP_SFX_ON; beq !sfx_r-
    lda #$05; sta SID_V1_AD
    lda #$64; sta SID_V1_SR
    ldx ZP_TGT_LIT
    cpx #7
    bcc !st_ok+
    ldx #6
!st_ok:
    lda chime_hi_tbl,x
    sta SID_V1_FREQH
    lda #$00
    sta SID_V1_FREQL
    lda #$11; sta SID_V1_CTRL   // Bright crystalline triangle chime
    lda #10;  sta ZP_SFX_TMR
    rts

sfx_overload:
    lda ZP_SFX_ON; beq !sfx_r-
    lda #$06; sta SID_V1_AD
    lda #$84; sta SID_V1_SR
    lda #$60; sta SID_V1_FREQL
    lda #$05; sta SID_V1_FREQH
    lda #$21; sta SID_V1_CTRL   // Harsh low warning buzz
    lda #16;  sta ZP_SFX_TMR
    rts

sfx_win_start:
    lda ZP_SFX_ON; beq !sws_r+
    lda #$01
    sta ZP_SFX_STEP
    lda #$01
    sta ZP_SFX_TMR
!sws_r:
    rts

sfx_tick:
    lda ZP_SFX_STEP
    bne !st_fanfare+
    lda ZP_SFX_TMR
    beq !st_dn+
    dec ZP_SFX_TMR
    bne !st_dn+
    lda SID_V1_CTRL
    and #$FE                    // Release gate
    sta SID_V1_CTRL
!st_dn:
    rts

!st_fanfare:
    dec ZP_SFX_TMR
    bne !st_dn-
    ldx ZP_SFX_STEP
    cpx #5
    bcs !st_fend+
    lda #$04; sta SID_V1_AD
    lda #$74; sta SID_V1_SR
    lda fanfare_lo-1,x; sta SID_V1_FREQL
    lda fanfare_hi-1,x; sta SID_V1_FREQH
    lda #$10; sta SID_V1_CTRL
    lda #$11; sta SID_V1_CTRL
    lda #7;   sta ZP_SFX_TMR
    inc ZP_SFX_STEP
    rts
!st_fend:
    lda #$10; sta SID_V1_CTRL
    stz ZP_SFX_STEP
    rts

// ============================================================================
// Low-Level VIC, ACIA Keyboard & LCD Drivers
// ============================================================================
wait_vsync:
    lda ZP_LAST_FR
!wv_lp:
    cmp VIC_FRAME
    beq !wv_lp-
    lda VIC_FRAME
    sta ZP_LAST_FR
    rts

hide_all_sprites:
    ldx #$00
!hs_lp:
    stz VIC_SPRITES + SPR_FLAGS,x
    txa
    clc
    adc #$08
    tax
    cpx #64
    bcc !hs_lp-
    rts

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

// Draw null-terminated string at X(lo)/Y(hi) starting at column A on current row
draw_str_at:
    sta ZP_COL
    stx ZP_PTR2_L
    sty ZP_PTR2_H
    ldy #$00
!dsa_lp:
    lda (ZP_PTR2_L),y
    beq !dsa_dn+
    phy
    ldy ZP_COL
    jsr plot_y
    inc ZP_COL
    ply
    iny
    bne !dsa_lp-
!dsa_dn:
    rts

// Print 2-digit zero-padded decimal (A = 0..99) at current row, col Y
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

// Upload 76 custom 8x8 glyphs ($80-$CB = 608 bytes) to VIC_CHARRAM ($4C00)
load_custom_charset:
    lda #<charset_data; sta ZP_PTR_L
    lda #>charset_data; sta ZP_PTR_H
    lda #<VIC_CHARRAM;  sta ZP_PTR2_L
    lda #>VIC_CHARRAM;  sta ZP_PTR2_H
    ldx #3                      // 768 bytes covers all 608 bytes cleanly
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

// Non-blocking ACIA Keyboard Poller (ANSI Arrows -> $81..$84, a-z -> A-Z)
poll_key:
    lda ACIA_STATUS
    and #ACIA_RDRF
    beq !pk_no+
    lda ACIA_DATA
    cmp #$1B
    bne !pk_uc+
    lda ACIA_STATUS
    and #ACIA_RDRF
    beq !pk_esc+
    lda ACIA_DATA
    cmp #'['
    bne !pk_no+
!pk_w:
    lda ACIA_STATUS
    and #ACIA_RDRF
    beq !pk_w-
    lda ACIA_DATA
    cmp #'A'; beq !pk_up+
    cmp #'B'; beq !pk_dn+
    cmp #'C'; beq !pk_rt+
    cmp #'D'; beq !pk_lt+
!pk_no:
    clc
    rts
!pk_up:  lda #$81; sec; rts
!pk_dn:  lda #$82; sec; rts
!pk_lt:  lda #$83; sec; rts
!pk_rt:  lda #$84; sec; rts
!pk_esc: lda #$1B; sec; rts
!pk_uc:
    cmp #'a'
    bcc !pk_ok+
    cmp #('z' + 1)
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

// HD44780 16x2 LCD Helpers
lcd_cmd:
    sta VIA_ORB
    lda #$00;  sta VIA_ORA
    lda #LCD_E; sta VIA_ORA
    lda #$00;  sta VIA_ORA
    rts

lcd_putch:
    sta VIA_ORB
    lda #LCD_RS; sta VIA_ORA
    lda #(LCD_RS | LCD_E); sta VIA_ORA
    lda #LCD_RS; sta VIA_ORA
    rts

lcd_init:
    lda #$FF; sta VIA_DDRB
    lda #$E0; sta VIA_DDRA
    lda #$38; jsr lcd_cmd
    lda #$0C; jsr lcd_cmd
    lda #$06; jsr lcd_cmd
lcd_clear:
    lda #$01; jmp lcd_cmd

lcd_goto:
    txa
    cpy #$00
    beq !lg0+
    ora #$40
!lg0:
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

lcd_put_dec2:
    ldx #'0'
!lp2_s:
    cmp #10
    bcc !lp2_o+
    sec
    sbc #10
    inx
    bra !lp2_s-
!lp2_o:
    pha
    txa
    jsr lcd_putch
    pla
    clc
    adc #'0'
    jmp lcd_putch

// ============================================================================
// Lookup Tables, Palette, Strings & Custom 16x16 Optical Charset
// ============================================================================
row_scr_lo:
    .fill 25, <(VIC_SCREEN + i * 40)
row_scr_hi:
    .fill 25, >(VIC_SCREEN + i * 40)
row_col_lo:
    .fill 25, <(VIC_COLOR + i * 40)
row_col_hi:
    .fill 25, >(VIC_COLOR + i * 40)

dir_bit_tbl:
    .byte $01, $02, $04, $08

led_bar_tbl:
    .byte $00, $01, $03, $07, $0F, $1F, $3F, $7F, $FF

chime_hi_tbl:
    .byte $18, $1C, $21, $26, $2D, $34, $3E

fanfare_lo:
    .byte $00, $00, $00, $00
fanfare_hi:
    .byte $1C, $23, $2A, $38

// Tile Base Glyph Table (T_EMPTY..T_PORT_B = 0..15)
tile_glyph_tbl:
    .byte G_FLOOR, G_WALL0, G_EMIT_N0, G_EMIT_E0
    .byte G_EMIT_S0, G_EMIT_W0, G_MIRF0, G_MIRB0
    .byte G_FIXF0, G_FIXB0, G_SPLF0, G_SPLB0
    .byte G_TGT0, G_MINE0, G_PORT0, G_PORT0

// Tile Idle Color Table
tile_col_tbl:
    .byte COL_DKGREY, COL_LTBLUE, COL_LTRED, COL_LTRED
    .byte COL_LTRED, COL_LTRED, COL_CYAN, COL_CYAN
    .byte COL_LTGREY, COL_LTGREY, COL_YELLOW, COL_YELLOW
    .byte COL_PURPLE, COL_ORANGE, COL_LTBLUE, COL_PURPLE

// Tile Energized Color Table (when hit by laser!)
tile_lit_col_tbl:
    .byte COL_RED, COL_LTBLUE, COL_WHITE, COL_WHITE
    .byte COL_WHITE, COL_WHITE, COL_WHITE, COL_WHITE
    .byte COL_WHITE, COL_WHITE, COL_WHITE, COL_WHITE
    .byte COL_LTGREEN, COL_RED, COL_CYAN, COL_LTRED

// Vivid Optical Lab 16-Color RGB888 Palette
prism_palette:
    .byte $08, $0A, $12         //  0: Deep Lab Black
    .byte $FF, $FF, $FF         //  1: Pure White
    .byte $FF, $20, $30         //  2: Laser Crimson Red
    .byte $20, $F0, $FF         //  3: Mirror Electric Cyan
    .byte $C0, $40, $F0         //  4: Portal / Dim Core Purple
    .byte $20, $B0, $40         //  5: Lab Green
    .byte $18, $2C, $68         //  6: Deep Lab Blue
    .byte $FF, $E8, $30         //  7: Splitter / Par Gold Yellow
    .byte $FF, $88, $18         //  8: Hazard Mine Orange
    .byte $78, $48, $20         //  9: Copper Brown
    .byte $FF, $78, $88         // 10: Laser Hot Core Pink/LtRed
    .byte $28, $30, $44         // 11: Subtle Grid Dark Grey
    .byte $6C, $78, $90         // 12: Steel Mid Grey
    .byte $30, $FF, $78         // 13: Lit Target Neon Green
    .byte $50, $90, $F0         // 14: Lab Bezel / Portal Blue
    .byte $C8, $D4, $E4         // 15: Fixed Mirror Silver Grey

// Chapters (5 x 10 levels = 50 levels)
chap_col_tbl:
    .byte COL_CYAN, COL_ORANGE, COL_YELLOW, COL_PURPLE, COL_LTGREEN
chap_bdr_tbl:
    .byte COL_BLUE, COL_BROWN, COL_DKGREY, COL_PURPLE, COL_GREEN

chap_name_lo: .byte <ch_n0, <ch_n1, <ch_n2, <ch_n3, <ch_n4
chap_name_hi: .byte >ch_n0, >ch_n1, >ch_n2, >ch_n3, >ch_n4
ch_n0: .text "CH 1: OPTICS BAY"; .byte 0
ch_n1: .text "CH 2: HAZARD CORE"; .byte 0
ch_n2: .text "CH 3: PRISM ARRAY"; .byte 0
ch_n3: .text "CH 4: WARP NEXUS"; .byte 0
ch_n4: .text "CH 5: MASTER LAB"; .byte 0

chap_hdr_lo: .byte <ch_h0, <ch_h1, <ch_h2, <ch_h3, <ch_h4
chap_hdr_hi: .byte >ch_h0, >ch_h1, >ch_h2, >ch_h3, >ch_h4
ch_h0: .text "[ 1: OPTICS BAY  ]"; .byte 0
ch_h1: .text "[ 2: HAZARD CORE ]"; .byte 0
ch_h2: .text "[ 3: PRISM ARRAY ]"; .byte 0
ch_h3: .text "[ 4: WARP NEXUS  ]"; .byte 0
ch_h4: .text "[ 5: MASTER LAB  ]"; .byte 0

chap_lcd_lo: .byte <ch_l0, <ch_l1, <ch_l2, <ch_l3, <ch_l4
chap_lcd_hi: .byte >ch_l0, >ch_l1, >ch_l2, >ch_l3, >ch_l4
ch_l0: .text "OPTICS BAY "; .byte 0
ch_l1: .text "HAZARD CORE"; .byte 0
ch_l2: .text "PRISM ARRAY"; .byte 0
ch_l3: .text "WARP NEXUS "; .byte 0
ch_l4: .text "MASTER LAB "; .byte 0

// Contextual Tile Names (Row 23)
tname_lo:
    .byte <tn_0, <tn_1, <tn_2, <tn_2, <tn_2, <tn_2, <tn_6, <tn_7
    .byte <tn_8, <tn_9, <tn_a, <tn_b, <tn_c, <tn_d, <tn_e, <tn_f
tname_hi:
    .byte >tn_0, >tn_1, >tn_2, >tn_2, >tn_2, >tn_2, >tn_6, >tn_7
    .byte >tn_8, >tn_9, >tn_a, >tn_b, >tn_c, >tn_d, >tn_e, >tn_f

tn_0: .text "EMPTY FLOOR"; .byte 0
tn_1: .text "BULKHEAD WALL"; .byte 0
tn_2: .text "LASER EMITTER"; .byte 0
tn_6: .text "MIRROR [/] SPC:ROT"; .byte 0
tn_7: .text "MIRROR ["; .byte $5C; .text "] SPC:ROT"; .byte 0
tn_8: .text "FIXED MIRROR [/]"; .byte 0
tn_9: .text "FIXED MIRROR ["; .byte $5C; .text "]"; .byte 0
tn_a: .text "SPLIT [/] SPC:ROT"; .byte 0
tn_b: .text "SPLIT ["; .byte $5C; .text "] SPC:ROT"; .byte 0
tn_c: .text "TARGET CORE (LIGHT)"; .byte 0
tn_d: .text "OVERLOAD MINE AVOID"; .byte 0
tn_e: .text "WARP PORTAL A"; .byte 0
tn_f: .text "WARP PORTAL B"; .byte 0

// UI & Serial Strings
str_ser_boot:
    .byte $0D, $0A
    .text "PRISM LAB (BE6502 RAM $0300) - Play on VIC Window! (Q to return)"
    .byte $0D, $0A, 0
str_ser_bye:
    .byte $0D, $0A
    .text "PRISM LAB exited cleanly."
    .byte $0D, $0A, 0

str_t_bn1:   .text "### ### #  ## # #  #    #  ## "
             .byte 0
str_t_bn2:   .text "##  ##  #  #  ###  #   ### ###"
             .byte 0
str_t_bn3:   .text "#   # # # ##  # #  ### # # ## "
             .byte 0
str_t_sub:   .text "50-LEVEL OPTICAL LASER PUZZLE"
             .byte 0
str_lg_mir:  .text "MIRROR (/ "; .byte $5C; .text ")"; .byte 0
str_lg_mir2: .text "SPC TO ROTATE"
             .byte 0
str_lg_spl:  .text "SPLITTER"
             .byte 0
str_lg_spl2: .text "SPLITS BEAM!"
             .byte 0
str_lg_tgt:  .text "TARGET CORE"
             .byte 0
str_lg_tgt2: .text "LIGHT ALL!"
             .byte 0
str_lg_min:  .text "OVERLOAD MINE"
             .byte 0
str_lg_min2: .text "DO NOT HIT!"
             .byte 0
str_lg_prt:  .text "PORTALS WARP BEAMS ACROSS WALLS!"
             .byte 0
str_t_sel:   .text "< START LEVEL: 01 >"
             .byte 0
str_bdg_ok:  .text "[OK]"
             .byte 0
str_bdg_par: .text "[PAR]"
             .byte 0
str_t_start: .text "PRESS [SPACE] TO PLAY!"
             .byte 0
str_t_ctl1:  .text "ARW/WASD:MOVE  TAB:NEXT  SPC:ROT"
             .byte 0
str_t_ctl2:  .text "R:RST  [/]:LVL  M:SFX  Q:MONITOR"
             .byte 0

str_hud_nm:  .text "PRISM LAB"
             .byte 0
str_hud_lv:  .text "LV:"
             .byte 0
str_hud_50:  .text "/50"
             .byte 0
str_hud_tg:  .text "TGT:"
             .byte 0
str_hud_mv:  .text "MOV:"
             .byte 0
str_hud_ctl: .text "ARW:MOV TAB:MIR SPC:ROT R:RST [/] Q:EXIT"
             .byte 0
str_par_lbl: .text "PAR:"
             .byte 0
str_sfx_on:  .text "SFX:ON"
             .byte 0
str_sfx_off: .text "SFX:--"
             .byte 0
str_ovl_b:   .text "*** OVERLOAD! ***"
             .byte 0
str_solved_b:.text "* CIRCUIT COMPLETE! *"
             .byte 0
str_next_prm:.text "SOLVED! PRESS [SPACE] FOR NEXT"
             .byte 0
str_par_prm: .text "* PAR BONUS! * [SPACE] FOR NEXT"
             .byte 0

str_vic1:    .text "*** ALL 50 LABS CLEARED! ***"
             .byte 0
str_vic2:    .text "MASTER OPTICAL ENGINEER RANK!"
             .byte 0
str_vic3:    .text "PRISM LAB CIRCUIT COMPLETE"
             .byte 0
str_vic_par: .text "PAR BADGES:   /50"
             .byte 0
str_vic_key: .text "PRESS [SPACE] FOR TITLE"
             .byte 0

str_lcd_t0:  .text "   PRISM LAB    "
             .byte 0
str_lcd_t1:  .text "  PRESS SPACE!  "
             .byte 0
str_lcd_ovl: .text "!! OVERLOAD !!  "
             .byte 0
str_lcd_clr: .text "* LAB CLEARED! *"
             .byte 0
str_lcd_par: .text "* PAR CLEARED! *"
             .byte 0
str_lcd_v0:  .text "  50/50 CLEAR!  "
             .byte 0
str_lcd_v1:  .text " OPTICS MASTER! "
             .byte 0

// ============================================================================
// Custom 8x8 Optical Charset ($80-$CB = 76 glyphs = 608 bytes)
// ============================================================================
charset_data:
    // $80 G_FLOOR: subtle 1px top-left alignment dot
    .byte $80, $00, $00, $00, $00, $00, $00, $00

    // $81 G_BEAM_HT: Horizontal laser top half (rows 6-7 lit, row 5 soft glow)
    .byte $00, $00, $00, $00, $00, $55, $FF, $FF
    // $82 G_BEAM_HB: Horizontal laser bottom half (rows 0-1 lit, row 2 soft glow)
    .byte $FF, $FF, $AA, $00, $00, $00, $00, $00

    // $83 G_BEAM_VL: Vertical laser left half (cols 6-7 lit, col 5 soft glow)
    .byte $07, $03, $07, $03, $07, $03, $07, $03
    // $84 G_BEAM_VR: Vertical laser right half (cols 0-1 lit, col 2 soft glow)
    .byte $C0, $E0, $C0, $E0, $C0, $E0, $C0, $E0

    // $85-$88 G_BEAM_X0..3: Crossing (+) laser intersection with bright flare
    .byte $03, $03, $03, $03, $07, $0F, $FF, $FF   // TL
    .byte $C0, $C0, $C0, $C0, $E0, $F0, $FF, $FF   // TR
    .byte $FF, $FF, $0F, $07, $03, $03, $03, $03   // BL
    .byte $FF, $FF, $F0, $E0, $C0, $C0, $C0, $C0   // BR

    // $89-$8C G_WALL0..3: Beveled Steel Bulkhead Wall with Corner Rivets
    .byte $FF, $80, $9F, $90, $80, $80, $80, $80   // TL
    .byte $FF, $01, $F9, $09, $01, $01, $01, $01   // TR
    .byte $80, $80, $80, $80, $90, $9F, $80, $FF   // BL
    .byte $01, $01, $01, $01, $09, $F9, $01, $FF   // BR

    // $8D-$90 G_EMIT_N0..3: Laser Emitter Pointing UP (North)
    .byte $03, $07, $0F, $1F, $3F, $7F, $7F, $7F   // TL
    .byte $C0, $E0, $F0, $F8, $FC, $FE, $FE, $FE   // TR
    .byte $7F, $73, $73, $73, $7F, $7F, $3F, $00   // BL
    .byte $FE, $CE, $CE, $CE, $FE, $FE, $FC, $00   // BR

    // $91-$94 G_EMIT_E0..3: Laser Emitter Pointing RIGHT (East)
    .byte $00, $7F, $FF, $F0, $F7, $F7, $FF, $FF   // TL
    .byte $00, $FC, $FE, $FF, $FF, $FF, $FF, $FF   // TR
    .byte $FF, $FF, $F7, $F7, $F0, $FF, $7F, $00   // BL
    .byte $FF, $FF, $FF, $FF, $FF, $FE, $FC, $00   // BR

    // $95-$98 G_EMIT_S0..3: Laser Emitter Pointing DOWN (South)
    .byte $00, $3F, $7F, $7F, $73, $73, $73, $7F   // TL
    .byte $00, $FC, $FE, $FE, $CE, $CE, $CE, $FE   // TR
    .byte $7F, $7F, $7F, $3F, $1F, $0F, $07, $03   // BL
    .byte $FE, $FE, $FE, $FC, $F8, $F0, $E0, $C0   // BR

    // $99-$9C G_EMIT_W0..3: Laser Emitter Pointing LEFT (West)
    .byte $00, $3F, $7F, $FF, $FF, $FF, $FF, $FF   // TL
    .byte $00, $FE, $FF, $0F, $EF, $EF, $FF, $FF   // TR
    .byte $FF, $FF, $FF, $FF, $FF, $7F, $3F, $00   // BL
    .byte $FF, $FF, $EF, $EF, $0F, $FF, $FE, $00   // BR

    // $9D-$A0 G_MIRF0..3: Rotatable Diagonal Mirror '/'
    .byte $00, $00, $00, $00, $00, $00, $01, $03   // TL
    .byte $00, $06, $0E, $1C, $38, $70, $E0, $C0   // TR
    .byte $07, $0E, $1C, $38, $70, $60, $00, $00   // BL
    .byte $80, $00, $00, $00, $00, $00, $00, $00   // BR

    // $A1-$A4 G_MIRB0..3: Rotatable Diagonal Mirror '\'
    .byte $00, $60, $70, $38, $1C, $0E, $07, $03   // TL
    .byte $00, $00, $00, $00, $00, $00, $80, $C0   // TR
    .byte $01, $00, $00, $00, $00, $00, $00, $00   // BL
    .byte $E0, $70, $38, $1C, $0E, $06, $00, $00   // BR

    // $A5-$A8 G_FIXF0..3: Bolted Fixed Mirror '/' (Corner Brackets!)
    .byte $E0, $C0, $80, $00, $00, $00, $01, $03   // TL
    .byte $07, $07, $0F, $1C, $38, $70, $E0, $C0   // TR
    .byte $07, $0E, $1C, $38, $70, $F0, $E0, $E0   // BL
    .byte $80, $00, $00, $00, $00, $01, $03, $07   // BR

    // $A9-$AC G_FIXB0..3: Bolted Fixed Mirror '\' (Corner Brackets!)
    .byte $E0, $E0, $F0, $38, $1C, $0E, $07, $03   // TL
    .byte $07, $03, $01, $00, $00, $00, $80, $C0   // TR
    .byte $01, $00, $00, $00, $00, $80, $C0, $E0   // BL
    .byte $E0, $70, $38, $1C, $0F, $07, $07, $07   // BR

    // $AD-$B0 G_SPLF0..3: Translucent Beam Splitter '/' (Dashed Glass + Diamond Core)
    .byte $00, $00, $00, $00, $00, $01, $03, $07   // TL
    .byte $00, $04, $0A, $14, $28, $50, $A0, $C0   // TR
    .byte $05, $0A, $14, $28, $50, $20, $00, $00   // BL
    .byte $E0, $C0, $80, $00, $00, $00, $00, $00   // BR

    // $B1-$B4 G_SPLB0..3: Translucent Beam Splitter '\' (Dashed Glass + Diamond Core)
    .byte $00, $20, $50, $28, $14, $0A, $05, $03   // TL
    .byte $00, $00, $00, $00, $00, $80, $C0, $E0   // TR
    .byte $07, $03, $01, $00, $00, $00, $00, $00   // BL
    .byte $C0, $A0, $50, $28, $14, $0A, $04, $00   // BR

    // $B5-$B8 G_TGT0..3: Unlit Target Core (Hollow Octagonal Socket)
    .byte $00, $07, $1F, $38, $70, $60, $61, $63   // TL
    .byte $00, $E0, $F8, $1C, $0E, $06, $86, $C6   // TR
    .byte $63, $61, $60, $70, $38, $1F, $07, $00   // BL
    .byte $C6, $86, $06, $0E, $1C, $F8, $E0, $00   // BR

    // $B9-$BC G_TGTL0..3: LIT Target Core (Glowing Energized Crystal!)
    .byte $01, $07, $1F, $3B, $77, $6F, $7F, $FF   // TL
    .byte $80, $E0, $F8, $DC, $EE, $F6, $FE, $FF   // TR
    .byte $FF, $7F, $6F, $77, $3B, $1F, $07, $01   // BL
    .byte $FF, $FE, $F6, $EE, $DC, $F8, $E0, $80   // BR

    // $BD-$C0 G_MINE0..3: Spiky Overload Hazard Mine (X-Core)
    .byte $00, $41, $23, $17, $0F, $1E, $3C, $7F   // TL
    .byte $00, $82, $C4, $E8, $F0, $78, $3C, $FE   // TR
    .byte $7F, $3C, $1E, $0F, $17, $23, $41, $00   // BL
    .byte $FE, $3C, $78, $F0, $E8, $C4, $82, $00   // BR

    // $C1-$C4 G_PORT0..3: Quantum Warp Portal (Concentric Vortex)
    .byte $00, $07, $1C, $33, $66, $4C, $59, $5B   // TL
    .byte $00, $E0, $38, $CC, $66, $32, $9A, $DA   // TR
    .byte $5B, $59, $4C, $66, $33, $1C, $07, $00   // BL
    .byte $DA, $9A, $32, $66, $CC, $38, $E0, $00   // BR

    // $C5 G_RETICLE: Hardware Sprite 0 (2x = 16x16 Crisp Corner Brackets!)
    .byte $E7, $81, $81, $00, $00, $81, $81, $E7

    // $C6-$CB Double-Line Lab Bezel Box-Drawing Glyphs
    .byte $00, $00, $FF, $00, $00, $FF, $00, $00   // $C6 ═
    .byte $24, $24, $24, $24, $24, $24, $24, $24   // $C7 ║
    .byte $00, $00, $3F, $20, $20, $27, $24, $24   // $C8 ╔
    .byte $00, $00, $FC, $04, $04, $E4, $24, $24   // $C9 ╗
    .byte $24, $24, $27, $20, $20, $3F, $00, $00   // $CA ╚
    .byte $24, $24, $E4, $04, $04, $FC, $00, $00   // $CB ╝

// ============================================================================
// 50 Solver-Verified Optical Levels (Embedded Below)
// ============================================================================
// ============================================================================
// PRISM LAB — 50 Solver-Verified Optical Levels (RLE + Sparse Encoded)
// Total packed level data: 2146 bytes + 100-byte pointer table
// ============================================================================
lvl_ptr_lo:
    .byte <lvl_00, <lvl_01, <lvl_02, <lvl_03, <lvl_04, <lvl_05, <lvl_06, <lvl_07, <lvl_08, <lvl_09
    .byte <lvl_10, <lvl_11, <lvl_12, <lvl_13, <lvl_14, <lvl_15, <lvl_16, <lvl_17, <lvl_18, <lvl_19
    .byte <lvl_20, <lvl_21, <lvl_22, <lvl_23, <lvl_24, <lvl_25, <lvl_26, <lvl_27, <lvl_28, <lvl_29
    .byte <lvl_30, <lvl_31, <lvl_32, <lvl_33, <lvl_34, <lvl_35, <lvl_36, <lvl_37, <lvl_38, <lvl_39
    .byte <lvl_40, <lvl_41, <lvl_42, <lvl_43, <lvl_44, <lvl_45, <lvl_46, <lvl_47, <lvl_48, <lvl_49
lvl_ptr_hi:
    .byte >lvl_00, >lvl_01, >lvl_02, >lvl_03, >lvl_04, >lvl_05, >lvl_06, >lvl_07, >lvl_08, >lvl_09
    .byte >lvl_10, >lvl_11, >lvl_12, >lvl_13, >lvl_14, >lvl_15, >lvl_16, >lvl_17, >lvl_18, >lvl_19
    .byte >lvl_20, >lvl_21, >lvl_22, >lvl_23, >lvl_24, >lvl_25, >lvl_26, >lvl_27, >lvl_28, >lvl_29
    .byte >lvl_30, >lvl_31, >lvl_32, >lvl_33, >lvl_34, >lvl_35, >lvl_36, >lvl_37, >lvl_38, >lvl_39
    .byte >lvl_40, >lvl_41, >lvl_42, >lvl_43, >lvl_44, >lvl_45, >lvl_46, >lvl_47, >lvl_48, >lvl_49

lvl_00: // Level 01 (par=1, 17B)
    .byte $01, $FE, $04, $09, $FE, $94, $09, $FD, $2C, $06, $19, $0C, $51, $03, $59, $07
    .byte $FF
lvl_01: // Level 02 (par=3, 20B)
    .byte $03, $FE, $51, $04, $FD, $09, $06, $21, $03, $26, $06, $2D, $0C, $76, $06, $7A
    .byte $0C, $7D, $07, $FF
lvl_02: // Level 03 (par=4, 21B)
    .byte $04, $FD, $48, $03, $25, $07, $28, $0C, $2B, $06, $7B, $06, $7E, $0C, $81, $03
    .byte $85, $07, $8B, $01, $FF
lvl_03: // Level 04 (par=2, 23B)
    .byte $02, $FD, $21, $03, $19, $01, $1A, $01, $32, $06, $3A, $07, $3B, $0C, $3E, $07
    .byte $7A, $06, $7D, $0C, $7F, $05, $FF
lvl_04: // Level 05 (par=2, 27B)
    .byte $02, $FE, $7C, $03, $14, $07, $15, $07, $1C, $06, $35, $0C, $3C, $0C, $4C, $06
    .byte $4E, $07, $4F, $01, $73, $01, $83, $01, $95, $02, $FF
lvl_05: // Level 06 (par=4, 24B)
    .byte $04, $FE, $5A, $05, $FD, $31, $03, $24, $07, $28, $07, $74, $06, $76, $0C, $7A
    .byte $06, $98, $02, $9A, $06, $9D, $0C, $FF
lvl_06: // Level 07 (par=6, 29B)
    .byte $06, $FE, $1A, $05, $FE, $24, $05, $FD, $45, $04, $10, $03, $13, $06, $32, $0C
    .byte $34, $06, $43, $0C, $51, $07, $53, $07, $71, $06, $74, $07, $FF
lvl_07: // Level 08 (par=5, 28B)
    .byte $05, $FE, $1D, $03, $FE, $3A, $04, $05, $04, $11, $07, $17, $06, $41, $0C, $42
    .byte $0C, $47, $07, $51, $06, $55, $07, $68, $01, $78, $01, $FF
lvl_08: // Level 09 (par=4, 38B)
    .byte $04, $FD, $56, $03, $FD, $18, $03, $06, $04, $19, $01, $1B, $07, $24, $07, $26
    .byte $06, $29, $07, $2B, $06, $37, $01, $59, $0C, $5B, $07, $5D, $0C, $84, $06, $88
    .byte $0C, $89, $06, $96, $01, $FF
lvl_09: // Level 10 (par=5, 38B)
    .byte $05, $FD, $22, $04, $FD, $24, $03, $1A, $0C, $1E, $06, $2B, $01, $3B, $01, $54
    .byte $06, $5B, $06, $5C, $07, $5E, $07, $64, $0C, $7A, $01, $7D, $01, $84, $06, $8A
    .byte $0C, $8C, $06, $9B, $02, $FF
lvl_10: // Level 11 (par=4, 39B)
    .byte $04, $FE, $59, $03, $FD, $12, $03, $FD, $69, $03, $08, $04, $13, $07, $1D, $06
    .byte $1F, $06, $28, $0C, $37, $0D, $38, $07, $3D, $07, $47, $0D, $4D, $07, $4F, $07
    .byte $6D, $0C, $88, $01, $98, $01, $FF
lvl_11: // Level 12 (par=5, 45B)
    .byte $05, $FE, $39, $03, $FD, $61, $03, $FD, $14, $04, $07, $04, $08, $0D, $18, $07
    .byte $1E, $06, $1F, $0D, $28, $0C, $3D, $01, $47, $0C, $4C, $0C, $57, $06, $5E, $07
    .byte $68, $07, $6C, $07, $6E, $0D, $7C, $0D, $8C, $01, $9C, $01, $FF
lvl_12: // Level 13 (par=4, 43B)
    .byte $04, $FD, $4C, $05, $02, $04, $19, $0C, $1B, $06, $1C, $0D, $23, $01, $24, $01
    .byte $2B, $0C, $43, $01, $44, $01, $46, $01, $47, $07, $4B, $08, $56, $01, $60, $0D
    .byte $61, $06, $62, $06, $67, $07, $76, $01, $77, $0D, $FF
lvl_13: // Level 14 (par=5, 34B)
    .byte $05, $FE, $41, $03, $FE, $5D, $03, $30, $03, $34, $06, $3C, $0D, $45, $0C, $50
    .byte $0D, $54, $06, $5C, $06, $6C, $0C, $6D, $01, $6E, $01, $85, $06, $8A, $0C, $8C
    .byte $07, $FF
lvl_14: // Level 15 (par=4, 39B)
    .byte $04, $FE, $8D, $03, $FD, $2A, $04, $FD, $5B, $05, $01, $04, $03, $0D, $05, $07
    .byte $08, $06, $20, $0D, $21, $07, $23, $0C, $25, $07, $27, $0C, $28, $07, $29, $0D
    .byte $68, $01, $69, $01, $9D, $01, $FF
lvl_15: // Level 16 (par=4, 35B)
    .byte $04, $FE, $43, $03, $10, $03, $13, $0C, $16, $06, $2B, $07, $36, $0C, $50, $0D
    .byte $56, $06, $5A, $09, $76, $07, $7A, $07, $7B, $07, $7C, $0D, $82, $01, $92, $01
    .byte $96, $0C, $FF
lvl_16: // Level 17 (par=5, 39B)
    .byte $05, $FD, $5C, $03, $12, $01, $13, $01, $23, $07, $25, $07, $2B, $0D, $45, $06
    .byte $48, $0C, $49, $06, $4C, $06, $71, $07, $73, $07, $75, $0D, $89, $07, $8A, $0C
    .byte $8F, $05, $91, $07, $94, $0C, $FF
lvl_17: // Level 18 (par=5, 43B)
    .byte $05, $FD, $4A, $04, $24, $08, $2B, $06, $2C, $07, $2D, $0D, $31, $0D, $35, $07
    .byte $37, $09, $3E, $01, $3F, $01, $44, $0C, $4B, $0C, $75, $0C, $80, $03, $82, $0C
    .byte $85, $07, $86, $06, $87, $06, $8B, $07, $9B, $0D, $FF
lvl_18: // Level 19 (par=5, 40B)
    .byte $05, $FE, $1B, $04, $FE, $61, $04, $0A, $0C, $2A, $09, $2D, $0C, $2E, $06, $2F
    .byte $0D, $48, $07, $4A, $07, $4B, $0D, $4C, $07, $4E, $08, $68, $0C, $80, $0D, $88
    .byte $06, $8C, $07, $9A, $02, $9C, $0D, $FF
lvl_19: // Level 20 (par=7, 39B)
    .byte $07, $FE, $4A, $03, $FE, $78, $06, $FD, $27, $04, $02, $0D, $03, $07, $05, $0C
    .byte $06, $06, $12, $07, $14, $06, $20, $07, $21, $0C, $23, $07, $26, $0C, $43, $0D
    .byte $50, $06, $52, $08, $94, $02, $FF
lvl_20: // Level 21 (par=3, 32B)
    .byte $03, $FE, $27, $03, $FD, $22, $04, $06, $04, $19, $01, $25, $01, $46, $0A, $48
    .byte $06, $5B, $01, $64, $06, $66, $06, $68, $07, $6D, $06, $84, $0C, $8D, $0C, $FF
lvl_21: // Level 22 (par=5, 44B)
    .byte $05, $12, $07, $14, $06, $1B, $07, $1D, $0C, $1E, $06, $28, $01, $29, $01, $34
    .byte $06, $38, $0A, $39, $0C, $3F, $05, $49, $01, $4A, $01, $52, $0C, $5E, $0C, $79
    .byte $01, $7A, $01, $84, $01, $85, $01, $88, $06, $8E, $06, $FF
lvl_22: // Level 23 (par=3, 31B)
    .byte $03, $FD, $3E, $03, $17, $07, $19, $0C, $1B, $06, $2B, $0C, $32, $01, $42, $01
    .byte $47, $0C, $7B, $0B, $7D, $0C, $7E, $06, $9B, $02, $9C, $06, $9E, $07, $FF
lvl_23: // Level 24 (par=6, 37B)
    .byte $06, $FE, $86, $03, $09, $04, $2B, $06, $2D, $06, $39, $0C, $3B, $0C, $3C, $0D
    .byte $59, $0A, $5C, $06, $6E, $0D, $7C, $06, $7E, $06, $89, $07, $8B, $07, $9B, $0C
    .byte $9D, $0C, $9E, $07, $FF
lvl_24: // Level 25 (par=7, 49B)
    .byte $07, $FD, $34, $04, $21, $0D, $26, $07, $28, $09, $2C, $07, $2E, $06, $39, $01
    .byte $48, $0C, $49, $01, $4A, $07, $4E, $07, $4F, $0D, $56, $0C, $5B, $0D, $5C, $0A
    .byte $5E, $07, $6A, $0C, $6C, $0C, $86, $06, $8E, $07, $8F, $01, $9C, $02, $9D, $01
    .byte $FF
lvl_25: // Level 26 (par=5, 38B)
    .byte $05, $0C, $04, $11, $0D, $21, $07, $27, $06, $47, $06, $48, $0C, $4C, $0A, $4F
    .byte $0D, $57, $01, $58, $01, $67, $08, $6B, $0C, $6C, $07, $71, $09, $73, $0C, $76
    .byte $0C, $81, $0C, $87, $07, $FF
lvl_26: // Level 27 (par=5, 45B)
    .byte $05, $FD, $64, $03, $FD, $78, $03, $FD, $7A, $03, $14, $06, $17, $0B, $1F, $05
    .byte $2E, $0D, $34, $0C, $3C, $07, $3E, $06, $44, $09, $46, $06, $47, $0C, $54, $0D
    .byte $57, $06, $5C, $08, $66, $0C, $6E, $0C, $82, $01, $92, $01, $FF
lvl_27: // Level 28 (par=5, 53B)
    .byte $05, $FE, $25, $06, $FE, $69, $03, $FE, $8C, $04, $35, $0D, $3A, $01, $40, $03
    .byte $42, $0C, $43, $0C, $45, $0B, $48, $06, $4A, $01, $56, $06, $5A, $0D, $62, $0C
    .byte $63, $07, $65, $07, $67, $01, $68, $0C, $72, $09, $78, $07, $83, $09, $85, $0C
    .byte $86, $06, $94, $01, $FF
lvl_28: // Level 29 (par=5, 53B)
    .byte $05, $FE, $1D, $03, $FE, $43, $03, $FE, $77, $05, $0B, $04, $21, $0D, $2B, $0B
    .byte $2D, $09, $2F, $0D, $47, $01, $56, $0C, $5B, $0C, $68, $0D, $6B, $07, $6E, $06
    .byte $76, $0C, $7C, $0C, $7D, $06, $7F, $06, $86, $07, $8E, $08, $96, $0D, $9C, $06
    .byte $9E, $0C, $9F, $07, $FF
lvl_29: // Level 30 (par=6, 47B)
    .byte $06, $FD, $16, $04, $0D, $04, $18, $0C, $38, $06, $3B, $06, $3C, $0D, $3D, $0C
    .byte $48, $01, $49, $08, $4B, $06, $4D, $0B, $4F, $06, $5F, $0C, $69, $09, $6B, $0C
    .byte $6D, $07, $7B, $06, $7D, $0C, $7F, $07, $8B, $0D, $8D, $0D, $8F, $0D, $FF
lvl_30: // Level 31 (par=3, 30B)
    .byte $03, $FD, $73, $03, $FD, $19, $03, $21, $0C, $51, $06, $54, $06, $60, $0F, $62
    .byte $0E, $77, $0E, $7A, $0C, $7F, $05, $84, $06, $8C, $0F, $94, $01, $FF
lvl_31: // Level 32 (par=4, 40B)
    .byte $04, $0E, $04, $27, $07, $31, $06, $32, $06, $34, $0C, $37, $06, $38, $0E, $41
    .byte $01, $43, $01, $4E, $0C, $64, $01, $74, $01, $77, $06, $7A, $0C, $7E, $0E, $82
    .byte $06, $88, $07, $92, $01, $94, $01, $FF
lvl_32: // Level 33 (par=3, 44B)
    .byte $03, $0E, $04, $10, $0D, $11, $07, $13, $0C, $14, $06, $25, $0E, $2A, $0F, $35
    .byte $0C, $3E, $0E, $41, $0F, $49, $01, $4B, $01, $54, $0C, $62, $01, $63, $01, $6A
    .byte $0C, $70, $0D, $75, $07, $7A, $07, $8A, $06, $8D, $06, $FF
lvl_33: // Level 34 (par=4, 42B)
    .byte $04, $0B, $0D, $10, $03, $14, $0C, $15, $0E, $1B, $06, $24, $0D, $25, $07, $2B
    .byte $06, $35, $0C, $51, $0E, $52, $0C, $55, $07, $57, $0F, $66, $01, $6B, $0C, $85
    .byte $0F, $8B, $07, $8C, $0D, $8D, $01, $8E, $01, $FF
lvl_34: // Level 35 (par=4, 56B)
    .byte $04, $25, $0F, $27, $06, $28, $0D, $29, $01, $39, $01, $3A, $06, $3B, $07, $3D
    .byte $06, $4C, $07, $4E, $07, $57, $09, $59, $06, $5B, $0C, $5E, $0C, $64, $0E, $6C
    .byte $0C, $73, $0C, $78, $0F, $7A, $01, $7B, $06, $7E, $06, $89, $0E, $8A, $01, $8B
    .byte $01, $94, $02, $9C, $02, $9D, $0D, $FF
lvl_35: // Level 36 (par=4, 44B)
    .byte $04, $FE, $59, $03, $FD, $21, $04, $03, $04, $10, $03, $13, $0C, $14, $0E, $2D
    .byte $01, $2E, $0F, $3B, $0E, $3E, $06, $4D, $01, $5E, $0C, $66, $0D, $73, $0F, $76
    .byte $07, $7E, $07, $7F, $01, $94, $0D, $96, $06, $99, $0C, $FF
lvl_36: // Level 37 (par=6, 52B)
    .byte $06, $0D, $0D, $1C, $0D, $21, $08, $28, $06, $3B, $08, $3D, $07, $44, $01, $47
    .byte $0F, $4F, $05, $54, $01, $58, $0C, $68, $06, $6A, $0C, $6C, $06, $6D, $06, $6F
    .byte $0C, $71, $06, $73, $0C, $74, $0E, $7B, $06, $7D, $0F, $81, $07, $8C, $0C, $8D
    .byte $0E, $8F, $05, $FF
lvl_37: // Level 38 (par=7, 56B)
    .byte $07, $02, $04, $10, $0D, $12, $0C, $13, $07, $18, $09, $1A, $0C, $1E, $06, $1F
    .byte $01, $32, $0E, $4C, $0E, $4E, $0C, $55, $0D, $5B, $0F, $63, $0F, $65, $06, $68
    .byte $0B, $69, $0D, $6B, $0C, $6C, $0C, $79, $01, $7A, $01, $7C, $06, $7E, $07, $86
    .byte $0D, $88, $06, $8B, $06, $8F, $05, $FF
lvl_38: // Level 39 (par=5, 61B)
    .byte $05, $FD, $74, $03, $16, $01, $17, $01, $22, $01, $25, $0C, $29, $0C, $32, $01
    .byte $40, $03, $47, $0F, $57, $0D, $5D, $0E, $5F, $06, $63, $0F, $65, $0C, $67, $0B
    .byte $69, $07, $6A, $07, $6D, $0C, $70, $03, $72, $0E, $83, $01, $85, $07, $87, $07
    .byte $88, $07, $8A, $0B, $8B, $0C, $8F, $07, $93, $01, $9A, $0D, $FF
lvl_39: // Level 40 (par=6, 54B)
    .byte $06, $FE, $18, $04, $FE, $85, $03, $01, $04, $1C, $07, $1E, $09, $3C, $0C, $3E
    .byte $0C, $41, $0E, $46, $0D, $48, $07, $4B, $0C, $4D, $0C, $54, $0D, $64, $07, $68
    .byte $0B, $6A, $0E, $79, $0F, $7E, $0C, $7F, $05, $84, $08, $88, $06, $8A, $07, $8B
    .byte $07, $8C, $06, $8E, $0F, $FF
lvl_40: // Level 41 (par=4, 46B)
    .byte $04, $FD, $45, $03, $FD, $3E, $03, $03, $0D, $05, $06, $08, $0C, $18, $06, $25
    .byte $09, $28, $0B, $2B, $0F, $35, $0F, $39, $0E, $47, $07, $4B, $06, $4C, $0D, $67
    .byte $0C, $87, $0C, $88, $06, $8A, $0C, $8B, $08, $8C, $0E, $8F, $05, $FF
lvl_41: // Level 42 (par=4, 43B)
    .byte $04, $FE, $4D, $03, $01, $0D, $04, $0D, $11, $07, $14, $0B, $18, $0C, $1B, $06
    .byte $2C, $0F, $31, $0C, $34, $0F, $3B, $0E, $46, $0E, $56, $0C, $58, $06, $59, $0C
    .byte $5C, $08, $81, $09, $88, $0C, $96, $02, $98, $0D, $FF
lvl_42: // Level 43 (par=4, 52B)
    .byte $04, $0B, $07, $0E, $06, $10, $08, $12, $0F, $20, $0C, $23, $0C, $29, $0F, $2E
    .byte $0B, $2F, $0D, $37, $0C, $38, $0C, $3B, $06, $3D, $0D, $40, $06, $42, $0C, $43
    .byte $07, $4E, $0E, $6B, $0E, $73, $07, $83, $0D, $84, $01, $86, $01, $94, $01, $96
    .byte $01, $9B, $02, $FF
lvl_43: // Level 44 (par=4, 65B)
    .byte $04, $FD, $4E, $03, $03, $07, $04, $0C, $06, $09, $14, $0D, $20, $03, $21, $0C
    .byte $24, $0B, $26, $07, $27, $0E, $2F, $05, $30, $0D, $31, $07, $34, $0C, $43, $06
    .byte $4A, $0D, $51, $07, $53, $0C, $56, $07, $57, $01, $58, $01, $61, $0F, $62, $0C
    .byte $65, $0E, $73, $01, $74, $06, $76, $07, $86, $09, $8C, $0F, $96, $01, $9C, $0D
    .byte $FF
lvl_44: // Level 45 (par=5, 60B)
    .byte $05, $FE, $4C, $03, $FD, $3A, $03, $16, $01, $21, $07, $27, $0C, $32, $0E, $36
    .byte $06, $41, $07, $43, $09, $48, $0D, $55, $01, $57, $01, $60, $03, $62, $0C, $63
    .byte $0A, $6B, $0F, $71, $0D, $73, $0D, $74, $0F, $76, $09, $78, $06, $7B, $0C, $80
    .byte $03, $83, $0C, $86, $0E, $93, $0D, $98, $06, $9B, $07, $FF
lvl_45: // Level 46 (par=5, 68B)
    .byte $05, $FE, $62, $03, $FD, $29, $05, $0D, $0D, $12, $01, $13, $0F, $16, $0C, $18
    .byte $07, $19, $0D, $1A, $06, $1D, $07, $22, $08, $25, $06, $2A, $0C, $2C, $01, $3C
    .byte $01, $42, $0C, $4B, $07, $52, $06, $54, $0F, $5A, $0B, $5E, $06, $66, $01, $76
    .byte $0E, $7E, $0C, $88, $0C, $8A, $0E, $8B, $06, $8E, $07, $8F, $0D, $96, $02, $98
    .byte $02, $9B, $0D, $FF
lvl_46: // Level 47 (par=5, 56B)
    .byte $05, $FD, $69, $04, $FD, $2B, $03, $0A, $04, $17, $07, $1C, $09, $1E, $06, $23
    .byte $0D, $2A, $0E, $31, $0F, $34, $01, $35, $01, $3C, $06, $3E, $0B, $46, $0C, $55
    .byte $0E, $57, $06, $59, $0C, $5A, $0C, $71, $06, $73, $07, $75, $0F, $76, $0C, $92
    .byte $0D, $93, $07, $96, $07, $9E, $02, $FF
lvl_47: // Level 48 (par=5, 72B)
    .byte $05, $FD, $2C, $04, $FD, $7E, $03, $08, $0D, $0B, $04, $12, $07, $14, $0C, $15
    .byte $07, $18, $0A, $19, $0C, $1B, $0C, $22, $0C, $31, $08, $35, $07, $36, $0C, $38
    .byte $07, $3B, $0E, $42, $0F, $43, $0E, $47, $0F, $56, $01, $58, $01, $59, $01, $60
    .byte $07, $71, $09, $73, $0A, $78, $0D, $7A, $0D, $7B, $01, $8B, $01, $90, $07, $91
    .byte $0C, $93, $06, $96, $0D, $97, $02, $FF
lvl_48: // Level 49 (par=6, 58B)
    .byte $06, $0F, $06, $10, $03, $11, $0C, $16, $0A, $1B, $06, $2D, $06, $2F, $0A, $36
    .byte $0C, $38, $0C, $3B, $07, $3E, $0D, $3F, $0C, $42, $01, $43, $01, $44, $0E, $45
    .byte $01, $5D, $07, $5F, $07, $63, $0F, $67, $08, $6B, $01, $70, $0D, $74, $0C, $76
    .byte $06, $79, $0C, $7B, $0F, $7D, $0E, $94, $02, $FF
lvl_49: // Level 50 (par=6, 57B)
    .byte $06, $FE, $2C, $03, $01, $04, $08, $04, $10, $0D, $18, $0C, $20, $07, $22, $07
    .byte $23, $0D, $31, $0E, $40, $0C, $42, $06, $48, $0B, $49, $01, $4A, $01, $50, $09
    .byte $58, $06, $62, $0F, $63, $0C, $66, $07, $69, $0E, $78, $0C, $81, $0D, $82, $06
    .byte $86, $07, $88, $0F, $89, $08, $98, $0D, $FF

// ============================================================================
// Uninitialized Runtime BSS Buffers (Located right after binary in User RAM)
// ============================================================================
prog_end:
.label GRID_MAP    = prog_end
.label BEAM_VIS    = GRID_MAP + GRID_CELLS
.label BEAM_DRW    = BEAM_VIS + GRID_CELLS
.label RAY_Q_IDX   = BEAM_DRW + GRID_CELLS
.label RAY_Q_DIR   = RAY_Q_IDX + 64
.label lvl_done    = RAY_Q_DIR + 64
.label sav_zp      = lvl_done + NUM_LEVELS
.label sav_palette = sav_zp + 48
.label sav_ctrl    = sav_palette + 48
.label sav_border  = sav_ctrl + 1
.label sav_bg      = sav_border + 1
.label sav_fg      = sav_bg + 1
.label bss_end     = sav_fg + 1
