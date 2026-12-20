# The Astrocade Pattern Transfer Board

The Pattern Transfer Board (PTB) transfers blocks of memory without the Z80 executing a load and store for every byte. Used with the Magic Function Generator, it can copy, fill, shift, flop and expand graphics as they are written to display memory.

Wizard of Wor's 320 × 204 display occupies 16,320 bytes, four times the home Astrocade's 160 × 102 display. This guide uses WoW's high-resolution arcade hardware, with examples derived from the register behavior and excerpts from the original DNA program. Hexadecimal values use the `$` prefix.

## 1. Hardware Architecture

![Shared backplane bus architecture](images/shared-bus.svg)

The PTB requests control of the shared Z80 address, data and control bus, then performs memory reads and writes. The write address determines whether the CPU Board's Magic hardware transforms the data. The CPU relinquishes the bus during the transfer.

![Direct and Magic write address decoding](images/write-address-paths.svg)

| Wizard of Wor address | Read | Write |
|---|---|---|
| `$0000–$3FFF` | Program ROM | Magic window (maps to Graphics RAM) |
| `$4000–$7FFF` | Graphics RAM | Graphics RAM, without Magic transformation |
| `$8000–$CFFF` | ROM address space | Not ordinary writable RAM |
| `$D000–$D03F` | Protected RAM | Protected RAM via its write rules |
| `$D040–$DFFF` | Work RAM | Work RAM |

Four two-bit pixels occupy each byte, leftmost in bits 7–6. One scanline occupies 80 bytes (`$50`). Writing `$5100` directly and writing `$1100` through Magic address the same graphics byte.

![Conceptual timing of a Magic write](images/bus-timing.svg)

The diagrams show functional bus connections, not pin-level electrical timing.

## 2. Programming the Pattern Board

| Port | WoW symbol | Function |
|---|---|---|
| `$78` | `PBLINADRL` | Source low byte |
| `$79` | `PBLINADRH` | Source high byte |
| `$7A` | `PBSTAT` | Control mode; clears destination low byte |
| `$7B` | `PBXMOD` | Initial destination low byte, then row adjustment |
| `$7C` | `PBAREADRH` | Destination high byte; incorporates the first `$7B` value |
| `$7D` | `PBXWIDE` | Width counter (positions minus one) |
| `$7E` | `PBYHIGH` | Height counter (rows minus one); starts transfer |

These symbols are those used in our WoW disassembly. Port `$7B` is written twice: first for the destination low byte, then for the row adjustment. Port `$7A` clears the destination low byte, so select the mode before loading the destination. Writing `$7E` starts the transfer.

### Programming Sequence
Example: copy six bytes per row for three rows from `$D800` to `$5100` (direct graphics RAM). Load the 18 source bytes first.

```asm
        LD      A,$00
        OUT     ($78),A     ; Source low
        LD      A,$D8
        OUT     ($79),A     ; Source high
        LD      A,$24
        OUT     ($7A),A     ; Normal transfer
        LD      A,$00
        OUT     ($7B),A     ; Destination low
        LD      A,$51
        OUT     ($7C),A     ; Destination high
        LD      A,$4B
        OUT     ($7B),A     ; Row adjustment
        LD      A,$05
        OUT     ($7D),A     ; Six bytes per row
        LD      A,$02
        OUT     ($7E),A     ; Three rows - START
```

![Programming a six-byte, three-row transfer](images/programming-pcb.svg)

Width = 6 − 1 = `$05`; height = 3 − 1 = `$02`; row adjustment = `$50` − `$05` = `$4B`. The final byte of a row does not advance the destination counter, so subtract the width counter, not the number of transferred bytes.

### Control Mode Register

![PTB control register — output port `$7A`](images/control-register.svg)

| Bit | Mask | When clear (0) | When set (1) |
|---|---|---|---|
| D0 | `$01` | Source to destination | Destination to source |
| D1 | `$02` | Advance every transfer if D2 is set | Advance every second transfer if D2 is set |
| D2 | `$04` | Hold source address | Advance source address |
| D3 | `$08` | Transfer final byte normally | Substitute zero for final byte |
| D4 | `$10` | Add unsigned row offset (0–255) | Add row offset minus 256 (−256 to −1) |
| D5 | `$20` | Decrement destination | Increment destination |
| D6 | `$40` | Unused | Unused |
| D7 | `$80` | Unused | Unused |

