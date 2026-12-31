# Project Rules: 6502 Assembly & Python Tooling

## Assemblers & Syntax
- **Primary:** KickAssembler (`java -jar KickAss.jar main.asm`). Use KickAssembler syntax (`*=$0301`,`.const`, `.var`, `.label`, `.macro`, `.pseudopc`, KickAss math/scripting). Do NOT use ca65/ACME directives (`.segment`, `!byte`, `.proc`).

- **6502 Discipline:** Always comment clobbered registers (`A`, `X`, `Y`) and flags (`C`, `Z`, `N`, `V`) on subroutines. Explicitly call out zero-page allocations (`$02–$FF`) and page-boundary crossings in timing-critical loops.

## Python Tooling
- Use Python 3 for lookup tables, charset/sprite converters, and test harnesses.
- Run `pytest` after modifying any Python generator or verification script.

## Verification Loop
- After editing `.asm` files, always assemble via terminal and confirm zero errors/warnings before finishing.
- Do not modify binary assets directly; regenerate them via their Python build scripts.


## Basic Loader stub example
- include in any software assembly files a basic loader stub
example
```
.cpu _65c02
.encoding "ascii"
#import "../asm/be6502_kernal.asm"
.file [name="<filename>", type="bin", segments="CODE"]
.segmentdef CODE [start=$0301]
.segment CODE
*=$0301 "<game title>"
.word next_line
.word 10
.byte $C5               // CALL keyword token
.text toIntString(main) // Decimal ASCII address ("49152")
.byte 0
next_line:
.word 0

main:
    start of program code

```