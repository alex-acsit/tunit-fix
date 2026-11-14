# T Unit cores with the NVRAM save fix

blahm1d's Midway T Unit cores for MiSTer (`blahm1d_tunit`: Mortal Kombat, NBA Jam,
NBA Jam TE, Judge Dredd; `blahm1d_tunitdcs`: Mortal Kombat II), rebuilt with one fix:
**settings and high scores now save**, so the games stop showing the CMOS error on
every start.

## The bug

When the MiSTer saves a game's NVRAM, it reads the core's 16 KiB CMOS one byte at a
time. In `rtl/tunit/tunit_nvram_bridge.sv` the CMOS address only followed the MiSTer's
address while a save was being *restored*; the rest of the time, including while
it was being *saved*, it stayed on the power-on clear's last address (0x3FFF). Every
saved `.nvm` file was therefore 16 KiB of one repeated byte, and the game rejected
it on the next start. The Wolf and Y Unit cores use the right form, which is what
the patch adopts:

```
- assign nvram_ext_addr = nvram_restore_write ? ioctl_addr[13:0] : clear_addr;
+ assign nvram_ext_addr = (clearing && !nvram_download) ? clear_addr : ioctl_addr[13:0];
```

Restores and the power-on/manual clear address the CMOS exactly as before; only a
save changes. A simulation of the bridge with a 16 KiB image read back 16,320 of
16,384 bytes wrong before the patch and none after.

## Second fix: restoring a save

With the first fix the saved file was correct, but NBA Jam still showed "CMOS INVALID --
FACTORY SETTINGS RESTORED" on every start, while a plain reset (no reload) came up "CMOS
OK". So the game's own writes worked and the restore from the MiSTer did not. The restore
(and the power-on clear) wrote the 16-bit CMOS RAM one byte lane at a time with part-select
writes, `nvram_mem[a][15:8] <= ...`, which reach Quartus as plain Verilog after sv2v, where
byte-enable RAM inference is not defined. `patches/0002` holds the low byte and writes the
whole word when the high byte arrives, so every write to the RAM is a full word. The two
forms simulate identically; the difference is only in what Quartus builds.

## Contents

- `sources/tunit/`: blahm1d's published source for `blahm1d_tunit_20260922.rbf`
  ("R7E announcer fix", SHA-256 a7724b6b…). Built as the ADPCM variant.
- `sources/tunitdcs/`: source for `blahm1d_tunitdcs_20260923.rbf` ("DCS sound fix",
  SHA-256 f7c8861d…). Built as the DCS variant.
- `patches/`: applied to both before building.
- `ci/build.sh`: sv2v netlist step, Quartus 17.0 compile with blahm1d's project and
  seed, and a timing gate (every STA slack must be ≥ 0, or no RBF is published).
- `.github/workflows/build.yml`: builds both and publishes a release.

## Installing

Copy the two `.rbf` files from the latest release to `/media/fat/_Arcade/cores/`.
They're dated today, so the MiSTer uses them instead of blahm1d's 2026-09 builds; the
`.mra` files don't change. Each game shows the CMOS screen once more (its old save is
the broken one); quit it normally and it starts cleanly from then on. To go back,
delete the two files.

When blahm1d publishes a newer T Unit build, it will take over (newer date). Check
whether it includes this fix before removing these.

## Licence

The cores are GPL (see `LICENSE` and each source tree's `COPYING`); this repository is
their corresponding source.
