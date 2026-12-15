#!/usr/bin/env bash
# S20 Ultra (z3s) donor-port preflight report.
# Reports firmware metadata and Android 17 review areas. Does not modify images.

set -euo pipefail

if [[ -z "${SRC_DIR:-}" || -z "${FW_DIR:-}" ]]; then
    echo "::error::Source buildenv.sh for z3s before running this script."
    exit 1
fi

source "$SRC_DIR/scripts/utils/common_utils.sh"

if [[ "${TARGET_CODENAME:-}" != "z3s" || "${TARGET_PLATFORM:-}" != "exynos990" ]]; then
    echo "::error::This audit is only for the z3s / Exynos 990 target."
    exit 1
fi

SOURCE_FIRMWARE_PATH="$(cut -d "/" -f 1 <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 <<< "$SOURCE_FIRMWARE")"
TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 <<< "$TARGET_FIRMWARE")"

SOURCE_ROOT="$FW_DIR/$SOURCE_FIRMWARE_PATH"
TARGET_ROOT="$FW_DIR/$TARGET_FIRMWARE_PATH"
SOURCE_BUILD_PROP="$SOURCE_ROOT/system/system/build.prop"
TARGET_BUILD_PROP="$TARGET_ROOT/system/system/build.prop"
TARGET_VENDOR_PROP="$TARGET_ROOT/vendor/build.prop"

for required_file in "$SOURCE_BUILD_PROP" "$TARGET_BUILD_PROP" "$TARGET_VENDOR_PROP"; do
    if [[ ! -f "$required_file" ]]; then
        echo "::error::Required extracted firmware file is missing: $required_file"
        exit 1
    fi
done

get_prop() {
    local file="$1"
    local key="$2"
    GET_PROP "$file" "$key" 2>/dev/null || true
}

SOURCE_ACTUAL_SDK="$(get_prop "$SOURCE_BUILD_PROP" "ro.build.version.sdk")"
SOURCE_ONEUI="$(get_prop "$SOURCE_BUILD_PROP" "ro.build.version.oneui")"
SOURCE_ANDROID="$(get_prop "$SOURCE_BUILD_PROP" "ro.build.version.release")"
SOURCE_MODEL="$(get_prop "$SOURCE_BUILD_PROP" "ro.product.model")"
SOURCE_DEVICE="$(get_prop "$SOURCE_BUILD_PROP" "ro.product.device")"
SOURCE_SOC="$(get_prop "$SOURCE_BUILD_PROP" "ro.soc.model")"
SOURCE_PATCH="$(get_prop "$SOURCE_BUILD_PROP" "ro.build.version.security_patch")"

TARGET_ACTUAL_SDK="$(get_prop "$TARGET_BUILD_PROP" "ro.build.version.sdk")"
TARGET_MODEL="$(get_prop "$TARGET_BUILD_PROP" "ro.product.model")"
TARGET_DEVICE="$(get_prop "$TARGET_VENDOR_PROP" "ro.product.vendor.device")"
TARGET_ANDROID="$(get_prop "$TARGET_BUILD_PROP" "ro.build.version.release")"

WARNINGS=0
REPORT=()

add_line() {
    REPORT+=("$1")
}

warn() {
    WARNINGS=$((WARNINGS + 1))
    add_line "> **Review required:** $1"
    echo "::warning::$1"
}

