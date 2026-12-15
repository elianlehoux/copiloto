#!/bin/bash
# Arma Copiloto.app sin Xcode y sin cuenta de desarrollador de Apple.
#
# Compila con `swift build` (alcanzan las Command Line Tools) y firma la app
# "ad hoc", que sirve para usarla en tu propia Mac.
#
#   ./scripts/armar-app.sh          → build/Copiloto.app
#   open build/Copiloto.app
set -euo pipefail

RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
APP="$RAIZ/build/Copiloto.app"
VERSION="0.1.0"

echo "Compilando Copiloto (release)…"
# A veces la primera compilación no ve archivos nuevos del paquete CopilotoKit: se reintenta una vez.
# Con archivos nuevos en el paquete, la compilación incremental a veces falla la primera vez: hasta 3 intentos.
for intento in 1 2 3; do
  if swift build --package-path "$RAIZ/App" -c release; then break; fi
  if [ "$intento" = 3 ]; then exit 1; fi
done
BINARIO="$(swift build --package-path "$RAIZ/App" -c release --show-bin-path)/Copiloto"

echo "Armando ${APP}…"
if [ -d "$APP" ]; then
  rm -r "$APP"
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARIO" "$APP/Contents/MacOS/Copiloto"
cp "$RAIZ/App/Recursos/Copiloto.icns" "$APP/Contents/Resources/Copiloto.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Copiloto</string>
  <key>CFBundleDisplayName</key><string>Copiloto</string>
  <key>CFBundleIdentifier</key><string>app.copiloto.xplane</string>
  <key>CFBundleExecutable</key><string>Copiloto</string>
  <key>CFBundleIconFile</key><string>Copiloto</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>es</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppTransportSecurity</key>
  <dict>
    <!-- Permite hablar con X-Plane en localhost:8086 por http. -->
    <key>NSAllowsLocalNetworking</key><true/>
  </dict>
</dict>
</plist>
PLIST

echo "Firmando (ad hoc, para esta Mac)"
codesign --force --sign - "$APP"

echo ""
echo "Listo: $APP"
echo "Abrila con: open \"$APP\""
