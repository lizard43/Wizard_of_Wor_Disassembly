# PTB Transfer Tests

Runs the ten illustrated transfers in the [PTB programming guide](../../../docs/ptb/PATTERN_BOARD.md) using native Z80 instructions in MAME.

## Run

Requires MAME 0.289 or later and a working Wizard of Wor ROM set. From the repository root:

```bash
mame wow -rompath roms -window -nothrottle \
  -seconds_to_run 15 \
  -autoboot_script tools/Lua/ptb/qualify.lua
```

Use the ROM path appropriate to your installation. Run in a dedicated MAME session: the script takes over display and Work RAM.

The script prints the observed port writes and destination bytes for each test. Expected result:

```text
[PTB] RESULT 10/10 PASS
```

`test-vectors.lua` contains the inputs, ordered port writes and expected bytes from the guide. The tests verify source and guard memory as well as destination bytes.