The definitions follow the executable logic of MAME 0.289; the introductory D4/D5 comments in its source are reversed relative to that logic.

### D0 — Transfer Direction (`$01`)

![D0 transfer direction](images/d0-direction.svg)

D0 exchanges the read and write roles of the two counters; it does not reverse pixel order. Compare modes `$24` and `$25`.

### D1 — Source Byte Repetition (`$02`)

![D1 source byte repetition](images/d1-repeat.svg)

With D2 set, D1 advances the source after every second transfer rather than every transfer. This supplies the same monochrome byte twice to Magic expansion. The repetition phase starts at the beginning of a transfer and carries across rows, including flush positions; odd widths need care.

### D2 — Source Address Advancement (`$04`)

![D2 source address advancement](images/d2-source.svg)

Clear D2 to hold the source address. WoW uses `$22` for rectangle fills: D1 is set but does not advance the source because D2 is clear.

### D3 — Flush (`$08`)

![D3 flush byte](images/d3-flush.svg)

D3 substitutes zero for the final transfer position of each row without advancing the source counter. For sequential, non-repeated source bytes, program width counter N rather than N−1 to provide an additional write for N source bytes per row.

![Shifted pixels emitted by the flush byte](images/d3-shift.svg)

WoW's actor renderer uses five source bytes and six writes per row. No padding byte is stored in the actor bitmap.

### D4 — Row Address Carry Control (`$10`)

![D4 positive and negative row adjustment](images/d4-row.svg)

With D4 clear, a carry out of the low-byte addition increments the high byte. With D4 set, absence of a carry decrements it. Thus the unsigned row adjustment represents 0–255 with D4 clear, or −256 to −1 with D4 set. For example `$B0` represents −80 when D4 is set.

### D5 — Destination Address Direction (`$20`)

![D5 destination address direction](images/d5-destination.svg)

D5 selects increment or decrement within a row. The counter does not move after the final transfer position until the row adjustment is added. To flop a complete bitmap, reverse the destination byte order and use Magic `$40` to reverse pixels within each byte.

![Horizontal flop: byte order and pixel order](images/d5-flop.svg)

### Bitmap Orientation

[Interactive PTB orientation](orientation.html) (HTML companion; open in a browser from the guide folder). The static diagram below also works without the companion file.

![PTB orientation diagram](images/orientation.svg)

Row adjustment = V − (H × B), where V is the signed row stride (+80 or −80), H is the within-row direction (+1 or −1), and B is the width counter. Encode negative adjustments modulo 256 with D4 set.

For six destination positions per row:

| Orientation | Start corner | PTB (no flush) | PTB (flush) | Magic (no shift) | Row adjustment |
|---|---|---:|---:|---:|---:|
| Normal | Upper left | `$24` | `$2C` | `$00` | `$4B` |
| Flop | Upper right | `$04` | `$0C` | `$40` | `$55` |
| Flip | Lower left | `$34` | `$3C` | `$00` | `$AB` |
| Both | Lower right | `$14` | `$1C` | `$40` | `$B5` |

With flush enabled this width represents five source bytes plus one zero; without flush it represents six source bytes.

## 3. The Magic Function Generator

Magic processes writes through `$0000`–`$3FFF` from either the Z80 or PTB. Control is written to `$0C` and expansion colors to `$19`.

| Control bits | Meaning |
|---|---|
| D1:D0 (`$03`) | Shift right 0, 1, 2 or 3 pixels |
| D2 (`$04`) | Rotate a 4 × 4 pixel tile |
| D3 (`$08`) | Expand monochrome data |
| D4 (`$10`) | OR with existing graphics byte |
| D5 (`$20`) | XOR with existing graphics byte |
| D6 (`$40`) | Reverse the four pixel groups within the byte |
| D7 (`$80`) | No independent vertical flip in MAME Magic logic |

![Magic operation order](images/magic-pipeline.svg)

