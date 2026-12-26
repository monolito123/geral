#!/usr/bin/env bash
# Exporta e assina o APK com o Godot, sem Gradle.
# Requer: Godot 4.8 com os modelos de exportação para Android; Java 17 ou mais novo e Android SDK indicados nos ajustes do editor
# (build-tools, platform-tools, cmdline-tools/latest e platforms/android-36).
#   GODOT=/caminho/do/godot ./build.sh
# Na primeira vez cria a chave de assinatura em keystore/. Essa pasta não vai para o Git: guarde uma cópia,
# porque o Android só aceita atualizações assinadas com a mesma chave.
set -euo pipefail
cd "$(dirname "$0")"

GODOT="${GODOT:-godot}"
KS="${KEYSTORE:-keystore/horizonte.keystore}"
ALIAS="${KEYSTORE_ALIAS:-horizonte}"
PASS_FILE="${KEYSTORE_PASS_FILE:-keystore/senha.txt}"
APK=dist/Horizonte.apk
LIMIT=104857600   # o GitHub não aceita arquivos maiores que 100 MiB

if [ ! -f "$KS" ]; then
  echo "> nova chave em $KS"
  mkdir -p "$(dirname "$KS")"
  [ -f "$PASS_FILE" ] || (umask 077; head -c 18 /dev/urandom | base64 | tr -dc 'A-Za-z0-9' > "$PASS_FILE")
  keytool -genkeypair -keystore "$KS" -storetype PKCS12 -alias "$ALIAS" -keyalg RSA -keysize 4096 \
    -validity 12000 -dname "CN=Horizonte" -storepass:file "$PASS_FILE" -keypass:file "$PASS_FILE"
fi

export GODOT_ANDROID_KEYSTORE_RELEASE_PATH="$(realpath "$KS")"
export GODOT_ANDROID_KEYSTORE_RELEASE_USER="$ALIAS"
export GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD="$(cat "$PASS_FILE")"

mkdir -p dist
echo "> importa os recursos"
"$GODOT" --headless --path . --import
# o jogo lê os arquivos de data/ direto; com outro importador eles não entrariam no APK
WRONG="$(grep -rL '^importer="keep"' data --include='*.import' || true)"
[ -z "$WRONG" ] || { printf 'falta importer="keep" em:\n%s\n' "$WRONG"; exit 1; }
echo "> exporta $APK"
"$GODOT" --headless --path . --export-release Android "$APK"

SIZE=$(stat -c %s "$APK")
echo "> $APK: $SIZE bytes"
[ "$SIZE" -lt "$LIMIT" ] || { echo "grande demais para o GitHub (limite $LIMIT)"; exit 1; }
