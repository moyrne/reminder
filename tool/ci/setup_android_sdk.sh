#!/usr/bin/env bash
# 在 GitHub Actions Ubuntu 运行器上接受 Android SDK 许可并安装所需组件。
set -euo pipefail

ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
if [ -z "$ANDROID_HOME" ]; then
  for candidate in "$HOME/Android/Sdk" "$HOME/Library/Android/sdk" /usr/local/lib/android/sdk; do
    if [ -d "$candidate/cmdline-tools" ]; then
      ANDROID_HOME="$candidate"
      break
    fi
  done
fi
ANDROID_HOME="${ANDROID_HOME:-/usr/local/lib/android/sdk}"
SDKMGR="${ANDROID_HOME}/cmdline-tools/latest/bin/sdkmanager"

if [ ! -x "$SDKMGR" ]; then
  echo "找不到 sdkmanager：$SDKMGR" >&2
  exit 1
fi

yes | "$SDKMGR" --sdk_root="$ANDROID_HOME" --licenses >/dev/null || true
"$SDKMGR" --sdk_root="$ANDROID_HOME" \
  "platforms;android-35" \
  "platforms;android-36" \
  "ndk;28.2.13676358"
