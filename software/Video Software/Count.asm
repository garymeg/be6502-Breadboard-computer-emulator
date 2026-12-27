.file [name="%o.bin", type="bin", segments="ROM"]

.segmentdef ROM [min=$8000, max=$ffff, fill, fillByte=$ea]
.segment ROM

*=$8000 "Code"

        lda #$ff
        sta $6002

        ldx #$ff

        inx
        stx $6000
        
        jmp $8007



*=$fffa "Reset IRQ Vector and NMI Vectors"
.byte $00, $00 
.byte $00, $80
.byte $00, $80

