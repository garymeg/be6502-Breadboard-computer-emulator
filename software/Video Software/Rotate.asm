.file [name="%o.bin", type="bin", segments="ROM"]

.segmentdef ROM [min=$8000, max=$ffff, fill, fillByte=$ea]
.segment ROM

.pc=$8000 "Code"

        lda #$ff
        sta $6002

        lda #$05

        rol
        sta $6000
        
        jmp $8007



.pc=$fffa "Reset IRQ Vector and NMI Vectors"
.byte $00, $00 
.byte $00, $80
.byte $00, $80

