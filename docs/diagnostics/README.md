# Wizard of Wor Diagnostics

Original game diagnostics and the separate Midway service equipment used to test Wizard of Wor. Source: [wow_disassembly.asm](../../src/wow_disassembly.asm).

## Resident Service Path

The command dispatcher samples COINPORT ($10). At L0088, bit 3 selects the diagnostic escape; the dispatcher checks Game_Mode and only jumps to `diags` when the game is not in progress.

| Entry | Observed operation |
| --- | --- |
| `diags`, L0109, L010E | Disable interrupts, initialize the high-ROM subsystem if present and run the stackless screen test. |
| `vramtest` | Fill $4000–$7FFF upward using LDIR and check the propagated byte; invert it, fill downward using LDDR and check again. Between sweeps read port $10. |
| `Game_Entry`, L012F–L016F | Establish the stack in VRAM, test static RAM $D000–$D3FF and report status. |
| `romcheck`, L01A7 | Sum each 4 KB ROM modulo 256 and display letters for failures. |
| `diagloop` | Input display for controls, coin/start/slam and DIP switches. |
| L0302–L0314 | Both start inputs active advances to the alignment grid at $AF80; switching service off resets the game when still on the input screen. |
| `Service_Diagnostic_Sound_Test` ($8481) | Separate high-ROM path supplies both sound generators with live cabinet/DIP input patterns. |

The screen test starts at $80 and shifts right through $01, checking propagation in both directions. It is not a per-address independent comparison. The static test propagates $FF upward and $00 downward across 1 KB after writing $A5 to the protected-RAM unlock port $5B; it checks the final readback of each sweep and then ORs all bytes to verify zero. A final $55 test targets $D045. This is destructive to saved RAM.

ROM checks cover seven resident 4 KB devices in English mode. Foreign mode adds X11 at $C000, bypassing VRAM and the empty $B000 socket; X11 uses its own checksum expectation.

## Universal Tester

The original [Wizard of Wor service data sheet](https://arcarc.xmission.com/Test%20Equipment/Bally%20Midway%20Universal%20Tester/ds%20wizard%20of%20wor.pdf) identifies:

| Component | Part number |
| --- | --- |
| Program ROM | 0917-00803-3800 |
| Game harness | A917-00030-0013 |
| Overlay | 0917-00901-06XF |
| CCR/audio interface | A084-91549-C917 |
| Video cable | A917-00030-0015 |

WIZOFWOR.716 is a 2,048-byte fixture EPROM (SHA-256 `9562a1d7b9c113ab33311c213d865a178f93189ecae50fc982f81e220068e1d6`). It is not a game PROM. The [Universal Tester archive](https://arcarc.xmission.com/Test%20Equipment/Bally%20Midway%20Universal%20Tester/) contains the original service kit material.

The dedicated RAM and Pattern Test card-rack boards are a separate system. The original PROMs remain outstanding. See [Card Rack System Part 1](https://arcarc.xmission.com/PDF_Arcade_Bally_Midway/Midways_Card_Rack_System_Part_1.pdf).

## Qualification

- Record board revision, cage slot, ROM set and cabinet variant (upright/cabaret/cocktail).
- Observe screen test, static-RAM result, ROM letters, both joystick/fire inputs, DIP switches and grid in MAME and, when available, on hardware. Record exact failure appearance and entry/exit behavior.
- Compare resident video-test behavior with dedicated RAM and Pattern Test diagnostics when original PROMs are acquired. Do not equate the resident grid with a complete Pattern Transfer Board test.
- Record harness connector orientation, keying and continuity with power off before powered use.

This is a static source trace. No emulator run, powered harness test, or new original PROM dump is claimed.
