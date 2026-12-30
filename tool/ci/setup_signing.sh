#!/usr/bin/env bash
# 根据环境变量准备正式签名；未提供密钥库 Base64 时跳过，让 Gradle 自动回退 debug 签名。
# 必需环境变量：KEYSTORE_BASE64, STORE_PASSWORD, KEY_PASSWORD
# 可选环境变量：KEY_ALIAS（默认 reminder-release）, GITHUB_STEP_SUMMARY（可选，写入 GitHub 摘要）
set -euo pipefail

KEYSTORE_BASE64="${KEYSTORE_BASE64:-}"
KEY_ALIAS="${KEY_ALIAS:-reminder-release}"
SUMMARY_FILE="${GITHUB_STEP_SUMMARY:-/dev/null}"

if [ -z "$KEYSTORE_BASE64" ]; then
  echo "未配置 RELEASE_KEYSTORE_BASE64，本次 release 包将按项目规则回退为 debug 签名（适合 PR / 试编译）。"
  echo "- 签名方式：**debug 回退签名**（未配置 RELEASE_KEYSTORE_BASE64）" >> "$SUMMARY_FILE"
  exit 0
fi

if [ -z "${STORE_PASSWORD:-}" ] || [ -z "${KEY_PASSWORD:-}" ]; then
  echo "已提供 KEYSTORE_BASE64，但缺少 KEYSTORE_PASSWORD 或 KEY_PASSWORD" >&2
  exit 1
fi

umask 077
printf '%s' "$KEYSTORE_BASE64" | base64 -d > android/release-keystore.jks
printf 'storePassword=%s\nkeyPassword=%s\nkeyAlias=%s\nstoreFile=release-keystore.jks\n' \
  "$STORE_PASSWORD" "$KEY_PASSWORD" "$KEY_ALIAS" > android/key.properties

echo "已生成 android/key.properties 与 android/release-keystore.jks（权限 600）"
echo "- 签名方式：**正式 release 签名**（别名 ${KEY_ALIAS}）" >> "$SUMMARY_FILE"
