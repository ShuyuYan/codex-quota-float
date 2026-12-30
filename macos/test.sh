#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="$PWD/build/cache"
mkdir -p build
xcrun swiftc macos/{Quota,Widget,App}.swift macos/tests/main.swift -o build/mac-tests
build/mac-tests "$@"
tmp=$(mktemp -d "$PWD/build/test.XXXXXX")
trap 'rm -rf "$tmp"' EXIT
archive=CodexQuotaFloat-1.2.0-macos-universal.zip
(cd release && shasum -a 256 -c "$archive.sha256")
unzip -q "release/$archive" -d "$tmp"
app="$tmp/CodexQuotaFloat.app"
codesign --verify --strict --all-architectures "$app"
exe="$app/Contents/MacOS/CodexQuotaFloat"
"$exe" --version
"$exe" --render "$tmp/demo.png"
test -s "$tmp/demo.png"
export CODEX_BIN="$tmp/fake codex"
cat > "$CODEX_BIN" <<'EOF'
#!/bin/bash
set -eu
[[ "$1" == app-server ]]
read -r line
[[ "$line" == *initialize* ]]
echo '{"method":"notification"}'
echo '{"id":1,"result":{}}'
read -r line
[[ "$line" == *initialized* ]]
read -r line
[[ "$line" == *rateLimits* ]]
echo '{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":23,"windowDurationMins":300}}}}'
EOF
chmod +x "$CODEX_BIN"
result=$("$exe" --check)
[[ "$result" == *'"remaining":77'* && "$result" == *'"remaining":null'* ]]
cat > "$CODEX_BIN" <<'EOF'
#!/bin/bash
read -r line
echo "private server output" >&2
echo '{"id":1,"error":"private"}'
EOF
if "$exe" --check > "$tmp/log" 2>&1; then exit 1; fi
grep -q "无法读取额度" "$tmp/log"
if grep -q private "$tmp/log"; then exit 1; fi
echo "Packaged app, rendering, app-server and error handling OK"
