# ata

Legacy / QEMU-compatible ATA Taskfile IDE controller IP (`RegIf` APB4 slave).

## Supported Features

- Classic Taskfile registers (`DATA`, `FEAT`, `SECCNT`, `LBA0..2`, `DEV_HEAD`, `CMD`, `STATUS`, `DEVCTL`).
- `0xEC` IDENTIFY DEVICE, `0x20` READ SECTORS, `0x30` WRITE SECTORS, `0xE7` FLUSH CACHE, and optional 48-bit LBA (`lba48` feature with `0x24`/`0x34` EXT commands).
- Authentic `DEVCTL.SRST` soft reset and `DEVCTL.nIEN` interrupt mask control.
