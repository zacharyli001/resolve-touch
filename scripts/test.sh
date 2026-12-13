#!/bin/bash
# 运行 Resolve Touch 的纯逻辑单元测试
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export TMPDIR="$ROOT/.tmp"
export CLANG_MODULE_CACHE_PATH="$ROOT/.modcache"
export SWIFT_MODULECACHE_PATH="$ROOT/.modcache"
mkdir -p "$TMPDIR" "$ROOT/.modcache"

swift test \
  --disable-sandbox \
  --scratch-path "$ROOT/.build" \
  --cache-path "$ROOT/.spm/cache" \
  --config-path "$ROOT/.spm/config" \
  --security-path "$ROOT/.spm/security" \
  "$@"
