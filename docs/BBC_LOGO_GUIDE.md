# BE6502 BBC Logo User Guide (`roms/bbc_logo.bin`)

A standalone **32 KB 6502 BBC Logo ROM** written in KickAssembler ([`roms/bbc_logo.asm`](../roms/bbc_logo.asm) → [`roms/bbc_logo.bin`](../roms/bbc_logo.bin)) featuring **true `320 × 200` 16-color Hi-Res turtle graphics** (zero color clash), an 8-direction hardware turtle sprite, recursive procedures with local parameters, expressions, MOS 6581 SID sound, and live HD44780 LCD telemetry.

---

## 1. Loading & Running BBC Logo

1. Launch the emulator (`python main.py`).
2. On the **Serial Console** top menu bar, click **`ROM` → `Load Custom ROM...`** and select `roms/bbc_logo.bin`.
   *(Or launch directly from the command line: `python main.py --rom roms/bbc_logo.bin`.)*
3. You'll hear a two-tone SID startup chime, the **VIC Display** opens a crisp `320 × 200` black canvas with a green triangular turtle at center `(0, 0)` pointing North, the **HD44780 LCD** shows `BBC LOGO  H:000` / `X:+000Y:+000C:01`, and the **Serial Console** displays:
   ```text
   BE6502 BBC LOGO V1.1
   16K RAM - 320x200 16-COL HI-RES TURTLE + 6581 SID
   TYPE HELP FOR COMMANDS, DEMO FOR SHOWCASE

   ?
   ```
4. Type `DEMO` and press **Enter** to see a full `320 × 200` 36-petal rainbow spirograph + golden 5-point star!

* **Interrupt / Break:** Press **`Ctrl+C`**, **`ESC`**, or **`F9` (NMI)** at any time to stop a running `REPEAT` or recursive procedure cleanly and return to `? `.
* **Case-insensitive:** Commands, variable names, and procedure names are case-insensitive.
* **Comments:** Anything after `;` on a line is ignored.

---

## 2. Coordinate System & Color Palette

### `320 × 200` Turtle Coordinates
* **Origin `(0, 0)`:** Center of the VIC screen (pixel `160, 100`).
* **X-axis (`XCOR`):** `-160` (left edge) to `+159` (right edge).
* **Y-axis (`YCOR`):** `-99` (bottom edge) to `+100` (top edge; `+Y` is **UP**).
* **Heading (`HEADING`):** `0°` = North (up), `90°` = East (right), `180°` = South (down), `270°` = West (left). Angles wrap modulo `360°`.
* **Edge Behavior:** Default is **`WRAP`** (toroidal screen wrap). Use **`FENCE`** to clamp the turtle at the screen borders.

### 16-Color VIC Palette (`PC`, `BG`, `BORDER`)
| # | Color | # | Color | # | Color | # | Color |
| :-: | :--- | :-: | :--- | :-: | :--- | :-: | :--- |
| `0` | Black | `4` | Purple | `8` | Orange | `12` | Medium Grey |
| `1` | White *(default pen)* | `5` | Green | `9` | Brown | `13` | Light Green *(turtle)* |
| `2` | Red | `6` | Blue *(default border)* | `10` | Light Red | `14` | Light Blue |
| `3` | Cyan | `7` | Yellow | `11` | Dark Grey | `15` | Light Grey |

*(Each pixel in `320 × 200` Hi-Res mode stores its own independent 4-bit color — overlapping lines of different colors never clash!)*

---

## 3. Complete Command Reference

### Turtle Movement
| Command | Aliases | Description | Example |
| :--- | :--- | :--- | :--- |
| `FD n` | `FORWARD n` | Move forward `n` pixels (supports negative `n`) | `FD 60` |
| `BK n` | `BACK n` | Move backward `n` pixels | `BK 30` |
| `RT n` | `RIGHT n` | Turn clockwise `n` degrees | `RT 90` |
| `LT n` | `LEFT n` | Turn counter-clockwise `n` degrees | `LT 45` |
| `HOME` | — | Move to `(0, 0)` heading `0°` (draws line if pen is down) | `HOME` |
| `SETXY x y` | — | Move directly to `(x, y)` (draws line if pen is down) | `SETXY -100 50` |
| `SETPOS [x y]` | — | Same as `SETXY` using BBC Logo bracket list syntax | `SETPOS [80 -40]` |
| `SETX x` | — | Move horizontally to `X = x` | `SETX 0` |
| `SETY y` | — | Move vertically to `Y = y` | `SETY 50` |
| `SETH n` | `SETHEADING n` | Set absolute heading in degrees (`0..359`) | `SETH 180` |
| `WRAP` | — | Wrap turtle around opposite screen edges *(default)* | `WRAP` |
| `FENCE` | — | Stop/clamp turtle at screen boundaries | `FENCE` |

### Pen, Color & Screen Control
| Command | Aliases | Description | Example |
| :--- | :--- | :--- | :--- |
| `PU` | `PENUP` | Lift pen (move without drawing) | `PU FD 40 PD` |
| `PD` | `PENDOWN` | Lower pen to draw in current pen color *(default)* | `PD` |
| `PE` | `PENERASE` | Erase mode — moving paints pixels back to `BG` color | `PE BK 40 PD` |
| `PC n` | `SETPC`, `PENCOLOUR`, `PENCOLOR` | Set pen color (`0..15`) | `PC 7` |
| `BG n` | `SETBG`, `SETBACKGROUND` | Change canvas background color (`0..15`) **live** without erasing drawings! | `BG 6` |
| `BORDER n` | — | Set VIC screen border color (`0..15`) | `BORDER 0` |
| `ST` | `SHOWTURTLE` | Show the hardware turtle sprite *(default)* | `ST` |
| `HT` | `HIDETURTLE` | Hide the hardware turtle sprite | `HT` |
| `CS` | `CLEARSCREEN` | Clear the `320 × 200` canvas and reset turtle to `(0, 0)` heading `0°` | `CS` |
| `CLEAN` | `CG` | Clear the canvas without moving the turtle | `CLEAN` |