With neither OR nor XOR set, the transformed byte replaces the destination (plop). MAME gives OR precedence if both are set. OR and XOR update the pixel intercept register; XORing the same pattern twice at the same address restores the original pixels if nothing else changes between draws.

### Shift and Flush

For a one-pixel right shift, Magic combines the current byte shifted right two bits with the previous byte's low two bits. Writing `$0C` clears the shift state in MAME. With expansion disabled, a final zero emits the remaining pixels and clears the latch for the next row. For example, input `$15` `$41` `$00` becomes `$05` `$50` `$40`. Combining Magic flop with reverse destination traversal shifts the displayed pattern left.

### Expansion and Rotation

Port `$19` bits 1:0 select the color for a monochrome zero; bits 3:2 select the color for a one. `$0C` maps zero to 0 and one to 3. Magic expands the high nibble then the low nibble, requiring two writes of each source byte. A PTB flush through expansion produces the selected color for zero, not necessarily zero-valued pixels.

Rotation uses eight writes: the first four collect a 4 × 4 tile, the next four emit its rotated rows. Vertical bitmap orientation is instead controlled by destination traversal; Magic D7 has no independent vertical flip in MAME.

## 4. Illustrated Transfers

These ten **constructed examples** isolate PTB operations; they are not extracted ROM routines. The patterns use pixel values 0–3 (illustrated as black, blue, yellow and red). Each register diagram lists the ordered port writes; the final `$7E` write starts the transfer. The composite diagrams show source and destination memory, not the temporal write order.

Load the listed bytes into the indicated RAM first. The snippets program the PTB only; reserve the addresses and stop other drawing during testing. All ten illustrated transfer examples have been verified through Z80 execution in MAME.

### Normal Transfer

Consecutive source bytes are copied directly to graphics RAM.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![Pattern Board registers](images/normal-pcb.svg)

```asm
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$24
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$51
            OUT     ($7C),A     ; Destination High
            LD      A,$4F
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/normal-transfer.svg)

[Source memory detail](images/normal-source.svg) · [Destination memory detail](images/normal-destination.svg)

Expected destination:

```text
$5100: 15 40
$5150: AB 90
$51A0: FF E4
```

### Constant-Source Fill

D2 is clear. Every write reads the first byte `$15`; the remaining source bytes are untouched.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![Pattern Board registers](images/fill-pcb.svg)

```asm
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$20
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$51
            OUT     ($7C),A     ; Destination High
            LD      A,$4F
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/fill-transfer.svg)

[Source memory detail](images/fill-source.svg) · [Destination memory detail](images/fill-destination.svg)

Expected destination:

```text
$5100: 15 15
$5150: 15 15
$51A0: 15 15
```

### Source Byte Repetition

D1 repeats each source byte twice. Direct graphics RAM writes demonstrate repetition without Magic expansion.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![Pattern Board registers](images/repeat-pcb.svg)

```asm
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$26
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$51
            OUT     ($7C),A     ; Destination High
            LD      A,$4D
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$03
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/repeat-transfer.svg)

[Source memory detail](images/repeat-source.svg) · [Destination memory detail](images/repeat-destination.svg)

Expected destination:

```text
$5100: 15 15 40 40
$5150: AB AB 90 90
$51A0: FF FF E4 E4
```

### Horizontal Flop

D5 is clear, so destination bytes run right to left. Magic `$40` reverses the four pixels within each byte.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![CPU Board — Magic registers](images/flop-magic.svg)

![Pattern Board registers](images/flop-pcb.svg)

```asm
            LD      A,$40
            OUT     ($0C),A     ; Magic control
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$04
            OUT     ($7A),A     ; Control Mode
            LD      A,$01
            OUT     ($7B),A     ; Destination Low
            LD      A,$11
            OUT     ($7C),A     ; Destination High
            LD      A,$51
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/flop-transfer.svg)

[Source memory detail](images/flop-source.svg) · [Destination memory detail](images/flop-destination.svg)

Expected destination:

```text
$5100: 01 54
$5150: 06 EA
$51A0: 1B FF
```

### Vertical Flip

D4 is set and the row offset is negative. The destination starts on the bottom scanline.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![Pattern Board registers](images/flip-pcb.svg)

