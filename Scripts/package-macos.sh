#!/bin/bash
# Package the arm64 SwiftPM release product and all of its resource bundles.
set -euo pipefail
if [[ ( $# < 2 || $# > 4 ) || ! -x "$1/monsoon-republic" || -e "$2" || -L "$2" ]]; then
    echo "Usage: package-macos.sh RELEASE_PRODUCTS NEW_DELIVERY_DIRECTORY [LOCAL_KAVYA_PACK [LOCAL_SKELETAL_CLIPS]]" >&2
    exit 2
fi
products=$1
destination=$2
local_pack=${3:-}
local_kavya=false
if [[ $# -ge 3 ]]; then
    [[ -d "$local_pack" ]] || { echo "The local Kavya pack directory is missing." >&2; exit 2; }
    # Copy only runtime files. Working meshes, bind data, maps and source images stay separate.
    parts=(mesh.json -face.mesh.json -outfit.mesh.json -shoes.mesh.json -groom.mesh.json poses feet look greet phone)
    for region in body head; do
        for channel in base normal roughness; do
            parts+=("-$region-$channel.rgba")
        done
    done
    if [[ -e "$local_pack/kavya-photo-skin-detail.rgba" || -L "$local_pack/kavya-photo-skin-detail.rgba" ]]; then
        parts+=("-skin-detail.rgba")
    fi
    files=()
    for part in "${parts[@]}"; do
        case "$part" in
            -*) file="kavya-photo$part" ;;
            *)  file="kavya-photo.$part" ;;
        esac
        [[ -f "$local_pack/$file" && ! -L "$local_pack/$file" && -s "$local_pack/$file" ]] || {
            echo "Missing or invalid local character file: $file" >&2
            exit 2
        }
        files+=("$file")
    done
    local_kavya=true
fi
skeletal=false
if [[ $# == 4 ]]; then
    rig_pack=$4
    rig_files=()
    for stem in kavya-photo kavya-photo-face kavya-photo-outfit kavya-photo-shoes kavya-photo-groom; do
        file="$stem.rig.json"
        [[ -f "$rig_pack/$file" && ! -L "$rig_pack/$file" && -s "$rig_pack/$file" ]] || {
            echo "Missing or invalid skeletal clip: $file" >&2
            exit 2
        }
        rig_files+=("$file")
    done
    skeletal=true
fi
# The home pack is a local derivative of the artist's Blender file. Copy only
# the compiled runtime files, independently of the regional player pack.
home_pack=${MONSOON_PACKAGE_KAVYA_HOME:-}
if [[ -n "$home_pack" ]]; then
    home_file="$home_pack/kavya-home.bin"
    [[ -f "$home_file" && ! -L "$home_file" && -s "$home_file" ]] || {
        echo "The compiled Kavya home character is missing." >&2; exit 2;
    }
    [[ "$(head -c 8 "$home_file")" == "KAVYAH01" && "$(stat -f %z "$home_file")" -le 268435456 ]] || {
        echo "The Kavya home character has an invalid header or exceeds its size limit." >&2; exit 2;
    }
    home_layers="$home_pack/kavya-home-layers.json"
    home_skin="$home_pack/kavya-home-skin.bin"
    home_skin_hash=""
    if [[ -e "$home_layers" || -L "$home_layers" ]]; then
        [[ -f "$home_layers" && ! -L "$home_layers" && -s "$home_layers" && "$(stat -f %z "$home_layers")" -le 65536 ]] || {
            echo "The Kavya clothing manifest is invalid." >&2; exit 2;
        }
        expected_hash=$(plutil -extract packSHA256 raw -o - "$home_layers")
        actual_hash=$(shasum -a 256 "$home_file" | cut -d' ' -f1)
        [[ "$expected_hash" == "$actual_hash" ]] || { echo "The Kavya clothing manifest belongs to another pack." >&2; exit 2; }
        home_skin_hash=$(plutil -extract skin.sha256 raw -o - "$home_layers" 2>/dev/null || true)
    fi
    if [[ -n "$home_skin_hash" || -e "$home_skin" || -L "$home_skin" ]]; then
        [[ "$home_skin_hash" =~ ^[0-9a-f]{64}$ && -f "$home_skin" && ! -L "$home_skin" ]] || {
            echo "The Kavya skin textures need their matching manifest and payload." >&2; exit 2;
        }
        skin_vertices=$(plutil -extract skin.vertexCount raw -o - "$home_layers")
        [[ "$skin_vertices" =~ ^[1-9][0-9]{0,4}$ && "$skin_vertices" -le 16000 &&
           "$(plutil -extract skin.size raw -o - "$home_layers")" == 1024 &&
           "$(stat -f %z "$home_skin")" -eq $((20 + 8 * skin_vertices + 4 * 1024 * 1024 * 4)) &&
           "$(head -c 8 "$home_skin")" == KAVSKN01 ]] || {
            echo "The Kavya skin textures have unexpected dimensions or a malformed header." >&2; exit 2;
        }
        actual_skin_hash=$(shasum -a 256 "$home_skin" | cut -d' ' -f1)
        [[ "$home_skin_hash" == "$actual_skin_hash" ]] || { echo "The Kavya skin textures belong to another pack." >&2; exit 2; }
    fi
fi
# Each row records a distributable build. Validate the history before creating anything.
versions="$(dirname "$0")/../Configuration/game-versions.tsv"
metadata=$(LC_ALL=C awk '
    /^[[:space:]]*(#|$)/ { next }
    NF != 2 || $1 !~ /^[0-9]+[.][0-9]+[.][0-9]+$/ || $2 !~ /^[1-9][0-9]*$/ {
        print FILENAME ":" FNR ": expected X.Y.Z and a positive integer build" > "/dev/stderr"
        invalid = 1; exit
    }
    $2 + 0 <= build + 0 {
        print FILENAME ":" FNR ": build must increase from " build > "/dev/stderr"
        invalid = 1; exit
    }
    { version = $1; build = $2 }
    END {
        if (invalid) exit 1
        if (version == "") {
            print FILENAME ": no game version found" > "/dev/stderr"
            exit 1
        }
        print version, build
    }
' "$versions")
read -r version build <<< "$metadata"
preview=false
experimental_physics=false
if [[ "${MONSOON_PACKAGE_EXPERIMENTAL_PHYSICS:-0}" == 1 ]]; then
    experimental_physics=true
fi
bundle_identifier=com.monsoonrepublic.varsha.arrival
display_name="Monsoon Republic"
if [[ "${MONSOON_PACKAGE_PHOTO_PREVIEW:-0}" == 1 ]]; then
    preview=true
    bundle_identifier=com.monsoonrepublic.varsha.photocast
    display_name="Monsoon Republic Photo Cast Preview"
fi
if [[ "$local_kavya" == true ]]; then
    preview=true
    bundle_identifier=com.monsoonrepublic.varsha.localwardrobe
    display_name="Monsoon Republic Kavya Wardrobe Playtest"
fi
if [[ "$skeletal" == true ]]; then
    bundle_identifier=com.monsoonrepublic.varsha.skeletal
    display_name="Monsoon Republic Skeletal Fit Playtest"
fi
if [[ -n "$home_pack" ]]; then
    bundle_identifier=com.monsoonrepublic.kavya.home
    display_name="Monsoon Republic"
fi
[[ "$(lipo -archs "$products/monsoon-republic")" == arm64 ]]
mkdir -m 700 "$destination"
app="$destination/Monsoon Republic.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$products/monsoon-republic" "$app/Contents/MacOS/monsoon-republic"
# Preserve intentional local bungalow/character preview variants. Standard
# installed builds launch the regional game; direct CLI QA remains unchanged.
bundle_executable=monsoon-republic
if [[ "$preview" == false && -z "$home_pack" ]]; then
    bundle_executable=MonsoonRepublicLauncher
    /usr/bin/xcrun clang -std=c11 -D_DARWIN_C_SOURCE -Wall -Wextra -Werror -O2 \
      -arch arm64 -mmacosx-version-min=14.0 \
      "$(dirname "$0")/macos-regional-launcher.c" -o "$app/Contents/MacOS/$bundle_executable"
fi
install -m 644 "$(dirname "$0")/../Configuration/MonsoonRepublic.icns" "$app/Contents/Resources/MonsoonRepublic.icns"
for name in MonsoonRepublic_MonsoonAssets MonsoonRepublic_MonsoonWorld AegisEngine_AegisAssets AegisEngine_AegisMetal; do
    ditto "$products/$name.bundle" "$app/Contents/Resources/$name.bundle"
done
if [[ "$local_kavya" == true ]]; then
    install -d -m 755 "$app/Contents/Resources/KavyaPreview"
    for file in "${files[@]}"; do
        install -m 644 "$local_pack/$file" "$app/Contents/Resources/KavyaPreview/$file"
    done
fi
if [[ "$skeletal" == true ]]; then
    install -d -m 755 "$app/Contents/Resources/KavyaSkeleton"
    for file in "${rig_files[@]}"; do
        install -m 644 "$rig_pack/$file" "$app/Contents/Resources/KavyaSkeleton/$file"
    done
fi
if [[ -n "$home_pack" ]]; then
    install -d -m 755 "$app/Contents/Resources/KavyaHome"
    install -m 644 "$home_file" "$app/Contents/Resources/KavyaHome/kavya-home.bin"
    if [[ -f "$home_layers" ]]; then
        install -m 644 "$home_layers" "$app/Contents/Resources/KavyaHome/kavya-home-layers.json"
    fi
    if [[ -n "$home_skin_hash" ]]; then
        install -m 644 "$home_skin" "$app/Contents/Resources/KavyaHome/kavya-home-skin.bin"
    fi
fi
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_identifier</string>
<key>CFBundleIconFile</key><string>MonsoonRepublic.icns</string>
<key>CFBundleExecutable</key><string>$bundle_executable</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleName</key><string>Monsoon Republic</string>
<key>CFBundleDisplayName</key><string>$display_name</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>MonsoonExperimentalPhysics</key><$experimental_physics/>
<key>MonsoonPhotoCast</key><$preview/>
<key>MonsoonLocalKavya</key><$local_kavya/>
<key>MonsoonLocalKavyaSkeleton</key><$skeletal/>
</dict></plist>
PLIST
# Only the preflight supplies a pin tied to a checked release executable.
if [[ -n "${MONSOON_CHECKED_PRODUCT:-}" ]]; then
    revision=$(python3 "$(dirname "$0")/package_preflight.py" --pin)
    executable_hash=$(shasum -a 256 "$app/Contents/MacOS/monsoon-republic" | cut -d' ' -f1)
    [[ "$MONSOON_CHECKED_PRODUCT" == "$revision:$executable_hash" ]] || {
        echo "Checked engine or product changed during packaging." >&2
        exit 2
    }
    plutil -insert AEGISEngineRevision -string "$revision" "$app/Contents/Info.plist"
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
printf 'Monsoon Republic %s (build %s)\n' "$version" "$build" >&2
echo "$app"
