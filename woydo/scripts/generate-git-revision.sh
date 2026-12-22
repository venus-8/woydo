#!/bin/sh
# Generate a Swift revision constant, without treating string catalog edits as dirty.
set -eu
out="${1:?output Swift file required}"
symbol="${2:?Swift symbol required}"
repo="${3:-.}"
revision=$(git -C "$repo" rev-parse --short HEAD 2>/dev/null || echo dev)
if [ "$revision" != dev ] && [ -n "$(git -C "$repo" status --porcelain -- . ':(exclude)**/*.xcstrings' 2>/dev/null)" ]; then
    revision="${revision}-dirty"
fi
content="// Generated at build time; do not edit.
let ${symbol} = \"${revision}\""
mkdir -p "$(dirname "$out")"
if [ "$(cat "$out" 2>/dev/null)" != "$content" ]; then
    printf '%s\n' "$content" > "$out"
fi
