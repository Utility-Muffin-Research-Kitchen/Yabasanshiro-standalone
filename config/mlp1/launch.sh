#!/usr/bin/env bash
set -euo pipefail
# LOG-SAFE-1. The session log lives on a FAT card and can go unwritable (a bad
# cluster chain, a full card, or the FAT32 4 GiB per-file ceiling). stdout and
# stderr here are inherited from the launcher and point at that file. Under
# set -e a failed echo would abort this script and the game would never start,
# so probe both once and fall back to /dev/null, then never let a log write
# decide whether a game launches.
leaf_log_probe() {
    # A real byte, not a zero-length write: a 0-byte write can succeed without
    # touching the device and would not detect EIO/EFBIG. The subshell ignores
    # SIGXFSZ: past a file-size rlimit the kernel raises it, and its default
    # action would kill this shell before the write could fail with EFBIG.
    ( trap '' XFSZ; printf '\n' ) 2>/dev/null
}
leaf_log_probe >/dev/null 2>&1 || true
if ! leaf_log_probe; then
    exec >/dev/null
fi
if ! leaf_log_probe >&2; then
    exec 2>/dev/null
fi

log() { ( trap '' XFSZ; printf '%s\n' "$*" ) 2>/dev/null || true; }

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [ -n "${UMRK_ENV_FILE:-}" ] && [ -f "$UMRK_ENV_FILE" ]; then
    # shellcheck source=/dev/null
    . "$UMRK_ENV_FILE"
elif [ -n "${SDCARD_PATH:-}" ] && [ -n "${PLATFORM:-}" ] &&
     [ -f "$SDCARD_PATH/.system/leaf/platforms/$PLATFORM/launcher/env.sh" ]; then
    # shellcheck source=/dev/null
    . "$SDCARD_PATH/.system/leaf/platforms/$PLATFORM/launcher/env.sh"
fi

if [ "$#" -ne 1 ]; then
    log "usage: $0 ROM"
    exit 2
fi
ROM_PATH="$1"
if [ ! -f "$ROM_PATH" ]; then
    log "YabaSanshiro ROM not found: $ROM_PATH"
    exit 1
fi

: "${PLATFORM:=mlp1}"
: "${SDCARD_PATH:=/mnt/sdcard}"
: "${USERDATA_PATH:=$SDCARD_PATH/.userdata/$PLATFORM}"
: "${SAVES_PATH:=$SDCARD_PATH/Saves}"
: "${STATES_PATH:=$SDCARD_PATH/States}"
: "${BIOS_PATH:=$SDCARD_PATH/BIOS}"
: "${LOGS_PATH:=$USERDATA_PATH/logs}"
: "${UMRK_RUNTIME_PATH:=${TMPDIR:-/tmp}/jawaka-runtime}"

APP_STATE_ROOT="$USERDATA_PATH/yabasanshiro"
HOME_DIR="$APP_STATE_ROOT/home"
ES_CONFIG_DIR="$HOME_DIR/.emulationstation"
YABA_CONFIG_DIR="$HOME_DIR/.yabasanshiro"
BACKUP_DIR="$SAVES_PATH/YabaSanshiro"
STATE_DIR="$STATES_PATH/YabaSanshiro"
LOG_DIR="$LOGS_PATH/yabasanshiro"
LOG_FILE="$LOG_DIR/sr0.log"
RUNTIME_DIR="$UMRK_RUNTIME_PATH/yabasanshiro"
DEFAULT_INPUT="$ROOT_DIR/defaults/es_temporaryinput.cfg"
DEFAULT_VERSION_FILE="$ROOT_DIR/defaults/config.version"
INSTALLED_VERSION_FILE="$APP_STATE_ROOT/.umrk-defaults-version"
INPUT_CONFIG="$ES_CONFIG_DIR/es_temporaryinput.cfg"

for required_path in \
    "$ROOT_DIR/bin/yabasanshiro" \
    "$DEFAULT_INPUT" \
    "$DEFAULT_VERSION_FILE"; do
    if [ ! -f "$required_path" ]; then
        log "YabaSanshiro package input missing: $required_path"
        exit 1
    fi
done

default_version="$(tr -d '[:space:]' <"$DEFAULT_VERSION_FILE")"
case "$default_version" in
    ''|*[!0-9]*)
        log "invalid YabaSanshiro defaults version: $default_version"
        exit 1
        ;;
esac

# Phase-2 is intentionally embedded-controller-only. Jawaka's private input
# namespace keeps the physical and virtual Loong devices (same name/GUID) from
# colliding, while this assertion prevents an unstable SDL instance mapping.
if [ "${JAWAKA_INPUT_ROSTER_COUNT:-}" != "1" ] ||
   [ "${JAWAKA_RETROARCH_JOYPAD_INDEX:-}" != "0" ]; then
    log "YabaSanshiro SR0 requires the one-device calibrated Jawaka roster"
    exit 1
