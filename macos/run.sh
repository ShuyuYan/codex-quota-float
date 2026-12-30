#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-only
set -euo pipefail
cd "$(dirname "$0")/.."
app=build/macos/CodexQuotaFloat.app
if [[ ! -x "$app/Contents/MacOS/CodexQuotaFloat" ]]; then
    bash macos/build.sh >&2
fi
if [[ ${1:-} == --background ]]; then
    shift
    exec open "$app" --args "$@"
fi
exec "$app/Contents/MacOS/CodexQuotaFloat" "$@"
