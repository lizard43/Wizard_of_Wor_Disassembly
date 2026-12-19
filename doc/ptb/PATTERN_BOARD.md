# The Astrocade Pattern Transfer Board

The Pattern Transfer Board (PTB) is a hardware block-transfer device used in Midway's arcade Astrocade system. It moves bytes between memory locations without making the Z80 execute a load and store for each byte. Combined with the Magic Function Generator, it can draw, shift, mirror and expand graphics as they are written to display memory.

The home Astrocade's 160 × 102 display requires 4,080 packed pixel bytes; the arcade 320 × 204 display requires 16,320. Doubling both dimensions quadruples the amount of data. With four times as much graphics data to move, the PTB takes address counting and row stepping away from the Z80 while the existing custom graphics hardware handles pixels.

Unlike a dedicated sprite generator, this arrangement writes into a software-managed framebuffer. It is flexible, but the program still has to manage erasing, redraws, overlap and timing. The PTB also occupies the CPU bus while it transfers data. It is best understood as an early blitter, not a modern programmable GPU.

This guide uses Wizard of Wor's high-resolution hardware as the example. Other Astrocade arcade configurations have different memory maps. Hexadecimal values use `$` notation. The examples use black, blue, yellow and red to represent pixel values 0–3; actual colors depend on the palette.

## 1. Hardware Architecture

![Shared backplane bus architecture](images/shared-bus.svg)

The Z80 and PTB share the address, data and control bus. The PTB requests the bus, waits for the CPU to relinquish it, and issues memory read and write cycles. It does not send a complete bitmap to a separate Magic processor. A write to the Magic address window causes the graphics interface to transform that byte during the write. The next PTB transfer follows. Rotation is a special case: Magic collects four writes before emitting the four rotated bytes on subsequent writes.

![Direct and Magic write address decoding](images/write-address-paths.svg)

| Wizard of Wor address | Read | Write |
|---|---|---|
| `$0000–$3FFF` | Program ROM | Magic window (maps to Graphics RAM) |
| `$4000–$7FFF` | Graphics RAM | Graphics RAM, without Magic transformation |
| `$8000–$CFFF` | ROM address space | Not ordinary writable RAM |
| `$D000–$D03F` | Protected RAM | Protected RAM via its write rules |
| `$D040–$DFFF` | Work RAM | Work RAM |

A graphics byte contains four two-bit pixels, with the leftmost pixel in bits 7–6. At 320 pixels per scanline, one row occupies 80 bytes (`$50`). For example `$15` is `00 01 01 01`. Graphics address `$5100` can be written directly or through Magic address `$1100`. The latter selects the same physical byte but enables the configured transformations.

![Conceptual timing of a Magic write](images/bus-timing.svg)

These diagrams show functional connections and transaction order rather than pin-level wiring or electrical timing. The Card Rack System Manual describes the Pattern Board's bus arbitration and the CPU Board's data interface.

## 2. Programming the Pattern Board

Seven I/O ports program the two address counters, the transfer mode and the rectangle dimensions. The destination low byte and row adjustment share a latch, so programming order matters.

| Port | WoW symbol | Function |
|---|---|---|
| `$78` | `PBLINADRL` | Source low byte |
| `$79` | `PBLINADRH` | Source high byte |
| `$7A` | `PBSTAT` | Control mode; clears destination low byte |
| `$7B` | `PBXMOD` | Initial destination low byte, then row adjustment |
| `$7C` | `PBAREADRH` | Destination high byte; incorporates the first `$7B` value |
| `$7D` | `PBXWIDE` | Width counter (positions minus one) |
| `$7E` | `PBYHIGH` | Height counter (rows minus one); starts transfer |

### Programming Sequence

Copy six bytes per row for three rows from `$D800` to graphics RAM at `$5100`. The source must already contain the 18 bytes. This direct write needs no Magic setup.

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