add_line "# S20 Ultra donor-port preflight"
add_line ""
add_line "| Field | Configured / extracted value |"
add_line "|---|---|"
add_line "| Target | \`$TARGET_CODENAME\` / \`$TARGET_PLATFORM\` |"
add_line "| Donor config profile | \`${SOURCE_CONFIG_PROFILE:-$TARGET_OS_SINGLE_SYSTEM_IMAGE}\` |"
add_line "| Target model | ${TARGET_MODEL:-unknown} |"
add_line "| Target vendor device | ${TARGET_DEVICE:-unknown} |"
add_line "| Target Android | ${TARGET_ANDROID:-unknown} (SDK ${TARGET_ACTUAL_SDK:-unknown}) |"
add_line "| Target configured API | ${TARGET_PLATFORM_SDK_VERSION:-unknown} |"
add_line "| Target firmware | \`$TARGET_FIRMWARE\` |"
add_line "| Donor model | ${SOURCE_MODEL:-unknown} |"
add_line "| Donor device | ${SOURCE_DEVICE:-unknown} |"
add_line "| Donor SoC | ${SOURCE_SOC:-not exposed in build.prop} |"
add_line "| Donor Android | ${SOURCE_ANDROID:-unknown} (SDK ${SOURCE_ACTUAL_SDK:-unknown}) |"
add_line "| Donor One UI property | ${SOURCE_ONEUI:-not exposed} |"
add_line "| Donor security patch | ${SOURCE_PATCH:-unknown} |"
add_line "| Donor configured API | ${SOURCE_PLATFORM_SDK_VERSION:-unknown} |"
add_line "| Donor firmware | \`$SOURCE_FIRMWARE\` |"
add_line ""

if [[ -n "$SOURCE_ACTUAL_SDK" && "$SOURCE_ACTUAL_SDK" != "$SOURCE_PLATFORM_SDK_VERSION" ]]; then
    warn "Donor config says SDK $SOURCE_PLATFORM_SDK_VERSION, but extracted build.prop says SDK $SOURCE_ACTUAL_SDK. Correct unica/configs/${SOURCE_CONFIG_PROFILE:-$TARGET_OS_SINGLE_SYSTEM_IMAGE}.sh before treating this as a valid donor port."
fi

if [[ -n "$TARGET_ACTUAL_SDK" && "$TARGET_ACTUAL_SDK" != "$TARGET_PLATFORM_SDK_VERSION" ]]; then
    warn "Target config says SDK $TARGET_PLATFORM_SDK_VERSION, but extracted system build.prop says SDK $TARGET_ACTUAL_SDK. Confirm target API semantics before changing target configuration."
fi

if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]]; then
    add_line "## Android 17 donor: patch audit queue"
    add_line ""
    add_line "The following existing patches contain Android 16-era assumptions or fixed binary/dependency selections. Inspect them against the extracted Android 17 donor before treating a build as usable:"
    add_line ""
    add_line "- \`platform/exynos990/patches/camera\`: fixed native-library imports, HDR binary signatures and SamsungCamera Smali paths."
    add_line "- \`platform/exynos990/patches/zzz_runtime32_compat\`: Android 16 Runtime/I18n/ART APEX and ARM32 dependency imports from M35x/R11s."
    add_line "- \`platform/exynos990/patches/zzzz_wfd_compat\`: R9s/R11s RemoteDisplay stack and fixed native patch signatures."
    add_line "- \`platform/exynos990/patches/zzzz_sf_renderengine_compat\`: known Android 16 SurfaceFlinger byte signatures."
    add_line "- \`platform/exynos990/patches/miscs\`: Android 16 Codec2 seccomp and Bluetooth assumptions."
    add_line "- \`platform/exynos990/patches/stock_blobs\`, \`vendor\` and \`zz_p3s_audio_hal\`: imported older Exynos donor components and VINTF declarations."
    add_line "- \`unica/patches/legacy\`, \`camera\`, \`bluetooth\`, \`vintf\` and \`saiv\`: framework/API-sensitive backports and native ABI assumptions."
    add_line ""
    warn "Android 17 donor selected. Existing compatibility modules are not automatically certified for this framework."
else
    add_line "## Porting status"
    add_line ""
    add_line "This donor is not configured as Android 17. This report is a baseline check only; it does not validate the intended One UI 9.5 donor."
    add_line ""
fi

add_line "## Report limitations"
add_line ""
add_line "This is a metadata and source-review checklist, not a binary compatibility test. It does not modify patches, guarantee boot, or certify device functionality."
add_line ""
add_line "**Review items:** $WARNINGS"

printf '%s\n' "${REPORT[@]}" | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"

if [[ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]]; then
    echo "::error::Android 17 donor build is intentionally blocked until the listed binary, ABI, VINTF and framework patches are ported and validated."
    exit 2
fi

unset SOURCE_FIRMWARE_PATH TARGET_FIRMWARE_PATH SOURCE_ROOT TARGET_ROOT
