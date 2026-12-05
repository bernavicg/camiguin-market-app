#!/usr/bin/env bash
#
# setup_android_build.sh — recreate the local Android build environment for this
# project without root: Temurin JDK 17 + Android SDK (cmdline-tools,
# platform-tools, platform 34, build-tools 34), then point Flutter at it.
#
# Usage:
#   tool/setup_android_build.sh                    # install into $HOME (default)
#   tool/setup_android_build.sh --check            # only verify, install nothing
#   INSTALL_FLUTTER=1 tool/setup_android_build.sh   # also clone Flutter 3.24.0 if missing
#
# Overridable environment variables:
#   JDK_ROOT          JDK install dir        (default: $HOME/jdk-17)
#   JDK_VERSION       Temurin major version  (default: 17)
#   SDK_ROOT          Android SDK dir        (default: $HOME/android-sdk)
#   CMDLINE_TOOLS_URL command-line tools zip (default: Google 11076708 build)
#   SDK_PACKAGES      packages to install    (default: platform-tools platforms;android-34 build-tools;34.0.0)
#   FLUTTER_ROOT      Flutter SDK dir        (default: /tmp/flutter)
#
# When it finishes:
#   source "$SDK_ROOT/android-env.sh"
#   flutter build apk --release
#   # output: build/app/outputs/flutter-apk/app-release.apk
#
set -euo pipefail

JDK_VERSION="${JDK_VERSION:-17}"
JDK_ROOT="${JDK_ROOT:-$HOME/jdk-$JDK_VERSION}"
SDK_ROOT="${SDK_ROOT:-$HOME/android-sdk}"
CMDLINE_TOOLS_URL="${CMDLINE_TOOLS_URL:-https://dl.google.com/android/repository/commandlinetools-linux-11076708_latest.zip}"
SDK_PACKAGES="${SDK_PACKAGES:-platform-tools platforms;android-34 build-tools;34.0.0}"
FLUTTER_ROOT="${FLUTTER_ROOT:-/tmp/flutter}"
CHECK_ONLY=""
for arg in "$@"; do
  case "$arg" in
    --check) CHECK_ONLY=1 ;;
    -h|--help) sed -n '2,26p' "$0"; exit 0 ;;
    *) echo "Unknown argument: $arg (try --help)" >&2; exit 2 ;;
  esac
done

say()  { printf '==> %s\n' "$*"; }
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }

case "$(uname -m)" in
  x86_64|amd64)  ARCH=x64 ;;
  aarch64|arm64) ARCH=aarch64 ;;
  *) fail "unsupported architecture: $(uname -m)" ;;
esac

TMP=""
cleanup() { if [ -n "$TMP" ]; then rm -rf "$TMP"; fi; }
trap cleanup EXIT
new_tmp() { TMP="$(mktemp -d)"; }

# --- JDK ---------------------------------------------------------------
if [ -x "$JDK_ROOT/bin/java" ]; then
  say "JDK present at $JDK_ROOT"
elif [ -n "$CHECK_ONLY" ]; then
  fail "JDK missing at $JDK_ROOT"
else
  say "Downloading Temurin $JDK_VERSION for linux/$ARCH"
  new_tmp
  curl -fsSL -o "$TMP/jdk.tar.gz" \
    "https://api.adoptium.net/v3/binary/latest/${JDK_VERSION}/ga/linux/${ARCH}/jdk/hotspot/normal/eclipse"
  tar xzf "$TMP/jdk.tar.gz" -C "$TMP"
  mkdir -p "$(dirname "$JDK_ROOT")"
  rm -rf "$JDK_ROOT"
  mv "$(find "$TMP" -maxdepth 1 -type d -name 'jdk-*' | head -n 1)" "$JDK_ROOT"
fi
export JAVA_HOME="$JDK_ROOT"
export PATH="$JDK_ROOT/bin:$PATH"
"$JDK_ROOT/bin/java" -version