Six bits control the bus direction and address counters independently. The following definitions follow the executable MAME 0.289 logic; its introductory D4/D5 comments are misleading and should not be used in preference to the code.

![PTB control register — output port $7A](images/control-register.svg)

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

The important point is that these are individual hardware controls, not predefined graphics commands. A control mode is constructed by combining the required bits.

### D0 — Transfer Direction ($01)

Selects which address counter supplies the memory read address and which supplies the memory write address.

![D0 transfer direction](images/d0-direction.svg)

- **Clear:** Read from source, write to destination.
- **Set:** Read from destination, write to source.

This allows the PTB to transfer data in either direction using the two address counters. It does not reverse the order of the bitmap pixels.

```asm
    LD      A,$24       ; Source to destination
    OUT     ($7A),A

    LD      A,$25       ; Destination to source
    OUT     ($7A),A
```

Both examples retain the same address advancement settings.

### D1 — Source Byte Repetition ($02)

Controls how frequently the source address advances when D2 is enabled.

![D1 source byte repetition](images/d1-repeat.svg)

- **Clear:** Advance the source address after each byte.
- **Set:** Advance the source address after every second byte.

This is particularly useful when combined with Magic expansion. Magic converts one eight-bit monochrome byte into two four-pixel, two-bit-per-pixel bytes. The PTB supplies the same source byte twice.

```asm
    LD      A,$0C       ; Expand zero to color 0
    OUT     ($19),A     ; Expand one to color 3

    LD      A,$08       ; Enable Magic expansion
    OUT     ($0C),A

    LD      A,$26       ; Repeat source bytes,
    OUT     ($7A),A     ; advance source and destination
```

D1 controls byte repetition. Magic performs the actual pixel expansion.

### D2 — Source Address Advancement ($04)

Controls whether the source address changes at all.

![D2 source address advancement](images/d2-source.svg)

- **Clear:** Repeatedly use the same source address.
- **Set:** Advance through the source data, subject to D1 and D3.

Use D2 when the source contains a sequence of different bytes.

```asm
    LD      A,$20       ; Constant source fill
    OUT     ($7A),A

    LD      A,$24       ; Sequential pattern transfer
    OUT     ($7A),A
```

The original WoW rectangle helper uses `$22`: D1 is set, but D2 is clear, so the source address remains fixed.

### D3 — Flush ($08)

Substitutes a zero byte for the final byte of each transfer row and suppresses source advancement for that final transfer position.

![D3 flush byte](images/d3-flush.svg)

- **Clear:** Transfer the last byte normally.
- **Set:** Supply zero in place of the final byte without consuming another source byte.

This is particularly useful when shifting graphics through Magic.

A one-pixel shift moves part of each source byte into the next destination byte. An additional zero byte allows the remaining pixels to pass through the Magic shifter.

![The third destination byte receives the remaining shifted pixel.](images/d3-shift.svg)

*The third destination byte receives the remaining shifted pixel.*

```asm
    LD      A,$01       ; Magic shift right one pixel
    OUT     ($0C),A

    LD      A,$2C       ; Normal PTB transfer plus flush
    OUT     ($7A),A

    LD      A,$02       ; Three destination bytes per row
    OUT     ($7D),A
```

The original DNA actor renderer uses this technique. Its sprites contain five bytes per row, but the transfer uses a width counter of `$05`, providing six transfer positions.

### D4 — Row Address Carry Control ($10)

Controls how the high byte of the destination address is adjusted when the PTB adds the row offset to the low byte.

- **Clear:** Increment the high byte if the low-byte addition generates a carry.
- **Set:** Decrement the high byte if the low-byte addition does not generate a carry.

With D4 clear, offset $00–$FF represents 0–255. With D4 set, subtract 256 from the unsigned offset: for example `$B0` becomes 176 − 256 = −80. The offset is applied after the within-row movement.

For example, a one-byte-wide transfer using an 80-byte screen stride:

