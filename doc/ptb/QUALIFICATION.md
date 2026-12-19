# Wizard of Wor Lab — PTB Qualification

## Qualification session

Launch from the WizardOfWor repository root:

```sh
mame wow -rompath roms -console -window \
  -autoboot_script tools/Lua/wow_lab/wow_lab.lua
```

First exercise the existing Sprite Browser: normal, shifts 1–3, horizontal flop, vertical flip, both, OR/XOR and reset. Capture MAGIC TRACE records and actual port writes ($0C, $19, $78–$7E) through the shared Astrocade probe. Compare with original Draw_Actor_Record at $0B92. Then qualify the ten illustrated operations using a dedicated native Z80 test module (not yet implemented).

## Test 10 — Work RAM Transfer

- [ ] Reserve nonoverlapping six-byte source/destination buffers and guard bytes in the dedicated module's RAM map. Documentation uses $D800 and $D900; do not overwrite the existing Sprite Browser's allocations.
- [ ] Initialize source to `15 40 AB 90 FF E4`; destination to a sentinel such as $A5.
- [ ] Execute native OUT sequence: $78=00, $79=D8, $7A=24, $7B=00, $7C=D9, $7B=01, $7D=05, $7E=00 (adjust address bytes if relocated).
- [ ] Capture actual I/O writes in order, including both $7B writes.
- [ ] Verify all six destination bytes exactly match source; verify source and adjacent guard bytes unchanged.
- [ ] Verify graphics RAM unchanged across the isolated transfer, excluding unrelated rendering/interrupt activity. No Magic or expansion register writes are needed.
- [ ] Record PASS/FAIL and actual bytes; compare against the documentation.

Optional follow-up: compare PTB transfer timing with LDIR for larger safe buffers; separately test Magic-window scratch processing and readback. Neither is required for Test 10.

## Publication checks

- Verify each of the ten modes in native Z80/MAME and on hardware where available.
- Compare expected and actual RAM bytes and guard bytes; capture port traces.
- Confirm physical board details against schematics before claiming electrical timing.
- Assemble cross-ROM example with Zmac v1.3 before describing it as tested.
