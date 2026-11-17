#!/bin/zsh
# Builds a Developer ID signed, notarized Pier.dmg. With --publish it also tags the version
# and creates the GitHub release with the notes from CHANGELOG.md.
#
# Once:
#   xcrun notarytool store-credentials pier-notary --apple-id <apple-id> --team-id <TEAM_ID>
# Then:
#   scripts/release.sh             # build, sign, notarize
#   scripts/release.sh --publish   # ...and tag + GitHub release
#
# Signing comes from Config/Signing.xcconfig (see Config/Signing.xcconfig.example).
set -euo pipefail

cd "$(dirname "$0")/.."
PUBLISH=false
[[ "${1:-}" == "--publish" ]] && PUBLISH=true

PROFILE="${NOTARY_PROFILE:-pier-notary}"
OUT="${RELEASE_OUT:-build/release}"
VERSION=$(grep -m1 'MARKETING_VERSION' project.yml | sed -E 's/.*"(.*)".*/\1/')
TEAM=$(grep -E '^DEVELOPMENT_TEAM' Config/Signing.xcconfig 2>/dev/null | sed -E 's/.*= *//' || true)
TAG="v$VERSION"
DMG="$OUT/Pier-$VERSION.dmg"

[[ -n "$TEAM" ]] || { echo "No DEVELOPMENT_TEAM in Config/Signing.xcconfig"; exit 1; }
if $PUBLISH; then
  [[ -z "$(git status --porcelain)" ]] || { echo "Commit your changes before publishing"; exit 1; }
  git rev-parse "$TAG" >/dev/null 2>&1 && { echo "$TAG already exists; bump MARKETING_VERSION in project.yml"; exit 1; }
  grep -q "^## $VERSION" CHANGELOG.md || { echo "Add a '## $VERSION' section to CHANGELOG.md"; exit 1; }
fi

rm -rf "$OUT" && mkdir -p "$OUT"
xcodegen generate >/dev/null

echo "› Archiving $VERSION"
xcodebuild -project Pier.xcodeproj -scheme Pier -configuration Release \
  -archivePath "$OUT/Pier.xcarchive" -derivedDataPath "$OUT/DerivedData" archive -quiet

echo "› Exporting with Developer ID"
cat > "$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>method</key><string>developer-id</string>
  <key>signingStyle</key><string>manual</string>
  <key>teamID</key><string>$TEAM</string>
  <key>signingCertificate</key><string>Developer ID Application</string>
</dict>
</plist>
PLIST
xcodebuild -exportArchive -archivePath "$OUT/Pier.xcarchive" -exportPath "$OUT/export" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" -quiet

echo "› Building the disk image"
STAGE="$OUT/dmg"
mkdir -p "$STAGE"
cp -R "$OUT/export/Pier.app" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "Pier" -srcfolder "$STAGE" -ov -format UDZO "$DMG" >/dev/null
codesign --sign "Developer ID Application" --timestamp "$DMG"

echo "› Notarizing (this can take a few minutes)"
xcrun notarytool submit "$DMG" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "$DMG"

echo "› Verifying"
spctl --assess --type open --context context:primary-signature -v "$DMG"
# A stable name so the README's "latest" download link always works
cp "$DMG" "$OUT/Pier.dmg"
shasum -a 256 "$DMG"

if $PUBLISH; then
  echo "› Publishing $TAG"
  NOTES="$OUT/notes.md"
  awk -v v="## $VERSION" '$0==v{f=1;next} /^## /{f=0} f' CHANGELOG.md > "$NOTES"
  git tag -a "$TAG" -m "Pier $VERSION"
  git push origin "$TAG"
  gh release create "$TAG" "$DMG" "$OUT/Pier.dmg" --title "Pier $VERSION" --notes-file "$NOTES"
fi
echo "Done: $DMG"