![D4 positive and negative row adjustment](images/d4-row.svg)

D4 is the control that makes vertical flipping possible when combined with a suitable row adjustment and starting address.

It does not alter the individual pixel data.

### D5 — Destination Address Direction ($20)

Controls whether the destination counter increments or decrements within each row.

![D5 destination address direction](images/d5-destination.svg)

- **Clear:** Decrement the destination address.
- **Set:** Increment the destination address.

The destination counter does not advance after the final byte of a row. This is why we calculate the row adjustment using the width counter rather than the actual width.

```asm
    LD      A,$24       ; Increment source and destination
    OUT     ($7A),A

    LD      A,$04       ; Increment source, decrement destination
    OUT     ($7A),A
```

For a complete horizontal flop, we must also reverse the pixels within each byte using Magic control `$40`.

![Horizontal flop: byte order and pixel order](images/d5-flop.svg)

*Each outlined group represents one packed four-pixel byte.*

---

### Combining D4 and D5 — Bitmap Orientation

The two destination address controls allow the PTB to traverse the display in four different orientations.

#### Interactive PTB Orientation

[Open the interactive PTB orientation diagram](orientation.html) (open locally in a browser).

![PTB orientation diagram — normal](images/orientation.svg)

*Illustrated orientation of the six-byte, three-row source pattern. White dot marks the starting corner of the graphics region.*

The general row adjustment calculation is:

`Adjustment = V - (H × B)`

Where V is +80 or −80 according to vertical direction, H is +1 or −1 according to horizontal direction, and B is the width counter.

For a six-byte-wide pattern without flush:

| Orientation | PTB | Magic | Row adjustment |
|---|---:|---:|---:|
| Normal | `$24` | `$00` | `$4B` |
| Flop | `$04` | `$40` | `$55` |
| Flip | `$34` | `$00` | `$AB` |
| Flop and flip | `$14` | `$40` | `$B5` |

### Naming the Mode Bits

The original `Draw_Actor_Record` routine at `$0B92` constructs the PTB control mode from the graphics descriptor.

It combines source advancement and flush with the required horizontal and vertical address controls.

Named equates would make these operations particularly readable in an assembly program:

```asm
PB_REVERSE_BUS  EQU     $01
PB_REPEAT       EQU     $02
PB_ADV_SOURCE   EQU     $04
PB_FLUSH        EQU     $08
PB_REVERSE_ROW  EQU     $10
PB_ADV_DEST     EQU     $20

PB_NORMAL       EQU     PB_ADV_SOURCE+PB_ADV_DEST
PB_FLOP         EQU     PB_ADV_SOURCE
PB_FLIP         EQU     PB_NORMAL+PB_REVERSE_ROW
PB_FLOP_FLIP    EQU     PB_FLOP+PB_REVERSE_ROW
```

This lets the programmer express what the hardware should do rather than memorize hexadecimal control modes.


## 3. The Magic Function Generator

Magic is part of the CPU Board's graphics interface. It works on Z80 writes as well as PTB writes; the PTB is not required. Set its control with port `$0C`. Port `$19` selects the two expansion colors. A direct write to Graphics RAM does not invoke these operations.

| Control bits | Meaning |
|---|---|
| D1:D0 (`$03`) | Shift right 0, 1, 2 or 3 pixels |
| D2 (`$04`) | Rotate a 4 × 4 pixel tile |
| D3 (`$08`) | Expand monochrome data |
| D4 (`$10`) | OR with existing graphics byte |
| D5 (`$20`) | XOR with existing graphics byte |
| D6 (`$40`) | Reverse the four pixel groups within the byte |
| D7 (`$80`) | No independent vertical flip in MAME Magic logic |

With neither OR nor XOR set, the transformed byte replaces the old byte. If both are set, MAME selects OR. OR/XOR also compute pixel intercepts, useful for detecting overlap. DNA uses bit 7 of its graphics descriptor to select vertical destination traversal; that is software interpretation, not a separate Magic transformation.

