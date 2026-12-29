#!/bin/zsh
# Monta o app e o coloca em Aplicativos. Fora de "dist" ele sobrevive aos builds e pode abrir no login.
set -euo pipefail
agent=${0:A:h:h}
built="$agent/dist/Remote Mac.app"
target="/Applications/Remote Mac.app"
helpers="$HOME/Library/Application Support/Remote Mac"
terminal="Remote Mac Terminal.app"

if pgrep -x RemoteMac >/dev/null; then
  echo "O Remote Mac está aberto. Encerre-o pelo menu e tente de novo." >&2
  exit 1
fi
if [[ -e "$target" ]]; then
  id=$(defaults read "$target/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
  [[ "$id" == "app.remotemac.agent" ]] || { echo "$target é outro app. Nada foi alterado." >&2; exit 1; }
fi

"$agent/scripts/build-app.sh"
rm -rf "$target"
# Mover, e não copiar: com duas cópias o macOS pode abrir a errada.
mv "$built" "$target"
codesign --verify --strict "$target"
# Fora do Remote Mac, para os comandos do terminal não herdarem a Gravação de Tela.
mkdir -p "$helpers"
rm -rf "$helpers/$terminal"
mv "$agent/dist/$terminal" "$helpers/$terminal"
codesign --verify --strict "$helpers/$terminal"
echo "Instalado: $target"
