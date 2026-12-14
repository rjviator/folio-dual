#!/bin/sh
# Builds Folio Dual.app on a Mac with everything it needs inside, and signs it.
#   mac/package.sh                      signed for this Mac alone (ad hoc)
#   SIGN="Developer ID Application: …" mac/package.sh    signed to give to others
# Needs Qt 6, CMake, Ninja, glib and fontconfig (Homebrew: qt cmake ninja pkg-config).
set -e
cd "$(dirname "$0")/.."
export PATH="/opt/homebrew/bin:/usr/local/bin:$PATH"
build=${BUILD:-build-mac}
cmake -S . -B "$build" -G Ninja -DCMAKE_PREFIX_PATH="$(brew --prefix)" > /dev/null
app="$build/Folio Dual.app"
# Linked afresh each time: macdeployqt rewrites where the program looks for
# Qt, and can't find Qt again from a program it has already rewritten.
rm -rf "$app/Contents/MacOS" "$app/Contents/Frameworks" "$app/Contents/PlugIns" "$app/Contents/Resources/qml"
cmake --build "$build" --target folio_app
macdeployqt "$app" -qmldir=src -always-overwrite > "$build/deploy.log" 2>&1 || { tail -20 "$build/deploy.log"; exit 1; }
# macdeployqt can't follow Homebrew's Qt, a folder for each part, to some of
# the parts a plugin wants (QtPdf, QtMultimedia, Qt3D…), and leaves those
# plugins leaning on the copy installed on this Mac. The ones the previews
# need (PDFs, video and sound) are brought in by hand, and whatever in the
# app names them is pointed at the copy inside it.
frameworks="$app/Contents/Frameworks"
qtlib="$(brew --prefix)/opt/qt/lib"
for framework in QtPdf QtPdfQuick QtMultimediaQuick; do
  [ -d "$frameworks/$framework.framework" ] && continue
  from=$(cd "$qtlib/$framework.framework" && pwd -P)
  to="$frameworks/$framework.framework"
  mkdir -p "$to/Versions/A"
  cp "$from/Versions/A/$framework" "$to/Versions/A/$framework"
  [ -d "$from/Versions/A/Resources" ] && cp -R "$from/Versions/A/Resources" "$to/Versions/A/Resources"
  ln -s A "$to/Versions/Current"
  ln -s "Versions/Current/$framework" "$to/$framework"
  [ -d "$to/Versions/A/Resources" ] && ln -s Versions/Current/Resources "$to/Resources"
  chmod u+w "$to/Versions/A/$framework"
  install_name_tool -id "@executable_path/../Frameworks/$framework.framework/Versions/A/$framework" "$to/Versions/A/$framework" 2>> "$build/deploy.log"
done
# The offscreen display too, for looking at the packaged app without a screen
# (QT_QPA_PLATFORM=offscreen with FOLIO_SHOT).
offscreen="$(brew --prefix)/share/qt/plugins/platforms/libqoffscreen.dylib"
[ -f "$offscreen" ] && cp "$offscreen" "$app/Contents/PlugIns/platforms/" && chmod u+w "$app/Contents/PlugIns/platforms/libqoffscreen.dylib"
find "$app/Contents" -type f \( -name "*.dylib" -o -path "*/Versions/A/Qt*" \) | while read -r lib; do
  otool -L "$lib" | tail -n +2 | awk '{print $1}' | while read -r dep; do
    case "$dep" in
      @rpath/Qt*.framework/*|/opt/homebrew/*/Qt*.framework/*|/usr/local/*/Qt*.framework/*)
        name=$(echo "$dep" | sed -E 's#.*/(Qt[A-Za-z0-9]*)\.framework/.*#\1#')
        [ -d "$frameworks/$name.framework" ] || continue
        new="@executable_path/../Frameworks/$name.framework/Versions/A/$name" ;;
      /opt/homebrew/*.dylib|/usr/local/*.dylib)
        [ -f "$frameworks/${dep##*/}" ] || continue
        new="@executable_path/../Frameworks/${dep##*/}" ;;
      *) continue ;;
    esac
    install_name_tool -change "$dep" "$new" "$lib" 2>> "$build/deploy.log"
  done
done
# A plugin that still wants a framework the app doesn't carry is left out,
# so the app leans on nothing outside itself.
find "$app/Contents/PlugIns" "$app/Contents/Resources/qml" -type f -name "*.dylib" | while read -r lib; do
  for framework in $(otool -L "$lib" | sed -n 's#^[[:space:]]*@rpath/\(Qt[A-Za-z0-9]*\)\.framework/.*#\1#p' | sort -u); do
    if [ ! -d "$app/Contents/Frameworks/$framework.framework" ]; then
      echo "left out: ${lib#"$app/Contents/"} (wants $framework)" >> "$build/deploy.log"
      rm -f "$lib"
      break
    fi
  done
done
# Links left pointing at what was left out would stop the signing.
find "$app/Contents" -type l ! -exec test -e {} \; -delete
outside=$(find "$app/Contents" -type f \( -name "*.dylib" -o -path "*/Versions/A/Qt*" -o -path "*/MacOS/*" \) | while read -r lib; do
  # Its own name, which a library carries too, is no leaning.
  own=$(otool -D "$lib" | tail -1)
  otool -L "$lib" | tail -n +2 | grep -E "^[[:space:]]+(/opt/homebrew|/usr/local)" | grep -v -F "$own" | sed "s#^#${lib##*/}:#"
done | sort -u)
[ -z "$outside" ] || { echo "The app still leans on libraries outside itself:"; echo "$outside" | head -20; exit 1; }
if [ -n "$SIGN" ]; then
  codesign --force --deep --options runtime --timestamp --sign "$SIGN" "$app"
else
  codesign --force --deep --sign - "$app"
fi
codesign --verify --deep --strict "$app"
echo "$app"
