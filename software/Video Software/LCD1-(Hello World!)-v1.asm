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
        lda #%11111111                  // Set all PORTB pins as output
        sta DDRB
        lda #%11100000                  // Set upper 3 bits of PORTA as output  
        sta DDRA

        lda %00111000                   // Set 8bit mode, 2-line display, 5x7 dots
        sta PORTB       
        lda #$0                          // Clear PORTA
        sta PORTA
        lda #E                           // Set Enable high
        sta PORTA
        lda #$0                          // Clear PORTA
        sta PORTA

        lda %00001111                   // Set display on, cursor on, blink on
        sta PORTB       
        lda #$0                          // Clear PORTA
        sta PORTA
        lda #E                           // Set Enable high       
        sta PORTA
        lda #$0                          // clear all PORTA pins low
        sta PORTA

        lda %00000110                   // Set increment position, scroll off
        sta PORTB       
        lda #$0                          // Clear PORTA  
        sta PORTA
        lda #E                           // Set Enable high      
        sta PORTA
        lda #$0                          // Clear PORTA
        sta PORTA

        lda #'H'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'e'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'l'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'l'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'o'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #' '
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'W'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'o'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'r'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'l'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'d'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA

       lda #'!'
        sta PORTB                       // Output character to PORTB
        lda #RS                          // Set RS high for data register
        sta PORTA                       // Output RS to PORTA

        lda #(RS | E)                    // Set RS high for data register
        sta PORTA                       // Output RS to PORTA
        lda #RS                          // Clear Enable (keep RS high)
        sta PORTA


loop:
        jmp loop

.pc=$fffa "Reset IRQ Vector and NMI Vectors"
.byte $00, $00 
.byte $00, $80
.byte $00, $80