# --- Android SDK -------------------------------------------------------
CMDLINE_BIN="$SDK_ROOT/cmdline-tools/latest/bin/sdkmanager"
if [ -x "$CMDLINE_BIN" ]; then
  say "cmdline-tools present at $SDK_ROOT/cmdline-tools/latest"
elif [ -n "$CHECK_ONLY" ]; then
  fail "cmdline-tools missing at $SDK_ROOT/cmdline-tools/latest"
else
  say "Downloading Android command-line tools"
  new_tmp
  curl -fsSL -o "$TMP/tools.zip" "$CMDLINE_TOOLS_URL"
  unzip -q "$TMP/tools.zip" -d "$TMP"
  mkdir -p "$SDK_ROOT/cmdline-tools"
  rm -rf "$SDK_ROOT/cmdline-tools/latest"
  mv "$TMP/cmdline-tools" "$SDK_ROOT/cmdline-tools/latest"
fi
export ANDROID_HOME="$SDK_ROOT"
export ANDROID_SDK_ROOT="$SDK_ROOT"

if [ -n "$CHECK_ONLY" ]; then
  for d in platform-tools platforms/android-34 build-tools/34.0.0; do
    [ -d "$SDK_ROOT/$d" ] || fail "missing $SDK_ROOT/$d"
  done
  say "Check passed: JDK and Android SDK packages are present"
else
  say "Accepting Android SDK licenses"
  # `yes` is killed with SIGPIPE when sdkmanager exits; under pipefail that
  # would abort the script, so tolerate it.
  yes | "$CMDLINE_BIN" --licenses >/dev/null || true
  say "Installing SDK packages: $SDK_PACKAGES"
  # shellcheck disable=SC2086
  "$CMDLINE_BIN" $SDK_PACKAGES >/dev/null
fi

# --- Flutter -----------------------------------------------------------
FLUTTER_BIN=""
if [ -x "$FLUTTER_ROOT/bin/flutter" ]; then
  FLUTTER_BIN="$FLUTTER_ROOT/bin/flutter"
elif command -v flutter >/dev/null 2>&1; then
  FLUTTER_BIN="$(command -v flutter)"
elif [ "${INSTALL_FLUTTER:-0}" = "1" ]; then
  say "Installing Flutter 3.24.0 into $FLUTTER_ROOT"
  rm -rf "$FLUTTER_ROOT"
  git clone -q --depth 1 --branch 3.24.0 https://github.com/flutter/flutter.git "$FLUTTER_ROOT"
  FLUTTER_BIN="$FLUTTER_ROOT/bin/flutter"
fi

FLUTTER_PATH_ENTRY=""
if [ -n "$FLUTTER_BIN" ]; then
  FLUTTER_PATH_ENTRY="$(cd "$(dirname "$FLUTTER_BIN")" && pwd)"
  say "Pointing Flutter at the Android SDK"
  "$FLUTTER_BIN" config --android-sdk "$SDK_ROOT" >/dev/null || true
else
  say "Flutter not found — set INSTALL_FLUTTER=1 or add flutter to PATH, then rerun"
fi

# --- Generated environment file -----------------------------------------
ENV_FILE="$SDK_ROOT/android-env.sh"
{
  echo "# Generated by tool/setup_android_build.sh — source before building."
  echo "export JAVA_HOME=\"$JDK_ROOT\""
  echo "export ANDROID_HOME=\"$SDK_ROOT\""
  echo "export ANDROID_SDK_ROOT=\"$SDK_ROOT\""
  if [ -n "$FLUTTER_PATH_ENTRY" ]; then
    echo "export PATH=\"\$JAVA_HOME/bin:$FLUTTER_PATH_ENTRY:\$PATH\""
  else
    echo "export PATH=\"\$JAVA_HOME/bin:\$PATH\""
  fi
} > "$ENV_FILE"

say "Environment written to $ENV_FILE"
echo
echo "Next steps:"
echo "  source \"$ENV_FILE\""
echo "  flutter build apk --release"
echo "  # output: build/app/outputs/flutter-apk/app-release.apk"