```asm
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$34
            OUT     ($7A),A     ; Control Mode
            LD      A,$A0
            OUT     ($7B),A     ; Destination Low
            LD      A,$51
            OUT     ($7C),A     ; Destination High
            LD      A,$AF
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/flip-transfer.svg)

[Source memory detail](images/flip-source.svg) · [Destination memory detail](images/flip-destination.svg)

Expected destination:

```text
$5100: FF E4
$5150: AB 90
$51A0: 15 40
```

### Horizontal Flop and Vertical Flip

Combine reverse destination traversal, negative row adjustment and Magic pixel flop.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![CPU Board — Magic registers](images/both-magic.svg)

![Pattern Board registers](images/both-pcb.svg)

```asm
            LD      A,$40
            OUT     ($0C),A     ; Magic control
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$14
            OUT     ($7A),A     ; Control Mode
            LD      A,$A1
            OUT     ($7B),A     ; Destination Low
            LD      A,$11
            OUT     ($7C),A     ; Destination High
            LD      A,$B1
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/both-transfer.svg)

[Source memory detail](images/both-source.svg) · [Destination memory detail](images/both-destination.svg)

Expected destination:

```text
$5100: 1B FF
$5150: 06 EA
$51A0: 01 54
```

### Shift Right One Pixel with Flush

D3 supplies a zero on the last transfer position of each row, without consuming a source byte. Magic shifts by two bits (one pixel).

Source RAM:

```text
$D800: 15 41
$D802: AB 90
$D804: FF E4
```

![CPU Board — Magic registers](images/flush-magic.svg)

![Pattern Board registers](images/flush-pcb.svg)

```asm
            LD      A,$01
            OUT     ($0C),A     ; Magic control
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$2C
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$11
            OUT     ($7C),A     ; Destination High
            LD      A,$4E
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$02
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/flush-transfer.svg)

[Source memory detail](images/flush-source.svg) · [Destination memory detail](images/flush-destination.svg)

Expected destination:

```text
$5100: 05 50 40
$5150: 2A E4 00
$51A0: 3F F9 00
```

### Monochrome Expansion

D1 repeats each monochrome source byte. Magic expands the high nibble then the low nibble, mapping 0 to color 0 and 1 to color 3.

Source RAM:

```text
$D800: 78
$D801: F4
$D802: E2
```

![CPU Board — Magic registers](images/expand-magic.svg)

![Pattern Board registers](images/expand-pcb.svg)

```asm
            LD      A,$0C
            OUT     ($19),A     ; XPAND: zero=0, one=3
            LD      A,$08
            OUT     ($0C),A     ; Magic control
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$26
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$11
            OUT     ($7C),A     ; Destination High
            LD      A,$4F
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/expand-transfer.svg)

[Source memory detail](images/expand-source.svg) · [Destination memory detail](images/expand-destination.svg)

Expected destination:

```text
$5100: 3F C0
$5150: FF 30
$51A0: FC 0C
```

### Reverse Bus Transfer (Screen Readback)

D0 exchanges read and write roles: the destination counter reads screen RAM and the source counter writes consecutive Work RAM bytes.

Source RAM:

```text
$5100: 15 40
$5150: AB 90
$51A0: FF E4
```

![Pattern Board registers](images/reverse-pcb.svg)

```asm
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$25
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$51
            OUT     ($7C),A     ; Destination High
            LD      A,$4F
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$01
            OUT     ($7D),A     ; Width Counter
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer and resulting memory](images/reverse-transfer.svg)

[Source memory detail](images/reverse-source.svg) · [Destination memory detail](images/reverse-destination.svg)

Expected destination:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

### Work RAM Transfer

Six consecutive bytes are copied from Work RAM at `$D800` to Work RAM at `$D900`. This is a general memory copy, with no graphics or Magic processing. The pixel colors illustrate packed data only; nothing is displayed.

Source RAM:

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

![Pattern Board registers](images/workram-pcb.svg)

```asm
            LD      A,$00
            OUT     ($78),A     ; Source Low
            LD      A,$D8
            OUT     ($79),A     ; Source High
            LD      A,$24
            OUT     ($7A),A     ; Control Mode
            LD      A,$00
            OUT     ($7B),A     ; Destination Low
            LD      A,$D9
            OUT     ($7C),A     ; Destination High
            LD      A,$01
            OUT     ($7B),A     ; Row Adjustment
            LD      A,$05
            OUT     ($7D),A     ; Width Counter
            LD      A,$00
            OUT     ($7E),A     ; 1 row - START
