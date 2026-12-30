# DNA Design Reference — Wizard of Wor

Reusable design techniques recovered from the original implementation. Original locations identify the mechanism; reuse notes describe applications for new development. Detailed implementation remains in the linked reference.

| ID | Pattern | Original implementation | Reuse | Reference |
| --- | --- | --- | --- | --- |
| WW-D01 | Native return-chain dispatch | `$007E`, IY stream cursor | Address-based command sequences and native handlers with a shared continuation. | [Source / reference](../docs/ARCHITECTURE.md#dispatch) |
| WW-D02 | Nested command streams | `Enter_Nested_Command_Stream`, `Leave_Nested_Command_Stream` | Shared initialization and presentation substreams with explicit parent cursor preservation. | [Source / reference](../docs/ARCHITECTURE.md#nested-commands) |
| WW-D03 | Repeat-service command | `$1F61` rewinds IY by two bytes | Cooperative high-level sequences that repeat a service step while the native engine processes events. | [Source / reference](../docs/ARCHITECTURE.md#real-time-gameplay) |

See the [DNA Design Reference index](https://github.com/astrocadester/astrocadester/blob/main/dna-design-reference.md) for related implementations. Add established discoveries here with stable IDs, source locations, reusable applications and hardware or runtime preconditions.
