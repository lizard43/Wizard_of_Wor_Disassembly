# Pattern Transfer Board

The Wizard of Wor Pattern Transfer Board (PTB) moves graphics data between memory addresses. The original DNA program uses it for screen clearing, line and rectangle fills, native text and actor bitmaps.

## Native Software

Initial static audit of [wow_disassembly.asm](../src/wow_disassembly.asm) at base commit `01d87871bf5264c1164df9a4d1c51e19010e3dfb` identifies five explicit sequences writing PBSTAT:

| Routine | Mode | Purpose |
|---|---|---|
| printstr | $26 / $16 | Expanded glyphs, forward / mirrored |
| Sys_Init | $22 | Clear screen |
| Draw_Actor_Record | $0C / $1C / $2C / $3C | Actor bitmap drawing, orientation dependent |
| Pattern_Board_Draw_Vertical_Line ($18A8) | $22 | Vertical line |
| Pattern_Board_Blit_Rectangle ($191B) | $22 | Rectangle fill |

This is an inventory of symbolic immediate port writes, not yet an exhaustive decoded-ROM audit of indirect I/O. The actor routine writes width $05 and height $11, corresponding to six destination bytes by eighteen rows under the zero-based counter interpretation. Its mode is derived from Magic control bits 6 and 7, with source and destination pointers read from the graphics record. The text routine selects $26 or $16, writes width $01 and height $09 and selects modulo $4F or $B1.

The rectangle helper at $191B selects $22; $191F begins the same sequence after mode selection. It takes DE = source, HL = destination, B = width counter, C = height counter, and writes modulo $50-B. Draw_Radar_Grid uses seven calls and one fall-through into that helper. The source label Vertical_Line_Source_Pattern at $1937 contains $FF,$00 in our reconstruction.

## Register Reference

See [wow_equates.include](../src/wow_equates.include) for the existing port names.

| Port | Name | Function |
|---|---|---|
| $78 | PBLINADRL | Source low |
| $79 | PBLINADRH | Source high |
| $7A | PBSTAT | Transfer mode |
| $7B | PBXMOD | Destination low before $7C; row adjustment afterward |
| $7C | PBAREADRH | Destination high |
| $7D | PBXWIDE | Width counter |
| $7E | PBYHIGH | Height counter; starts transfer |

Working interpretation for forward unexpanded transfers: mode $24 advances source and destination, dimensions are counter plus one, and row adjustment is stride minus width counter. Cross-check against the operating manual, [MAME implementation](https://github.com/mamedev/mame/blob/master/src/mame/bally/astrocde_v.cpp), and runtime results before finalizing bit descriptions. Existing assembly comments describe some counters as literal dimensions and some PTB bits as Magic-style flips; audit those comments separately.

## MCM Test 5

Motivation: [AstroHRman, AtariAge, Reply 18, December 11, 2026](https://forums.atariage.com/topic/392328-programming-hi-res-graphics-on-mames-wizard-of-wor-coin_op-emulation/). His handwritten test uses these eighteen packed 2bpp bytes:

```asm
    DB $FF,$00,$AA,$00,$55,$00
    DB $00,$55,$00,$FF,$00,$AA
    DB $FF,$AA,$00,$00,$55,$55
```

Proposed test: Magic $00, PTB $24, DE=$03AB (his pattern address), HL=$1100 (chosen Magic destination), BC=$0502, CALL $191F. Expected row adjustment $4B. Expected screen RAM rows $5100, $5150, $51A0, six bytes each. Test with sentinel bytes immediately outside the expected rectangle, verify exact bytes and untouched surroundings, and capture a screenshot using the initialized palette. This is a proposed test, not a recorded MAME result.

## Research Sequence

1. Complete decoded-ROM port and caller audit; resolve graphics records and attract-mode paths.
2. Reconcile mode bits, counters, row adjustments and Magic expansion with the manual and MAME 0.289.
3. Build a minimal isolated diagnostic reproducing MCM's test, with a hexadecimal listing suitable for hand entry.
4. Run under MAME, verify VRAM and capture a screenshot; compare original actor and text transfers.
5. Correct source comments without changing emitted bytes. Consolidate this reference and prepare a forum response with verified results.

Keep original ROMs and normal build scripts unchanged. Experimental code belongs under tools; no GitHub Actions. Static source inspection completed for the five explicit sequences above. No MAME execution or build verification has been performed in this checkpoint.
