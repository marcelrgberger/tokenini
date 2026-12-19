#!/bin/bash
set -euo pipefail
: "${KEYS:?}" "${API_KEY:?}" "${API_KEY_ID:?}" "${API_ISSUER:?}" "${SPARKLE_KEY:?}"
trap 'rm -f "$KEYS/AuthKey.p8"' EXIT
umask 077
printf '%s' "$API_KEY" | base64 -D > "$KEYS/AuthKey.p8"
unset API_KEY
umask 022
notarize() {
  xcrun notarytool submit "$1" --key "$KEYS/AuthKey.p8" \
    --key-id "$API_KEY_ID" --issuer "$API_ISSUER" --wait --timeout 20m
  xcrun stapler staple "$2"
  xcrun stapler validate "$2"
}

app=build/export/Tokenini.app
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" build/submission.zip
notarize build/submission.zip "$app"
spctl --assess --type execute "$app"
ditto -c -k --keepParent "$app" build/Tokenini.zip
mkdir -p build/dmg
ditto "$app" build/dmg/Tokenini.app
ln -s /Applications build/dmg/Applications
hdiutil create -volname Tokenini -srcfolder build/dmg -format UDZO build/Tokenini.dmg
codesign --sign 'Developer ID Application' --timestamp build/Tokenini.dmg
notarize build/Tokenini.dmg build/Tokenini.dmg

signer=build/DerivedData/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update
signature=$(printf '%s\n' "$SPARKLE_KEY" | "$signer" --ed-key-file - build/Tokenini.zip)
unset SPARKLE_KEY
cat > build/appcast.xml <<XML
<?xml version="1.0" encoding="utf-8"?>
<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0">
<channel><title>Tokenini</title><item>
<title>Tokenini $VERSION</title>
<sparkle:version>$BUILD</sparkle:version>
<sparkle:shortVersionString>$VERSION</sparkle:shortVersionString>
<sparkle:minimumSystemVersion>$MIN_OS</sparkle:minimumSystemVersion>
<enclosure url="https://github.com/marcelrgberger/tokenini/releases/download/v$VERSION/Tokenini.zip" type="application/octet-stream" $signature />
</item></channel></rss>
XML
xmllint --noout build/appcast.xml