fi

mkdir -p "$ES_CONFIG_DIR" "$YABA_CONFIG_DIR" "$BACKUP_DIR" "$STATE_DIR" \
    "$LOG_DIR" "$RUNTIME_DIR"
if [ ! -f "$INPUT_CONFIG" ]; then
    cp "$DEFAULT_INPUT" "$INPUT_CONFIG"
fi

installed_version=0
if [ -f "$INSTALLED_VERSION_FILE" ]; then
    installed_version="$(tr -d '[:space:]' <"$INSTALLED_VERSION_FILE")"
    case "$installed_version" in
        ''|*[!0-9]*)
            log "invalid installed YabaSanshiro defaults version: $installed_version"
            exit 1
            ;;
    esac
fi
if [ "$installed_version" -lt "$default_version" ]; then
    if [ "$installed_version" -lt 2 ]; then
        input_tmp="$INPUT_CONFIG.tmp.$$"
        sed '/name="select"/s/id="[0-9][0-9]*"/id="10"/' \
            "$INPUT_CONFIG" >"$input_tmp"
        mv "$input_tmp" "$INPUT_CONFIG"
    fi
    if ! grep -Eq 'name="select"[^>]*id="10"' "$INPUT_CONFIG"; then
        log "YabaSanshiro input config does not bind Leaf Menu to button 10"
        exit 1
    fi
    printf '%s\n' "$default_version" >"$INSTALLED_VERSION_FILE"
fi
if ! grep -Eq 'name="select"[^>]*id="10"' "$INPUT_CONFIG"; then
    log "YabaSanshiro input config does not bind Leaf Menu to button 10"
    exit 1
fi

# Leaf on its own OS (xylem) runs every game as a client of its Wayland
# compositor, and says so with LEAF_DISPLAY_SERVER=wayland; stock never sets
# it. The compositor owns the display and turns the picture for the panel, so
# YabaSanshiro draws upright, as on a TV. The pad there is the Leaf Gamepad:
# the Loong's buttons under another name and GUID, which the input config is
# looked up by, so it gets a copy of the Loong's entry, this player's own
# bindings included.
DISPLAY_IS_WAYLAND=0
if [ "${LEAF_DISPLAY_SERVER:-}" = wayland ]; then
    DISPLAY_IS_WAYLAND=1
    if ! grep -q 'deviceName="Leaf Gamepad"' "$INPUT_CONFIG"; then
        input_tmp="$INPUT_CONFIG.tmp.$$"
        awk '
            /<inputConfig/ { block = ""; collecting = 1 }
            collecting { block = block $0 "\n" }
            collecting && /<\/inputConfig>/ {
                collecting = 0
                if (block ~ /deviceName="Loong Gamepad"/)
                    loong = block
            }
            /<\/inputList>/ && loong != "" {
                gsub(/deviceName="Loong Gamepad"/, "deviceName=\"Leaf Gamepad\"", loong)
                gsub(/deviceGUID="[^"]*"/, "deviceGUID=\"060088f3464c00000100000000010000\"", loong)
                printf "%s", loong
            }
            { print }
        ' "$INPUT_CONFIG" >"$input_tmp" && mv "$input_tmp" "$INPUT_CONFIG"
        rm -f "$input_tmp"
    fi
fi

export HOME="$HOME_DIR"
export TMPDIR="$RUNTIME_DIR"
if [ "$DISPLAY_IS_WAYLAND" = 1 ]; then
    # The OS's SDL picks its own audio driver: there it is ALSA, whose default
    # device is PulseAudio's plugin, and PulseAudio is found by its own
    # client.conf.
    export SDL_VIDEODRIVER=wayland
else
    export SDL_VIDEODRIVER=kmsdrm
    export SDL_KMSDRM_REQUIRE_DRM_MASTER=1
    export SDL_AUDIODRIVER=pulseaudio
    export PULSE_SERVER="${PULSE_SERVER:-unix:/tmp/pulse-socket}"
fi
export YABASANSHIRO_BACKUP_PATH="$BACKUP_DIR/backup.bin"
export YABASANSHIRO_STATE_DIR="$STATE_DIR"
# Leaf says which screen the game is on (LEAF_DISPLAY_*, set by jawakad; unset
# means the built-in panel). The panel is a portrait part mounted sideways, so
# the picture and the menu are rotated for it; a TV needs neither. The rotation
# patch only checks that the variable exists, so on a TV it must be unset.
if [ "${LEAF_DISPLAY_OUTPUT:-panel}" = hdmi ] || [ "$DISPLAY_IS_WAYLAND" = 1 ]; then
    unset YABASANSHIRO_MLP1_ROTATE_90
else
    export YABASANSHIRO_MLP1_ROTATE_90=1
fi

