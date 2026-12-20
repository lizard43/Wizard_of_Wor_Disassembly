# PTB Qualification

## Status

| Check | Result |
|---|---|
| WoW routine excerpts and port sequences | Checked against the repository disassembly |
| Register semantics | Checked against MAME 0.289 executable logic |
| Ten illustrated transfers | All ten expected memory results reproduced by an independent calculation |
| Native Z80 execution in MAME | PASS — 10/10 on 2026-12-20, using the local WoW ROM set |
| Physical Pattern Board | Pending |

The illustrated examples are constructed test cases, not ROM routines. Both the independent calculation and native Z80 execution in MAME now agree with every documented transfer. Original ROM routine tracing and physical-board qualification are separate checks.

## Recorded Run — 2026-12-20

[Complete console transcript](qualification-20261220.txt)

Result: **10/10 PASS**. All ordered port writes, resulting memory bytes, source preservation and guard checks passed.

MAME reported an X2 checksum mismatch: expected CRC 9be93215, found 0b408255. The ten cases execute their own Z80 instructions in Work RAM rather than calling the X2 ROM helper; the result qualifies those cases in MAME, not the altered X2 image or original-ROM routines. The MAME version was not printed in the supplied transcript.

## Run the ten examples

From the repository root, using the normal original or reconstructed WoW ROM set and MAME 0.289:

```bash
set -o pipefail
mame wow -rompath roms -window -nothrottle -seconds_to_run 15 \
  -autoboot_script doc/ptb/qualify.lua 2>&1 | tee /tmp/ptb-qualification.log
grep -Fx '[PTB] RESULT 10/10 PASS' /tmp/ptb-qualification.log
```

If using the original archive in `roms/original`, set the appropriate ROM path for the working MAME installation. Use a dedicated emulator session, not a running game or Lab session.

The script waits for the game to initialize, then loads a small Z80 program into Work RAM at $D400. It runs the exact LD A / OUT sequences from the guide; Lua initializes source bytes and checks results but does not perform the transfers. No ROM is patched. The program disables interrupts and services the watchdog while waiting for the next test.

For each case the runner:

- Initializes all 16 KB of Graphics RAM and $D800–$D9FF to a sentinel, then loads source data.
- Captures actual Z80 I/O writes to $0C, $19 and $78–$7E, including both $7B writes.
- Checks every byte in those two memory ranges, including source and guard bytes.
- Prints observed port writes and destination bytes, then PASS or FAIL.

A missing final summary is **not** a pass. Retain the log, MAME version and the ROM identity.

## Native DNA routines

The exact setup of Sys_Init, printstr, Draw_Actor_Record, the vertical line helper and the rectangle helper was checked statically against the WoW disassembly. The guide's actor orientation values agree with the ROM's modulo calculation.

For further runtime tracing, use the existing WoW Lab Sprite Browser with its Magic trace and I/O probe:

```bash
mame wow -rompath roms -console -window \
  -autoboot_script tools/Lua/wow_lab/wow_lab.lua
```

Exercise the four orientations, shifts 1–3 and XOR erasure. Compare the actual $0C and $78–$7E writes with Draw_Actor_Record at $0B92. The guide's constructed call to the original $191F entry also needs a separate run if presented as a tested program.

## Before publication

- [x] Record a 10/10 native MAME pass and preserve the actual port/byte log.
- [ ] Repeat with a checksum-matched original ROM set when qualifying original ROM calls.
- [ ] Trace the original sprite and font routines.
- [ ] Cross-check board behavior against the Card Rack System Manual; qualify on physical hardware when available.
- [ ] Keep emulator timing estimates distinct from hardware measurements.
