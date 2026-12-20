# YabaSanshiro standalone for Leaf

This repository builds the non-libretro `retro_arena` YabaSanshiro frontend for
the Miniloong Pocket 1 (RK3566/Cortex-A55). The port is pinned to the
revision carried by ROCKNIX and builds with the shared UMRK xylem toolchain,
GLES 3, SDL2, and the AArch64 devMiyax dynarec.

```sh
make build-mlp1
make verify-mlp1
make package-release
```

`workdir/` contains the ignored, patched upstream checkout. Build products and
provenance are written below `output/mlp1/`.

`make package-release` produces both the MLP1 binary package and a GPL source
archive. The source archive contains the exact patched upstream tree, recursive
submodules, the pinned nlohmann/json and libchdr sources, this repository's
build and packaging code, build provenance, licence texts, and `SHA256SUMS`.
Publish that archive and its `.sha256` file before the matching Leaf binary
release. Leaf records a direct link to the exact asset; the public repository
alone is not treated as the release's self-contained source artifact.

The `Publish corresponding source` workflow handles this for each Leaf
release. When `main` already has a published source release, the workflow
reuses it: nothing is rebuilt or uploaded, and the Leaf tag is added to that
release's `Leaf releases:` notes line. The run summary names the source tag to
pass to the Leaf build as `YABASANSHIRO_SOURCE_TAG`.

Leaf release builds set `YABASANSHIRO_SOURCE_URL` and
`YABASANSHIRO_SOURCE_SHA256` so the runtime package records the exact source
asset published by this repository. Local development packages point at the
repository and leave the source checksum empty.

The MLP1 wrapper forces YabaSanshiro's native 90-degree gameplay rotation and
uses a small NanoGUI-only transform for the native menu. Normal gameplay does
not incur a framebuffer rotation copy. HLE BIOS is the default because the
pinned reference revision black-screens Shining Force III with the tested
external BIOS; set `YABASANSHIRO_BIOS_MODE=external` for an explicit
compatibility test. Direct wrapper callers use
`$BIOS_PATH/SATURN/saturn_bios.bin`; Leaf's picker can select any 512 KiB file
below `BIOS/SATURN/`.

Configuration stays below `$USERDATA_PATH/yabasanshiro`; the wrapper exports
the source patch's backup and state overrides so `backup.bin` is written to
`$SAVES_PATH/YabaSanshiro` and native `.yss` files to
`$STATES_PATH/YabaSanshiro`.

RetroArch remains Leaf's default Saturn emulator. The standalone build is an
optional, faster route. The release owner has approved distribution of the
GPL-covered program under GPLv2 without imposing the conflicting upstream
EULA; see `licenses/DISTRIBUTION-BASIS.md`.

The MIT license in this repository covers UMRK's build and packaging code, not
the separately fetched emulator source or the resulting binary.