```

![Transfer and resulting memory](images/workram-transfer.svg)

[Source memory detail](images/workram-source.svg) · [Destination memory detail](images/workram-destination.svg)

Expected destination:

```text
$D900: 15 40
$D902: AB 90
$D904: FF E4
```

## 5. How DNA Used the Pattern Board

The [WoW disassembly](../../src/wow_disassembly.asm) contains five identified direct OUT instructions targeting PBSTAT. The following excerpts reproduce the ROM instructions with reconstructed labels and port symbols. Source addresses are CPU addresses, not file offsets. They show why the board exists: the game moves entire graphics regions with very little Z80 code.

| Routine | PTB mode | Use |
|---|---|---|
| Sys_Init | `$22` | Screen clear |
| printstr (`$0462`) | `$26` / `$16` | Expanded text |
| Draw_Actor_Record (`$0B92`) | `$0C` / `$1C` / `$2C` / `$3C` | Actor graphics |
| Pattern_Board_Draw_Vertical_Line (`$18A8`) | `$22` | Vertical lines |
| Pattern_Board_Blit_Rectangle (`$191B`) | `$22` | Radar grid and rectangle fills |

### Screen Clearing — Sys_Init

The routine never loads the PTB source address. Instead it maps both monochrome expansion colors to zero, making the value read from memory irrelevant.

```asm
        xor     a
        out     (XPAND),a
        ld      a,$08
        out     (MAGIC),a
        ld      a,$22
        out     (PBSTAT),a
        xor     a
        out     (PBXMOD),a
        out     (PBAREADRH),a
        inc     a
        out     (PBXMOD),a
        ld      a,$4F
        out     (PBXWIDE),a
        ld      a,$CB
        out     (PBYHIGH),a
```

The width counter `$4F` and height counter `$CB` give 80 × 204 = 16,320 writes. The row adjustment is one. Magic turns every byte into color index zero, clearing `$4000`–`$7FBF`. The following Work RAM clear uses LDIR instead.

### Text Rendering — printstr (`$0462`)

The font contains ten monochrome bytes per glyph. Mode `$26` repeats each source byte twice and Magic `$08` expands it into eight pixels. C bit 7 selects the orientation. The alternate orientation reverses both axes: Magic flops the pixels while the PTB traverses the rectangle from bottom right.

| Setting | Forward | Alternate |
|---|---:|---:|
| Magic | `$08` | `$48` |
| PTB | `$26` | `$16` |
| Row adjustment | `$4F` | `$B1` |
| Width / height | `$01` / `$09` | `$01` / `$09` |

The original code selects the PTB direction:

```asm
        bit     7,c
        ld      a,$26
        jr      nz,L047D
        xor     $30
L047D:  out     (PBSTAT),a
```

It reloads the source and destination for each glyph. The font lookup routine char2gfx returns the bitmap address in HL; the caller supplies the expansion colors. After the transfer, DE moves two bytes forward or backward to the next character.

### Actor Graphics — Draw_Actor_Record (`$0B92`)

This routine is particularly useful because the original program handles all four orientations with one setup sequence. HL points to a five-byte graphics descriptor:

| Offset | Meaning |
|---:|---|
| 0 | Magic control, with bit 7 also selecting vertical orientation |
| 1–2 | Bitmap address, low then high |
| 3–4 | Magic destination, low then high |

The bitmap occupies five source bytes per row and eighteen rows (20 × 18 pixels, 90 bytes). The PTB writes six positions per row: five bytes of data and the automatic flush.

The original direction and modulo calculation is:

```asm
        di
        ld      a,(hl)
        out     (MAGIC),a
        ld      de,L0005       ; DE=$0005
        bit     7,a
        jr      z,L0B9F
        set     4,d
L0B9F:  bit     6,a
        jr      nz,L0BA5
        set     5,d
