#!/usr/bin/env bash
#
# mayhem/test.sh — functional known-answer tests for the code the fuzz targets cover.
# Runs the check tools mayhem/build.sh built with normal flags (mayhem/out/text_check,
# mayhem/out/smx_check) over upstream's own gamedata/config/translation/INI files, the
# committed SourcePawn test plugin and a few malformed inputs, and diffs each output
# (parser callback trace, entity-lump dump, smx publics/natives/verifier verdict) against
# the golden file in mayhem/test/golden/. Cases: mayhem/test/cases.txt.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SRC:=/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

OUT="$SRC/mayhem/out"
for tool in text_check smx_check spcomp_check; do
  if [ ! -x "$OUT/$tool" ]; then
    echo "FATAL: $OUT/$tool missing — run mayhem/build.sh first" >&2
    emit_ctrf "sourcemod-golden" 0 1
    exit 1
  fi
done

passed=0; failed=0
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
while read -r name tool args; do
  [ -z "$name" ] && continue
  golden="$SRC/mayhem/test/golden/$name.out"
  if [ "$tool" = spcomp_check ]; then
    # compile the .sp with the normal-flags compiler, then load + verify the produced .smx
    rm -f "$tmp/c.smx"
    # shellcheck disable=SC2086
    "$OUT/spcomp_check" $args -o "$tmp/c.smx" 2>&1 | grep -v '^Copyright\|^SourcePawn Compiler' > "$tmp/$name.out"
    echo "exit ${PIPESTATUS[0]}" >> "$tmp/$name.out"
    if [ -f "$tmp/c.smx" ]; then "$OUT/smx_check" "$tmp/c.smx" >> "$tmp/$name.out" 2>/dev/null; echo "exit $?" >> "$tmp/$name.out"; fi
  else
    # shellcheck disable=SC2086
    "$OUT/$tool" $args > "$tmp/$name.out" 2>/dev/null
    echo "exit $?" >> "$tmp/$name.out"
  fi
  if [ -s "$golden" ] && diff -u "$golden" "$tmp/$name.out" > "$tmp/$name.diff"; then
    echo "PASS $name"; passed=$((passed + 1))
  else
    echo "FAIL $name"; head -n 20 "$tmp/$name.diff" 2>/dev/null; failed=$((failed + 1))
  fi
done < "$SRC/mayhem/test/cases.txt"

emit_ctrf "sourcemod-golden" "$passed" "$failed"
