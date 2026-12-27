
*=$0000

        lda #$ff
        sta $6002

        lda #$55
        sta $6000

        lda #$aa
        sta $6000
        
        jmp $8005

*=$7ffc
.byte $00, $80, $00, $80