### Flow Control, Variables & Output
| Command | Aliases | Description | Example |
| :--- | :--- | :--- | :--- |
| `REPEAT n [ ... ]` | — | Repeat block `n` times (supports **8 levels of nesting**!) | `REPEAT 4 [ FD 50 RT 90 ]` |
| `IF cond [ ... ]` | — | Run block if condition is true (`=`, `<>`, `<`, `>`, `<=`, `>=`) | `IF :S > 80 [ STOP ]` |
| `STOP` | — | Exit the current `TO` procedure early (for recursion!) | `IF :N = 0 [ STOP ]` |
| `MAKE "name expr` | — | Assign variable `name` (read back with `:name`) | `MAKE "SIZE 40` |
| `PRINT item` | `PR item` | Print a `[text list]`, `"word`, or numeric expression to Serial Console | `PR [DONE!] PR XCOR` |
| `WAIT n` | — | Pause `n` video frames (`60` = 1 second) | `WAIT 30` |

### User Procedures (`TO ... END`)
| Command | Description | Example |
| :--- | :--- | :--- |
| `TO name [:p1 :p2 ...]` | Define a new procedure (up to 4 parameters). Enters `> ` editor until you enter `END`. Supports **recursion** (up to 16 call frames, ~13.7 KB RAM). | `TO POLY :N :S` |
| `POTS` | **P**rint **O**ut **T**itle**s** of all defined procedures | `POTS` |
| `PO name` | **P**rint **O**ut a single procedure definition | `PO POLY` |
| `POALL` | **P**rint **O**ut all procedure definitions | `POALL` |
| `ERASE name` | Delete one procedure (compacts procedure memory) | `ERASE POLY` |
| `ERALL` | Erase all procedures and variables | `ERALL` |

### Sound & Utilities
| Command | Aliases | Description | Example |
| :--- | :--- | :--- | :--- |
| `BEEP` | — | Classic BBC-style 440 Hz beep on MOS 6581 SID | `BEEP` |
| `TONE freq dur` | — | Play SID square wave (`freq` = 16-bit SID reg, e.g. `7382` = 440 Hz; `dur` = 60 Hz frames) | `TONE 7382 15` |
| `DEMO` | — | Draw built-in 36-petal `320 × 200` rainbow spirograph + golden star | `DEMO` |
| `HELP` | — | Display quick command summary on Serial Console | `HELP` |
| `BYE` | `RESET` | Cold-restart BBC Logo | `RESET` |

---

## 4. Expressions & Reporters

All arithmetic is **signed 16-bit integer** (`-32768 .. +32767`):
* **Operators:** `+`, `-`, `*`, `/`, unary `-`, parentheses `( ... )`
* **Comparisons (in `IF`):** `=`, `<>`, `<`, `>`, `<=`, `>=`
* **Logo Negative-Argument Rule:** `SETXY 10 -20` passes `10` and `-20` as two arguments (space before `-`, no space after `-`), whereas `10 - 20` or `10-20` subtracts (`-10`).
* **Variables:** `:NAME` reads the innermost local parameter or global variable.
* **Built-In Reporters:**
  * `XCOR` — current turtle X (`-160..+159`)
  * `YCOR` — current turtle Y (`-99..+100`)
  * `HEADING` — current heading (`0..359`)
  * `PIXEL` — reads the `0..15` color of the pixel currently under the turtle from VIC `$490D`!
  * `REPCOUNT` — 1-based iteration counter inside the innermost `REPEAT` loop
  * `RANDOM n` — random integer in `0 .. n - 1`

---

## 5. Fun Examples to Paste (`Ctrl+V`)

### 1. Colorful Polygon Flower
```logo
TO POLY :SIDES :LEN
REPEAT :SIDES [ FD :LEN RT 360 / :SIDES ]
END
CS BG 0 REPEAT 18 [ PC (REPCOUNT / 2) + 2 POLY 6 42 RT 20 ]
```

### 2. Recursive Color Spiral
```logo
TO SPIRAL :S
IF :S > 120 [ STOP ]
PC (:S / 8) + 1
FD :S RT 91
SPIRAL :S + 3
END
CS SPIRAL 3
```

### 3. Recursive Fractal Tree
```logo
TO TREE :LEN
IF :LEN < 8 [ STOP ]
PC 5
IF :LEN < 20 [ PC 13 ]
FD :LEN
LT 25 TREE :LEN * 7 / 10
RT 50 TREE :LEN * 7 / 10
LT 25 PU BK :LEN PD
END
CS PU SETXY 0 -85 PD TREE 52 HT
```

### 4. Random Walk Painter with SID Sound
```logo
CS HT REPEAT 200 [ PC RANDOM 14 + 2 FD RANDOM 12 + 4 RT RANDOM 360 ] ST BEEP
```

---

## 6. Rebuilding the BBC Logo ROM

After editing [`roms/bbc_logo.asm`](../roms/bbc_logo.asm), rebuild with KickAssembler v5.25:
```powershell
java -jar C:\Users\gmeth\DeveloperTools\KickAssembler\KickAss.jar roms\bbc_logo.asm -odir roms
```
Then click **`Reset → Hard Reset / Reload ROM (F6)`** in the Serial Console to reload the newly assembled `bbc_logo.bin` live!
