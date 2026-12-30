#!/usr/bin/env bash
# 校验构建产物 APK 存在并将文件大小、SHA256 写入 GitHub Step Summary。
set -euo pipefail

APK="${1:-build/app/outputs/flutter-apk/app-release.apk}"
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ ! -f "$APK" ]; then
  echo "未找到 APK 产物：$APK" >&2
  exit 1
fi

ls -lh "$APK"
{
  echo "### APK 产物"
  echo "- 文件名：\`$(basename "$APK")\`"
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$APK" | awk '{print "- SHA256：`" $1 "`"}'
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$APK" | awk '{print "- SHA256：`" $1 "`"}'
  else
    echo "找不到 sha256sum 或 shasum，无法计算 APK SHA256" >&2
    exit 1
  fi
} >> "$SUMMARY_FILE"