![Magic operation order](images/magic-pipeline.svg)

### Shift and Flush

Magic preserves the previous incoming byte. For a one-pixel right shift, it combines the current byte shifted right by two bits with the low two bits of the previous byte shifted into the high end. Writing the Magic control resets the shift state in MAME. A flush supplies a zero byte at the end of a row to emit any remaining pixel and leave the latch clear for the next row. For example, input `$15 $41 $00` produces `$05 $50 $40` with a one-pixel shift from a cleared latch. The extra byte matters when the final source pixel is nonzero.

### Expansion and Rotation

Port `$19` bits 1:0 select the color for a zero bit, and bits 3:2 select the color for a one bit. `$0C` maps zero to 0 and one to 3. Magic expansion consumes the high nibble on the first write and low nibble on the second. PTB repetition supplies the original byte twice. Rotation instead uses an eight-write protocol: four writes accumulate a tile, and the next four emit its rotated rows. It is not an ordinary rectangle orientation mode. The operation examples below cover expansion, shift and flop; rotation and blending are separate Magic operations.

## 4. Illustrated Transfers

The following ten examples use the same asymmetric 8 × 3 pixel pattern except where a different input is needed to illustrate a feature. Each shows the input memory, register programming, transfer and expected output. The PCB drawings show ordered port writes, not physical component locations. The final `$7E` value is shown on the PCB but written only to start the transfer.

The `ORG` and `DB` source snippets describe memory contents, not instructions that initialize RAM. Load those bytes into the stated writable addresses before executing the example. Reserve the buffers, disable unrelated drawing during testing, and use the specified Magic control before Magic writes. The illustrated results are calculated from MAME 0.289; see [qualification notes](QUALIFICATION.md) for runtime test status.

### Normal Transfer

Consecutive source bytes are copied directly to graphics RAM.

#### 1. Source RAM

