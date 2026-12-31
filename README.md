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

## The source archive of a Leaf release

Leaf's `make xylem-source-archives` makes this archive for each release, with
the ones of its other emulators, and names it
`Leaf-<version>-source-yabasanshiro.tar.gz`. Publish it in
[leaf-sources](https://github.com/Utility-Muffin-Research-Kitchen/leaf-sources),
in the release with that Leaf version's tag: the package's `README.txt` and
`manifest.json` send people there.

Leaf runs `make dist-source` here, after `make package-mlp1`. It builds nothing.
It stops when the package is missing or from another build, when `patches/` has
changed since that build, or when `workdir/` isn't the pinned source with those
patches. `make smoke-dist-source` tests that.

Leaf 0.14 and older took the source from this repository's own releases, made by
the `Publish corresponding source` workflow. Leaf 1.0 doesn't use that workflow.

## How it runs

The wrapper runs YabaSanshiro as a Wayland client and draws upright; the
compositor handles display orientation. HLE BIOS is the default because the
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
