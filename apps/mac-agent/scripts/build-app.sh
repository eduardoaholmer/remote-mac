#!/bin/zsh
# Monta "Remote Mac.app" com o agente e a interface web dentro.
set -euo pipefail
agent=${0:A:h:h}
root=${agent:h:h}
app="$agent/dist/Remote Mac.app"
version=$(node -p "require('$root/package.json').version")

[[ -d /Applications/Xcode.app ]] && export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}

npm --prefix "$root" run build --silent
swift build --package-path "$agent" -c release
bin=$(swift build --package-path "$agent" -c release --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/RemoteMac" "$app/Contents/MacOS/RemoteMac"
cp "$bin/RemoteMacLid" "$app/Contents/MacOS/RemoteMacLid"
# Só roda depois de o dono do Mac ligar a opção da tampa e aprovar em Itens de Início.
mkdir -p "$app/Contents/Library/LaunchDaemons"
cat > "$app/Contents/Library/LaunchDaemons/app.remotemac.lid.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>app.remotemac.lid</string>
  <key>BundleProgram</key><string>Contents/MacOS/RemoteMacLid</string>
  <key>AssociatedBundleIdentifiers</key><array><string>app.remotemac.agent</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
</dict>
</plist>
PLIST
cp -R "$root/apps/web/dist" "$app/Contents/Resources/web"

icons=$(mktemp -d)/AppIcon.iconset
mkdir -p "$icons"
for size in 16 32 128 256; do
  sips -z $size $size "$root/apps/web/public/icon-512.png" --out "$icons/icon_${size}x${size}.png" >/dev/null
  sips -z $((size * 2)) $((size * 2)) "$root/apps/web/public/icon-512.png" --out "$icons/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"
rm -rf "${icons:h}"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.remotemac.agent</string>
  <key>CFBundleName</key><string>Remote Mac</string>
  <key>CFBundleExecutable</key><string>RemoteMac</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSDocumentsFolderUsageDescription</key><string>Para mostrar esta pasta no seu iPhone.</string>
  <key>NSDesktopFolderUsageDescription</key><string>Para mostrar esta pasta no seu iPhone.</string>
  <key>NSDownloadsFolderUsageDescription</key><string>Para mostrar esta pasta no seu iPhone.</string>
  <key>NSRemovableVolumesUsageDescription</key><string>Para mostrar esta pasta no seu iPhone.</string>
  <key>NSNetworkVolumesUsageDescription</key><string>Para mostrar esta pasta no seu iPhone.</string>
</dict>
</plist>
PLIST

# O terminal tem nome e assinatura próprios: é quem o macOS mostra ao perguntar sobre pastas.
# Fica fora do Remote Mac de propósito: dentro, herdaria dele a Gravação de Tela.
helper="$agent/dist/Remote Mac Terminal.app"
rm -rf "$helper"
mkdir -p "$helper/Contents/MacOS" "$helper/Contents/Resources"
cp "$bin/RemoteMacTerminal" "$helper/Contents/MacOS/RemoteMacTerminal"
cp "$app/Contents/Resources/AppIcon.icns" "$helper/Contents/Resources/AppIcon.icns"
reason="Para os comandos que você der pelo terminal do iPhone."
cat > "$helper/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>app.remotemac.terminal</string>
  <key>CFBundleName</key><string>Remote Mac Terminal</string>
  <key>CFBundleExecutable</key><string>RemoteMacTerminal</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSUIElement</key><true/>
  <key>NSDocumentsFolderUsageDescription</key><string>$reason</string>
  <key>NSDesktopFolderUsageDescription</key><string>$reason</string>
  <key>NSDownloadsFolderUsageDescription</key><string>$reason</string>
  <key>NSRemovableVolumesUsageDescription</key><string>$reason</string>
  <key>NSNetworkVolumesUsageDescription</key><string>$reason</string>
</dict>
</plist>
PLIST

# Com um certificado, a permissão de Acessibilidade sobrevive a novas versões. Sem ele, a
# assinatura local muda a cada build e o macOS pede a permissão de novo.
identity=${REMOTE_MAC_SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk -F'"' '/Apple Development/ {print $2; exit}')}
codesign --force --options runtime --sign "${identity:--}" "$helper"
codesign --force --options runtime --identifier app.remotemac.lid --sign "${identity:--}" "$app/Contents/MacOS/RemoteMacLid"
codesign --force --options runtime --sign "${identity:--}" "$app"
codesign --verify --strict "$helper"
codesign --verify --strict "$app"
echo "Pronto: $app"
[[ -n "$identity" ]] || echo "Assinatura local: libere Acessibilidade de novo a cada build."