![Source RAM](images/normal-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Magic programming: Not required. The transfer bypasses the Magic Function Generator.

![Pattern Board PCB](images/normal-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$4F`; destination counter starts at `$5100`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/normal-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement +1, followed by row adjustment +79 bytes.

#### 4. Destination RAM

![Destination RAM](images/normal-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 15 40
$5150: AB 90
$51A0: FF E4
```

---

### Constant-Source Fill

D2 is clear. Every write reads the first byte $15; the remaining source bytes are untouched.

#### 1. Source RAM

![Source RAM](images/fill-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Magic programming: Not required. The transfer bypasses the Magic Function Generator.

![Pattern Board PCB](images/fill-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$4F`; destination counter starts at `$5100`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/fill-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement +1, followed by row adjustment +79 bytes.

#### 4. Destination RAM

![Destination RAM](images/fill-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 15 15
$5150: 15 15
$51A0: 15 15
```

---

### Source Byte Repetition

D1 repeats each source byte twice. Direct graphics RAM writes demonstrate repetition without Magic expansion.

#### 1. Source RAM

![Source RAM](images/repeat-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Magic programming: Not required. The transfer bypasses the Magic Function Generator.

![Pattern Board PCB](images/repeat-pcb.svg)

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
```

Width counter = `$03` (4 transfer positions). Row adjustment = `$4D`; destination counter starts at `$5100`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/repeat-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement +3, followed by row adjustment +77 bytes.

#### 4. Destination RAM

![Destination RAM](images/repeat-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 15 15 40 40
$5150: AB AB 90 90
$51A0: FF FF E4 E4
```

---

### Horizontal Flop

D5 is clear, so destination bytes run right to left. Magic $40 reverses the four pixels within each byte.

#### 1. Source RAM

![Source RAM](images/flop-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Program Magic first, then the Pattern Board.

![CPU Board — Magic registers](images/flop-magic.svg)

![Pattern Board PCB](images/flop-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$51`; destination counter starts at `$1101`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/flop-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement -1, followed by row adjustment +81 bytes.

Writes use the Magic address window; the physical graphics RAM address is the write address plus `$4000`.

#### 4. Destination RAM

![Destination RAM](images/flop-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 01 54
$5150: 06 EA
$51A0: 1B FF
```

---

### Vertical Flip

D4 is set and the row offset is negative. The destination starts on the bottom scanline.

#### 1. Source RAM

![Source RAM](images/flip-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Magic programming: Not required. The transfer bypasses the Magic Function Generator.

![Pattern Board PCB](images/flip-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$AF`; destination counter starts at `$51A0`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/flip-transfer.svg)

The destination-counter row displacement is -$50: within-row displacement +1, followed by row adjustment -81 bytes.

#### 4. Destination RAM

![Destination RAM](images/flip-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: FF E4
$5150: AB 90
$51A0: 15 40
```

---

### Horizontal Flop and Vertical Flip

Combine reverse destination traversal, negative row adjustment and Magic pixel flop.

#### 1. Source RAM

![Source RAM](images/both-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Program Magic first, then the Pattern Board.

![CPU Board — Magic registers](images/both-magic.svg)

![Pattern Board PCB](images/both-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$B1`; destination counter starts at `$11A1`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/both-transfer.svg)

The destination-counter row displacement is -$50: within-row displacement -1, followed by row adjustment -79 bytes.

Writes use the Magic address window; the physical graphics RAM address is the write address plus `$4000`.

#### 4. Destination RAM

![Destination RAM](images/both-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 1B FF
$5150: 06 EA
$51A0: 01 54
```

---

### Shift Right One Pixel with Flush

D3 supplies a zero on the last transfer position of each row, without consuming a source byte. Magic shifts by two bits (one pixel).

The first row ends with a nonzero pixel (`$41`) so the flush produces a visible result.

#### 1. Source RAM

![Source RAM](images/flush-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$41
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Program Magic first, then the Pattern Board.

![CPU Board — Magic registers](images/flush-magic.svg)

![Pattern Board PCB](images/flush-pcb.svg)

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
```

Width counter = `$02` (3 transfer positions). Row adjustment = `$4E`; destination counter starts at `$1100`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/flush-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement +2, followed by row adjustment +78 bytes.

Writes use the Magic address window; the physical graphics RAM address is the write address plus `$4000`.

#### 4. Destination RAM

![Destination RAM](images/flush-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 05 50 40
$5150: 2A E4 00
$51A0: 3F F9 00
```

---

### Monochrome Expansion

D1 repeats each monochrome source byte. Magic expands the high nibble then the low nibble, mapping 0 to color 0 and 1 to color 3.

#### 1. Source RAM

![Source RAM](images/expand-source.svg)

Source bytes at `$D800`; row stride `$01`.

```asm
            ORG     $D800
            DB      $78
            ORG     $D801
            DB      $F4
            ORG     $D802
            DB      $E2
```

#### 2. Program the Pattern Board

Program Magic first, then the Pattern Board.

![CPU Board — Magic registers](images/expand-magic.svg)

Expansion colors map monochrome zero to color 0 and one to color 3.

![Pattern Board PCB](images/expand-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$4F`; destination counter starts at `$1100`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/expand-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement +1, followed by row adjustment +79 bytes.

Writes use the Magic address window; the physical graphics RAM address is the write address plus `$4000`.

#### 4. Destination RAM

![Destination RAM](images/expand-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$5100: 3F C0
$5150: FF 30
$51A0: FC 0C
```

---

### Reverse Bus Transfer (Screen Readback)

D0 exchanges read and write roles: the destination counter reads screen RAM and the source counter writes consecutive Work RAM bytes.

#### 1. Source RAM

![Source RAM](images/reverse-source.svg)

Source bytes at `$5100`; row stride `$50`.

```asm
            ORG     $5100
            DB      $15,$40
            ORG     $5150
            DB      $AB,$90
            ORG     $51A0
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Magic programming: Not required. The transfer bypasses the Magic Function Generator.

![Pattern Board PCB](images/reverse-pcb.svg)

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
```

Width counter = `$01` (2 transfer positions). Row adjustment = `$4F`; destination counter starts at `$5100`.

#### 3. Execute the Transfer

```asm
            LD      A,$02
            OUT     ($7E),A     ; 3 rows - START
```

![Transfer](images/reverse-transfer.svg)

The destination-counter row displacement is +$50: within-row displacement +1, followed by row adjustment +79 bytes.

In this mode the destination counter is the read counter. The source counter is the write counter.

#### 4. Destination RAM

![Destination RAM](images/reverse-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$D800: 15 40
$D802: AB 90
$D804: FF E4
```

### Work RAM Transfer

Six consecutive bytes are copied from Work RAM at `$D800` to Work RAM at `$D900`. This is a general memory copy, with no graphics or Magic processing. The pixel colors illustrate packed data only; nothing is displayed.

#### 1. Source RAM

![Source RAM](images/workram-source.svg)

Source bytes at `$D800`; row stride `$02`.

```asm
            ORG     $D800
            DB      $15,$40
            ORG     $D802
            DB      $AB,$90
            ORG     $D804
            DB      $FF,$E4
```

#### 2. Program the Pattern Board

Magic programming: Not required. The transfer bypasses the Magic Function Generator.

![Pattern Board PCB](images/workram-pcb.svg)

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
```

Width counter = `$05` (6 transfer positions). Row adjustment = `$01`; destination counter starts at `$D900`. The six bytes form one PTB row, grouped into pairs in the diagrams for comparison with earlier examples.

#### 3. Execute the Transfer

```asm
            LD      A,$00
            OUT     ($7E),A     ; 1 row - START
```

![Transfer](images/workram-transfer.svg)

The PTB writes `$D900–$D905` consecutively. The final row adjustment advances the internal destination counter to `$D906`; it does not write another byte.

#### 4. Destination RAM

![Destination RAM](images/workram-destination.svg)

Expected bytes after transfer (other addresses unchanged):

```text
$D900: 15 40
$D902: AB 90
$D904: FF E4
```

---


## 5. How DNA Used the Pattern Board

The original Wizard of Wor disassembly contains five identified immediate writes to `PBSTAT` that implement the following transfer families. This is a static inventory, not a complete audit of every possible indirect I/O instruction.

| Routine | PTB mode | Use |
|---|---|---|
| `Sys_Init` | `$22` | Clear display memory with constant source |
| `printstr` | `$26`, `$16` | Expanded characters, with alternate orientation |
| `Draw_Actor_Record` (`$0B92`) | `$0C`, `$1C`, `$2C`, `$3C` | Actor graphics with flush and orientation |
| `Pattern_Board_Draw_Vertical_Line` (`$18A8`) | `$22` | Vertical lines |
| `Pattern_Board_Blit_Rectangle` (`$191B`) | `$22` | Rectangle fills, including radar grid |

### Screen Clearing — `Sys_Init` (X1)

DNA clears the entire 320 × 204 display through the Magic window. Both expansion colors are zero, so the incoming source data does not matter. The PTB keeps its source address fixed and walks the screen forward. The routine does not even reload the source counter.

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

The width counter is 79, the height counter 203, and the row adjustment 1: 16,320 writes to the visible framebuffer. The unused tail of graphics RAM is not included. The following Work RAM initialization in the original routine uses `LDIR`, not the PTB.

### Text Rendering — `printstr` ($0462)

The font stores one monochrome byte per scanline. For each ten-row glyph, the PTB repeats the source byte twice, while Magic expands its two nibbles into eight two-bit pixels. DNA selects either forward or reversed traversal according to the cabinet orientation.

| Setting | Forward | Alternate orientation |
|---|---|---|
| Magic | `$08` | `$48` |
| PTB | `$26` | `$16` |
| Row adjustment | `$4F` | `$B1` |
| Width / height | `$01` / `$09` | `$01` / `$09` |

```asm
        ld      a,$01
        out     (PBXWIDE),a
        ld      a,$09
        out     (PBYHIGH),a
```

Two write positions per row produce eight pixels, and ten rows produce the complete character. The caller supplies expansion colors and the destination appropriate to the orientation.

### Actor Graphics — $0B92

The actor renderer uses five packed source bytes per scanline (20 pixels) and eighteen rows. It programs width `$05` and height `$11`, so six write positions per row include the flush byte. The software selects destination direction from the descriptor's horizontal and vertical orientation bits. It uses Magic for the pixel-level flop and shift, and the PTB for byte-level traversal. This is a compact example of why the two devices work well together.

For a five-byte source row with flush, the destination row adjustment is based on five within-row steps: normal `$4B`, horizontal flop `$55`, vertical flip `$AB`, both `$B5`. The corresponding modes are `$2C`, `$0C`, `$3C`, `$1C`. The caller must choose the appropriate starting corner.

### Vertical Lines — $18A8

The vertical-line helper uses mode `$22`, a fixed source address (DE), destination HL, width counter `$01` and row adjustment `$4F`. C contains the height counter. It writes two bytes per row, not one; the caller chooses the source mask and Magic settings. With expansion enabled, the two writes expand the high and low nibbles of the same byte.

```asm
        ld      a,$4F
        out     (PBXMOD),a
        ld      a,$01
        out     (PBXWIDE),a
        ld      a,c
        out     (PBYHIGH),a
        ret
```

### Reusing the Rectangle Helper — $191B

The helper at `$191B` begins by selecting mode `$22`. Its alternate entry at `$191F` leaves the mode selected by the caller. The following excerpt shows the alternate entry using the existing DNA port symbols:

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

DE is the source, HL the destination, B the width counter and C the height counter. The helper uses forward 80-byte-stride addressing; use explicit register programming for other row directions. The radar builder calls the helper repeatedly to draw its fixed layout. The same code can be reused by a new program without assembling the original ROM's source.

## 6. Inside MAME

MAME 0.289 provides a useful executable description of the hardware. `astrocde.cpp` defines the memory and port maps, while `astrocde_v.cpp` implements PTB and Magic behavior. In the PTB write handler, register offset 6 (port `$7E`) stores the height and invokes `execute_blit()` synchronously.

The blit loop performs one read and one write per transfer position, except that a flush substitutes zero for the read. The read and write use the CPU's program address space. Consequently the PTB does not call Magic directly; the address map dispatches the write.

![Direct Graphics RAM transfer](images/mame-direct.svg)

A write to `$5100` reaches the shared video RAM directly. A write to `$1100` invokes `astrocade_funcgen_w()`. For ordinary Magic operations, that handler transforms the data and writes to `$4000 + offset` before returning to the PTB loop. In rotation mode the first four writes instead accumulate the tile and return without writing graphics RAM.

![Magic transfer with nested memory write](images/mame-magic.svg)

The relevant MAME call sites are `space.read_byte(busaddr)` and `space.write_byte(busaddr, busdata)`. Magic's final write is `space.write_byte(0x4000 + offset, data)`. These are ordinary address-space accesses; no explicit call from `execute_blit()` to `astrocade_funcgen_w()` is required.

MAME charges four CPU cycles per transfer position, including flush positions, and deducts the accumulated count with `adjust_icount(-cycles)` at completion. It does not simulate every individual electrical bus transition. For comparison, Z80 `LDIR` takes 21 T-states per repeated byte and 16 for the final byte. PTB register setup adds overhead, so the advantage depends on block size and what other processing the transfer replaces. Treat this as a model-based comparison, not a measured board benchmark.

## 7. Practical Programming

### Cross-ROM Calls

Zmac v1.3 can assemble a program spread across multiple ROM regions. Existing ROM routines can be called using their addresses, without their source. For example, the following snippet assumes the display is initialized, the source bytes are available at `$D800`, and the original X2 and X3 ROMs are installed:

```asm
PTB_SETUP   EQU     $191F
DRAW_MARKER EQU     $27B5

        xor     a
        out     ($0C),a
        ld      a,$24
        out     ($7A),a
        ld      de,$D800
        ld      hl,$1100
        ld      bc,$0102
        call    PTB_SETUP

        ld      hl,$5104
        ld      c,$FF
        call    DRAW_MARKER
```

The first call copies the six-byte example into three scanlines. The second calls the original X3 radar marker routine, which writes four consecutive scanlines at an 80-byte stride, producing a 4 × 4 pixel mark. It changes B, DE and HL. These snippets assume a valid stack and initialized hardware; they are not complete boot ROMs.

For a program using X1 and X4, place startup at `ORG $0000` and the second region at `ORG $3000`. A byte at `$0FFF` and `$3FFF` ensures the ROM boundaries are represented. An `ORG` gap in the demonstrated Zmac v1.3 workflow is zero-filled; `DB $FF` at the end is an end marker, not a way to fill the entire gap with `$FF`. Preserve original ROMs and replace only the intended files in a separate test ZIP.

```sh
zmac demo.asm
dd if=demo.bin of=wow.x1 bs=4096 skip=0 count=1
dd if=demo.bin of=wow.x4 bs=4096 skip=3 count=1
```

On Windows PowerShell, the same extraction is:

```powershell
zmac demo.asm
$rom = [IO.File]::ReadAllBytes("$PWD\demo.bin")
[IO.File]::WriteAllBytes("$PWD\wow.x1", [byte[]]$rom[0..4095])
[IO.File]::WriteAllBytes("$PWD\wow.x4", [byte[]]$rom[12288..16383])
```

### Watchdog

Reading port `$10` also services the watchdog. A standalone diagnostic can hold its finished display by repeatedly reading this port:

```asm
COINPORT EQU $10
hold:   in      a,(COINPORT)
        jr      hold
```

In the original game, `Service_Main_Frame_Work` at `$09D1` reads this port to check the tilt switch. The VRAM diagnostic also deliberately reads it while preserving AF using `EX AF,AF'` around the read. For a larger program, service the watchdog during regular processing and long operations. A periodic interrupt that always services it can mask a stalled foreground loop.

### Beyond Graphics

The PTB can copy or fill ordinary Work RAM because it uses the shared memory bus. A direct Work RAM write does not invoke Magic. To transform packed data using Magic and retrieve the result in Work RAM, a program could use a reserved Graphics RAM area as scratch space, then copy the transformed bytes back. This is a potential application, not a qualified performance improvement. Avoid visible display areas, stack and existing game allocations.

## References

- [Midway Card Rack System Manual (1980)](https://arcarc.xmission.com/PDF_Arcade_Bally_Midway/Midways_Card_Rack_System_Part_1.pdf), Pattern Board and Data Chip theory of operation.
- [Bally System Description](https://ballyalley.com/ml/ml_docs/Bally_System_Description-Searchable.pdf), original system and Magic graphics documentation.
- [Wizard of Wor disassembly](https://github.com/astrocadester/WizardOfWor/blob/main/src/wow_disassembly.asm), original DNA software with reconstructed labels.
- MAME 0.289: [address maps](https://github.com/mamedev/mame/blob/mame0289/src/mame/bally/astrocde.cpp) and [Pattern Board / Magic implementation](https://github.com/mamedev/mame/blob/mame0289/src/mame/bally/astrocde_v.cpp).


