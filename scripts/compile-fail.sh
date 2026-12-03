#!/usr/bin/env bash
# Each compile-fail/*.purs must fail to type-check with iris, with the error code on its `-- expect:` line
# reported in that file, and the error must mention the text on its `-- mentions:` line (so unrelated errors
# don't pass). Each case is built as a throwaway workspace package (it must not be git-ignored, or iris will not
# discover it); spago.lock is restored afterwards.
set -euo pipefail
cd "$(dirname "$0")/.."
pkg=compile-fail-case
cp spago.lock spago.lock.bak
cleanup() { rm -rf "$pkg"; mv spago.lock.bak spago.lock; }
trap cleanup EXIT
mkdir -p "$pkg/src"
printf 'package:\n  name: %s\n  dependencies: [aff, credo, effect, prelude]\n' "$pkg" > "$pkg/spago.yaml"
status=0
for f in compile-fail/*.purs; do
  expect=$(sed -n 's/^-- expect: //p' "$f" | head -1)
  mentions=$(sed -n 's/^-- mentions: //p' "$f" | head -1)
  rm -f "$pkg"/src/*.purs
  cp "$f" "$pkg/src/"
  case_path="$pkg/src/$(basename "$f")"
  if log=$(iris build -p "$pkg" --color never 2>&1); then
    echo "FAIL $f: compiled, expected $expect"; status=1; continue
  fi
  # Diagnostics for this file only: from its "Error! · [Code] · <path>" header to the next header.
  own=$(awk -v p="$case_path" '/^(Error|Warning)! ·/ { keep = index($0, p) > 0 } keep' <<<"$log")
  if grep -q "^Error! · \[$expect\]" <<<"$own" && grep -q "$mentions" <<<"$own"; then
    echo "ok   $f ($expect, mentions $mentions)"
  else
    echo "FAIL $f: expected $expect mentioning '$mentions', got: $(grep -o '^Error! · \[[A-Za-z]*\]' <<<"$own" | sort -u | tr '\n' ' ')"
    status=1
  fi
done
exit $status