L0BA5:  ld      a,d
        or      $0C
        out     (PBSTAT),a
L0BAA:  bit     5,a
        jr      z,L0BB0
        ld      e,$FB         ; -5
L0BB0:  bit     4,a
        ld      a,$50
        jr      z,L0BB8
        ld      a,$B0         ; -80
L0BB8:  add     a,e
        ld      e,a
```

D builds the mode; E begins at +5 and changes to −5 for forward destination traversal. Adding +80 or −80 yields the row adjustment. The routine then reads the remaining descriptor bytes and programs the PTB:

```asm
        inc     hl
        ld      a,(hl)
        out     (PBLINADRL),a
        inc     hl
        ld      a,(hl)
        out     (PBLINADRH),a
        inc     hl
        ld      a,(hl)
        out     (PBXMOD),a
        inc     hl
        ld      a,(hl)
        out     (PBAREADRH),a
        ld      a,e
        out     (PBXMOD),a
        ld      a,$05
        out     (PBXWIDE),a
        ld      a,$11
        out     (PBYHIGH),a
        ret
```

The resulting modes and adjustments are those in the six-position orientation table. The routine does not calculate the destination corner; the descriptor supplies it. Magic control bits 1:0 provide sub-byte positioning.

### Vertical Lines and Rectangle Fills (`$18A8` / `$191B`)

The vertical-line helper uses `$22` with DE as the fixed source, HL as destination and C as height counter. It programs width `$01` (two writes) and adjustment `$4F`. With expansion enabled, those writes produce the eight pixels from the two nibbles of a single source byte.

The rectangle helper has two entries. `$191B` selects mode `$22`; `$191F` leaves mode selection to the caller. DE = source, HL = destination, B = width counter, C = height counter.

```asm
        ld      a,e
        out     (PBLINADRL),a
        ld      a,d
        out     (PBLINADRH),a
        ld      a,l
        out     (PBXMOD),a
        ld      a,h
        out     (PBAREADRH),a
        ld      a,$50
        sub     b
        out     (PBXMOD),a
        ld      a,b
        out     (PBXWIDE),a
        ld      a,c
        out     (PBYHIGH),a
        ret
```

Draw_Radar_Grid uses this helper with Magic expansion, the fixed source pattern at `$1937` and different rectangle sizes and expansion colors. Here is the first pair of rectangles in that routine:

```asm
        ld      a,$08
        out     (MAGIC),a
        ld      de,Vertical_Line_Source_Pattern
        ld      a,$04
        out     (XPAND),a
        ld      bc,L1107
        ld      hl,L3522
        call    Pattern_Board_Blit_Rectangle
        ld      hl,$3D42
        call    Pattern_Board_Blit_Rectangle
```

The source pattern starts with `$FF`. Expansion `$04` maps set bits to color index 1. BC=`$1107` describes 18 destination bytes (72 pixels) by eight scanlines. Only HL changes between the two calls. In both cases the rectangle helper holds the source address and steps the destination. The `$191F` entry is also usable for an ordinary forward bitmap transfer.

## 6. Practical Programming

### Pixel Coordinates

For a normal, unflopped pattern at pixel (X,Y):

```text
Magic address = Y * $50 + (X >> 2)
Magic shift   = X & $03
```

X ranges from 0–319 and therefore needs nine bits. The low two bits select the shift; use the full X coordinate to calculate the byte address. Select the appropriate destination corner for reversed traversal. When shifting a packed pattern, allow an extra destination byte for flush and ensure the entire rectangle stays inside the screen.

For a destination rectangle with top-left byte address M, W write positions and H rows, the other starting addresses are M + W − 1 (flop), M + (H − 1) × `$50` (flip), and M + (H − 1) × `$50` + W − 1 (both). W includes the flush position if enabled. These are byte-rectangle corners, not a substitute for choosing the correct pixel anchor when the pattern is shifted.

For example, pixel (101, 20) gives byte address `$0659` and shift 1. A two-byte-wide source shifted one pixel right needs three write positions, width counter `$02` and adjustment `$4E`. Choose Magic `$01` and PTB `$2C` instead of storing a padding byte in every row.

A forward transfer using the original ROM helper at `$191F` can be as simple as:

```asm
        xor     a
        out     ($0C),a
        ld      a,$24
        out     ($7A),a
        ld      de,$D800
        ld      hl,$1100
        ld      bc,$0102
        call    $191F
