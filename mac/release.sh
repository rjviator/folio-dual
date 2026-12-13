#!/bin/sh
# Makes the Folio Dual.dmg to give to others: the app signed with a Developer
# ID, checked by Apple (notarized), and the answer stapled on.
#   SIGN="Developer ID Application: Name (TEAM)" \
#   NOTARY_KEY=~/path/AuthKey_XXXX.p8 NOTARY_KEY_ID=XXXX [NOTARY_ISSUER=uuid] mac/release.sh
# NOTARY_ISSUER is left out for a key that's one person's own rather than a team's.
set -e
cd "$(dirname "$0")/.."
[ -n "$SIGN" ] && [ -n "$NOTARY_KEY" ] && [ -n "$NOTARY_KEY_ID" ] || { sed -n 2,6p "$0"; exit 2; }
build=${BUILD:-build-mac}
SIGN="$SIGN" sh mac/package.sh
app="$build/Folio Dual.app"
dmg="$build/Folio Dual.dmg"
rm -f "$dmg"
stage=$(mktemp -d)
cp -R "$app" "$stage/"
ln -s /Applications "$stage/Applications"
hdiutil create -quiet -volname "Folio Dual" -srcfolder "$stage" -ov -format UDZO "$dmg"
rm -rf "$stage"
codesign --force --timestamp --sign "$SIGN" "$dmg"
if [ -n "$NOTARY_ISSUER" ]; then
  xcrun notarytool submit "$dmg" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER" --wait
else
  xcrun notarytool submit "$dmg" --key "$NOTARY_KEY" --key-id "$NOTARY_KEY_ID" --wait
fi
xcrun stapler staple "$dmg"
spctl --assess --type open --context context:primary-signature -v "$dmg"
echo "$dmg"
