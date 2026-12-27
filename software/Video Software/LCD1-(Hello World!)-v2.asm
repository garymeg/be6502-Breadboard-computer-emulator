.file [name="%o.bin", type="bin", segments="ROM"]

.segmentdef ROM [min=$8000, max=$ffff, fill, fillByte=$ea]
.segment ROM
.encoding "ascii"


.const PORTB = $6000
.const PORTA = $6001
.const DDRB = $6002
.const DDRA = $6003


.const E = %10000000
.const RW = %01000000
.const RS = %00100000

.pc=$8000 "Code"
// set 
        ldx #$ff
        txs

        lda #%11111111                  // Set all PORTB pins as output
        sta DDRB
        
        lda #%11100000                  // Set upper 3 bits of PORTA as output  
        sta DDRA

        lda #%00111000                   // Set 8bit mode, 2-line display, 5x7 dots
        jsr LCD_Instruction

        lda #%00001111                   // Set display on, cursor on, blink on
        jsr LCD_Instruction

        lda #%00000110                   // Set increment position, scroll off
        jsr LCD_Instruction
        
        lda #%00000001                   // Clear display
        jsr LCD_Instruction

        lda #'H'
        jsr LCD_send_char
        lda #'e'
        jsr LCD_send_char
        lda #'l'
        jsr LCD_send_char
        lda #'l'
        jsr LCD_send_char
        lda #'o'
        jsr LCD_send_char
        lda #' '
        jsr LCD_send_char
        lda #'W'
        jsr LCD_send_char
        lda #'o'
        jsr LCD_send_char
        lda #'r'
        jsr LCD_send_char
        lda #'l'
        jsr LCD_send_char
        lda #'d'
        jsr LCD_send_char
        lda #'!'
        jsr LCD_send_char
 



loop:
        jmp loop


LCD_Instruction:
        sta PORTB       
        lda #$0                          // Clear PORTA
        sta PORTA
        lda #E                           // Set Enable high
        sta PORTA
        lda #$0                          // Clear PORTA
        sta PORTA
        rts
LCD_send_char:
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA
        rts
LCD_Wait:
        lda #$0
        sta DDRB
        lda #RW
        sta PORTA
        lda #(RW | E)                    // Set RW high and Enable high
        sta PORTA
        lda PORTB                         // Clear Enable (keep RW high)
        bmi LCD_Wait

        lda #%11111111
        sta DDRB
        rts


.pc=$fffa "Reset IRQ Vector and NMI Vectors"
.byte $00, $00 
.byte $00, $80
.byte $00, $80