```

This constructed call uses the original X2 routine and copies two bytes per row for three rows through Magic. It assumes an initialized display, a valid stack and the six source bytes already in RAM.

### Quick Reference

#### PTB port sequence

| Port | Function |
|---|---|
| `$78` | Source low |
| `$79` | Source high |
| `$7A` | PBSTAT; clears destination low |
| `$7B` | Destination low (first write) |
| `$7C` | Destination high |
| `$7B` | Row adjustment (second write) |
| `$7D` | Width counter |
| `$7E` | Height counter; starts transfer |

#### PBSTAT — `$7A`

| Mask | Set bit |
|---|---|
| `$01` | Reverse bus transfer |
| `$02` | Repeat source byte if D2 set |
| `$04` | Advance source |
| `$08` | Substitute zero at row end |
| `$10` | Row offset minus 256 |
| `$20` | Increment destination (otherwise decrement) |
| `$C0` | Unused |

#### MAGIC — `$0C`

| Mask | Function |
|---|---|
| `$03` | Shift 0–3 pixels |
| `$04` | Rotate 4 × 4 tile |
| `$08` | Expand monochrome data |
| `$10` | OR |
| `$20` | XOR |
| `$40` | Flop pixels within byte |
| `$80` | No independent vertical flip in MAME |

With neither OR nor XOR: plop. XPAND (`$19`): bits 1:0 select color for zero; 3:2 select color for one.

#### Common modes

| PBSTAT | Operation |
|---|---|
| `$24` | Forward copy |
| `$20/$22` | Fixed-source fill |
| `$26` | Repeat source; expansion with MAGIC `$08` |
| `$04` | Flop with MAGIC `$40` |
| `$2C` | Forward copy with flush |
| `$0C` | Flop with flush; MAGIC `$40` + shift |
| `$34/$14` | Flip / both (flop requires MAGIC `$40`) |
| `$3C/$1C` | Flip / both with flush |
| `$25` | Screen readback |

**Counters:** width = write positions − 1; height = rows − 1. Flush consumes one write position with no source advancement.

**Row adjustment:** V − (H × B), with V = ±80, H = ±1, B = width counter. Encode negative offsets modulo 256 and set D4.

**Addresses:** `$0000–$3FFF` Magic writes; `$4000–$7FFF` direct graphics writes. Hi-res stride `$50`; four pixels per byte.

## Appendix — MAME Implementation

The WoW address map in astrocde.cpp routes writes at `$0000`–`$3FFF` to astrocade_funcgen_w and writes at `$4000`–`$7FFF` directly to graphics RAM. In astrocde_v.cpp, writing `$7E` invokes execute_blit synchronously. It reads and writes the CPU's program address space; the address map selects Magic where appropriate.

![Direct graphics RAM transfer](images/mame-direct.svg)

![Magic transfer](images/mame-magic.svg)

MAME charges four CPU cycles per transfer position (including flush), compared with 21 T-states per repeated byte for Z80 LDIR and 16 for its last byte. PTB setup adds overhead. This is a comparison of emulator timing, not a measured physical-board benchmark.

## References

- [Midway Card Rack System Manual (1980)](https://arcarc.xmission.com/PDF_Arcade_Bally_Midway/Midways_Card_Rack_System_Part_1.pdf), Pattern Board and Data Chip theory of operation.
- [Bally System Description](https://ballyalley.com/ml/ml_docs/Bally_System_Description-Searchable.pdf), original system and Magic graphics documentation.
- [Wizard of Wor disassembly](https://github.com/astrocadester/WizardOfWor/blob/main/src/wow_disassembly.asm), original DNA software with reconstructed labels.
- MAME 0.289: [address maps](https://github.com/mamedev/mame/blob/mame0289/src/mame/bally/astrocde.cpp) and [Pattern Board / Magic implementation](https://github.com/mamedev/mame/blob/mame0289/src/mame/bally/astrocde_v.cpp).