# BIOS selection. Two callers, one behavior each:
#
#   Leaf's launcher resolves the user's choice and hands over an explicit
#   YABASANSHIRO_BIOS_FILE with MODE=external. That exact path is used, whatever
#   it is named and wherever on either card it lives, and it is only ever
#   quoted into bios_args -- never evaluated as shell.
#
#   A direct caller that sets no FILE keeps the original hle|external|auto mode
#   semantics over the standard $BIOS_PATH/SATURN/saturn_bios.bin. auto exists only for
#   those callers; the Leaf picker never offers it and never resolves to it.
#
# An explicit FILE is checked immediately before exec because a card can be
# pulled after the launcher validated it. Nothing here falls back: a selection
# the user made and cannot be honored is an error, not a silent switch to HLE
# or to some other image.
bios_args=()
bios_mode="${YABASANSHIRO_BIOS_MODE:-hle}"
selected_bios_path=""
selected_bios_source=standard
standard_bios_path="$BIOS_PATH/SATURN/saturn_bios.bin"

if [ -n "${YABASANSHIRO_BIOS_FILE+x}" ]; then
    explicit_bios="$YABASANSHIRO_BIOS_FILE"
    if [ -z "$explicit_bios" ]; then
        log "YABASANSHIRO_BIOS_FILE is set but empty"
        exit 2
    fi
    if [ "$bios_mode" != external ]; then
        log "YABASANSHIRO_BIOS_FILE requires YABASANSHIRO_BIOS_MODE=external, got: $bios_mode"
        exit 2
    fi
    if [ -L "$explicit_bios" ] || [ ! -f "$explicit_bios" ]; then
        log "selected Saturn BIOS is not a regular file: $explicit_bios"
        exit 1
    fi
    if [ ! -r "$explicit_bios" ]; then
        log "selected Saturn BIOS is not readable: $explicit_bios"
        exit 1
    fi
    # A raw Saturn BIOS is exactly 512 KiB: the emulator loads 0x80000 bytes.
    # Size is a shape check, not proof of authenticity or game compatibility.
    explicit_bios_size="$(wc -c <"$explicit_bios" | tr -d '[:space:]')"
    if [ "$explicit_bios_size" != 524288 ]; then
        log "selected Saturn BIOS is not a 512 KiB image (${explicit_bios_size} bytes): $explicit_bios"
        exit 1
    fi
    selected_bios_path="$explicit_bios"
    selected_bios_source=explicit
    selected_bios=external
    bios_args=(-b "$selected_bios_path")
else
    if [ -f "$standard_bios_path" ]; then
        selected_bios_path="$standard_bios_path"
    fi
    case "$bios_mode" in
        auto|external)
            if [ -n "$selected_bios_path" ]; then
                bios_args=(-b "$selected_bios_path")
                selected_bios=external
            elif [ "$bios_mode" = external ]; then
                log "external Saturn BIOS not found: $standard_bios_path"
                exit 1
            else
                selected_bios=hle
                selected_bios_path=""
            fi
            ;;
        hle)
            selected_bios=hle
            selected_bios_path=""
            ;;
        *)
            log "unsupported YABASANSHIRO_BIOS_MODE: $bios_mode"
            exit 2
            ;;
    esac
fi

cd "$RUNTIME_DIR"
# LOG-SAFE-1. The YabaSanshiro log lives on the same FAT card as the session
# log, so this redirect gets the same treatment: prove the file can take a real
# byte, then either log there or log nowhere, but never fail the launch on it.
if : >"$LOG_FILE" 2>/dev/null && leaf_log_probe >>"$LOG_FILE"; then
    exec >>"$LOG_FILE" 2>&1
else
    exec >/dev/null 2>&1
fi
{
    printf 'probe=sr0\n'
    printf 'resolution_cli_default=original\n'
    if [ "$DISPLAY_IS_WAYLAND" = 1 ]; then
        printf 'rotation=compositor\n'
    else
        printf 'rotation=mlp1-native-90\n'
    fi
    printf 'frameskip=upstream-default-enabled\n'
    printf 'bios_mode=%s\n' "$selected_bios"
    printf 'backup_path=%s\n' "$YABASANSHIRO_BACKUP_PATH"
    printf 'state_dir=%s\n' "$YABASANSHIRO_STATE_DIR"
    if [ "$selected_bios" = external ]; then
        printf 'bios_source=%s\n' "$selected_bios_source"
        printf 'bios_path=%s\n' "$selected_bios_path"
    fi
    printf 'roster_count=%s\n' "$JAWAKA_INPUT_ROSTER_COUNT"
    printf 'joypad_index=%s\n' "$JAWAKA_RETROARCH_JOYPAD_INDEX"
    printf 'rom=%s\n' "$ROM_PATH"
} || true

exec "$ROOT_DIR/bin/yabasanshiro" \
    -r 3 -i "$ROM_PATH" "${bios_args[@]}"
