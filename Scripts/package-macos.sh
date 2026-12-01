#!/bin/bash
# Package the arm64 SwiftPM release product and all of its resource bundles.
set -euo pipefail
if [[ $# != 2 || ! -x "$1/monsoon-republic" || -e "$2" || -L "$2" ]]; then
    echo "Usage: package-macos.sh RELEASE_PRODUCTS NEW_DELIVERY_DIRECTORY" >&2
    exit 2
fi
products=$1
destination=$2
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
bundle_identifier=com.monsoonrepublic.varsha.arrival
display_name="Monsoon Republic"
if [[ "${MONSOON_PACKAGE_PHOTO_PREVIEW:-0}" == 1 ]]; then
    preview=true
    bundle_identifier=com.monsoonrepublic.varsha.photocast
    display_name="Monsoon Republic Photo Cast Preview"
fi
[[ "$(lipo -archs "$products/monsoon-republic")" == arm64 ]]
mkdir -m 700 "$destination"
app="$destination/Monsoon Republic.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
install -m 755 "$products/monsoon-republic" "$app/Contents/MacOS/monsoon-republic"
install -m 644 "$(dirname "$0")/../Configuration/MonsoonRepublic.icns" "$app/Contents/Resources/MonsoonRepublic.icns"
for name in MonsoonRepublic_MonsoonAssets MonsoonRepublic_MonsoonWorld AegisEngine_AegisAssets AegisEngine_AegisMetal; do
    ditto "$products/$name.bundle" "$app/Contents/Resources/$name.bundle"
done
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle_identifier</string>
<key>CFBundleIconFile</key><string>MonsoonRepublic.icns</string>
<key>CFBundleExecutable</key><string>monsoon-republic</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleName</key><string>Monsoon Republic</string>
<key>CFBundleDisplayName</key><string>$display_name</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$build</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>MonsoonPhotoCast</key><$preview/>
</dict></plist>
PLIST
plutil -lint "$app/Contents/Info.plist"
codesign --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
printf 'Monsoon Republic %s (build %s)\n' "$version" "$build" >&2
echo "$app"
