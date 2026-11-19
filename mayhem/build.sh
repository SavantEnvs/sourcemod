#!/usr/bin/env bash
#
# mayhem/build.sh — builds SourceMod's standalone parsers and the SourcePawn VM into fuzz
# harnesses, standalone reproducers and the functional-check tools used by mayhem/test.sh.
#
# Upstream's AMBuild configure needs the proprietary HL2SDKs + Metamod:Source, so the
# parts that build without them are compiled directly here from their upstream sources:
#   - core/logic/TextParsers.cpp (SMC + INI parsers), core/logic/LumpManager.cpp
#   - sourcepawn/vm (interpreter; JIT off) + the vendored sourcepawn/third_party/zlib
# Objects go under mayhem/out (gitignored); re-running rebuilds them (idempotent, offline).
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS SRC

cd "$SRC"
S="$SRC"
SP="$S/sourcepawn"
OUT="$S/mayhem/out"
mkdir -p "$OUT"

VM_SOURCES="api.cpp base-runtime.cpp code-allocator.cpp code-stubs.cpp compiled-function.cpp
debugging.cpp debug-metadata.cpp environment.cpp file-utils.cpp heap.cpp md5/md5.cpp objects.cpp
rtti.cpp smx-image.cpp stack-frames.cpp type-cache.cpp watchdog_timer.cpp platform-posix.cpp
virtmem-64bit.cpp
legacy/builtins.cpp legacy/control-flow.cpp legacy/graph-builder.cpp legacy/interpreter.cpp
legacy/method-info.cpp legacy/method-verifier.cpp legacy/opcodes.cpp legacy/plugin-runtime.cpp
legacy/runtime-helpers.cpp legacy/scripted-invoker.cpp
v2/control-flow.cpp v2/graph-builder.cpp v2/interpreter.cpp v2/lowering/lowering.cpp
v2/lowering/ll-op.cpp v2/method-info.cpp v2/method-verifier.cpp v2/opcodes.cpp v2/runtime.cpp
v2/runtime-helpers.cpp v2/scripted-invoker.cpp ../utils/pool-allocator.cpp ../utils/procmap.cpp"
ZLIB_SOURCES="adler32.c compress.c crc32.c deflate.c gzclose.c gzlib.c gzread.c gzwrite.c
infback.c inffast.c inflate.c inftrees.c trees.c uncompr.c zutil.c"
MIMALLOC_SOURCES="alloc.c alloc-aligned.c alloc-posix.c arena.c arena-meta.c bitmap.c heap.c init.c
libc.c options.c os.c page.c page-map.c random.c stats.c theap.c threadlocal.c prim/prim.c"
SP_VERSION="$(head -n1 "$SP/product.version" | tr -d '\r\n')"

VM_DEFS=(-DKE_THREADSAFE -D_GNU_SOURCE -DSP_ARCH_STR=\"x64\" "-DSOURCEPAWN_VERSION=\"SourcePawn $SP_VERSION\"")
VM_INC=(-I"$SP" -I"$SP/include" -I"$SP/vm" -I"$SP/third_party" -I"$SP/third_party/amtl"
        -I"$SP/third_party/mimalloc/include" -DMI_STATIC_LIB)
LOGIC_DEFS=(-DSM_LOGIC -DSM_DEFAULT_THREADER)
LOGIC_INC=(-I"$S/core/logic" -I"$S/public" -I"$S/public/amtl" -I"$S/public/amtl/amtl"
           -I"$S/sourcepawn/include" -I"$S" -I"$S/core" -I"$S/bridge/include" -I"$S/mayhem/harnesses")

# build_flavor <dir> <c/c++ flags...>: compile every library object into $OUT/<dir>.
build_flavor() {
  local dir="$1"; shift
  local flags=("$@")
  local d="$OUT/$dir"
  mkdir -p "$d"
  local jobs=()
  q() { printf '%q ' "$@"; }
  for f in $ZLIB_SOURCES; do
    jobs+=("$(q "$CC" "${flags[@]}" -w -I"$SP/third_party/zlib" -c "$SP/third_party/zlib/$f" -o "$d/zlib_${f%.c}.o")")
  done
  # mimalloc is the VM's allocator library (a vendored dependency): built uninstrumented.
  for f in $MIMALLOC_SOURCES; do
    jobs+=("$(q "$CC" -O2 $DEBUG_FLAGS -w -DMI_STATIC_LIB -I"$SP/third_party/mimalloc/include" -I"$SP/third_party/mimalloc/src" -c "$SP/third_party/mimalloc/src/$f" -o "$d/mi_$(echo "${f%.c}" | tr '/' '_').o")")
  done
  for f in $VM_SOURCES; do
    local o="$d/vm_$(echo "${f%.cpp}" | tr -d . | tr '/' '_').o"
    jobs+=("$(q "$CXX" -std=c++20 "${flags[@]}" ${VM_RELAX:-} -w "${VM_DEFS[@]}" "${VM_INC[@]}" -c "$SP/vm/$f" -o "$o")")
  done
  for f in TextParsers LumpManager; do
    jobs+=("$(q "$CXX" -std=c++17 "${flags[@]}" -w "${LOGIC_DEFS[@]}" "${LOGIC_INC[@]}" -c "$S/core/logic/$f.cpp" -o "$d/logic_$f.o")")
  done
  jobs+=("$(q "$CXX" -std=c++17 "${flags[@]}" -w "${LOGIC_DEFS[@]}" "${LOGIC_INC[@]}" -c "$S/mayhem/harnesses/logic_stubs.cpp" -o "$d/logic_stubs.o")")
  printf '%s\n' "${jobs[@]}" | xargs -d '\n' -P "$MAYHEM_JOBS" -I{} bash -c '{}'
  rm -f "$d/libsp.a" "$d/liblogic.a"
  ar rcs "$d/libsp.a" "$d"/vm_*.o "$d"/zlib_*.o "$d"/mi_*.o
  ar rcs "$d/liblogic.a" "$d"/logic_*.o
}

# 1) Sanitized, DWARF-3 build of the project code + harnesses (fuzzer + standalone).
# -fsanitize=fuzzer-no-link adds SanitizerCoverage to the project objects so libFuzzer and
# Mayhem see coverage inside the parsers and the VM, not only in the harness.
FUZZ_FLAGS=($SANITIZER_FLAGS $DEBUG_FLAGS -O1)
# amtl's HashInt64/HashPointer (third_party/amtl/amtl/am-hashtable.h, inlined into the VM's
# hash maps, e.g. the v2 verifier's block map keyed by code pointers) is an intentionally
# wrapping integer hash: it overflows depending on pointer values (ASLR), so with UBSan's
# signed-integer-overflow check it aborts at random. That one check is relaxed for the
# SourcePawn objects only; ASan and the rest of UBSan stay on and halting, and the
# core/logic parsers keep the full set. The VM also reads packed .smx tables through casts
# (rtti.cpp reads uint16_t fields at odd offsets of valid, spcomp-produced plugins), which
# UBSan's alignment check flags on most real plugins although x86-64 allows it; that check is
# relaxed for the same objects.
VM_RELAX=-fno-sanitize=signed-integer-overflow,alignment
build_flavor fuzz "${FUZZ_FLAGS[@]}" -fsanitize=fuzzer-no-link
VM_RELAX=
F="$OUT/fuzz"
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$S/mayhem/lsan_off.cc" -o "$F/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$F/standalone_main.o"

link_harness() {  # link_harness <name> <compile flags...> -- <libs...>
  local name="$1"; shift
  local cflags=() libs=()
  while [ "$1" != "--" ]; do cflags+=("$1"); shift; done; shift
  libs=("$@")
  $CXX "${FUZZ_FLAGS[@]}" -fsanitize=fuzzer-no-link "${cflags[@]}" -w -c "$S/mayhem/harnesses/$name.cpp" -o "$F/$name.o"
  $CXX "${FUZZ_FLAGS[@]}" $LIB_FUZZING_ENGINE "$F/$name.o" "$F/lsan_off.o" "${libs[@]}" -lpthread -lrt -lm -o "$S/mayhem/out/$name"
  $CXX "${FUZZ_FLAGS[@]}" "$F/standalone_main.o" "$F/$name.o" "$F/lsan_off.o" "${libs[@]}" -lpthread -lrt -lm -o "$S/mayhem/out/$name-standalone"
}
link_harness smc_fuzzer  -std=c++17 "${LOGIC_DEFS[@]}" "${LOGIC_INC[@]}" -- "$F/liblogic.a"
link_harness ini_fuzzer  -std=c++17 "${LOGIC_DEFS[@]}" "${LOGIC_INC[@]}" -- "$F/liblogic.a"
link_harness lump_fuzzer -std=c++17 "${LOGIC_DEFS[@]}" "${LOGIC_INC[@]}" -- "$F/liblogic.a"
link_harness smx_fuzzer  -std=c++20 -fno-sanitize=signed-integer-overflow,alignment "${VM_DEFS[@]}" "${VM_INC[@]}" -- "$F/libsp.a"

# 1b) spcomp, the SourcePawn compiler (sourcepawn/compiler + libsmx + utils), as a libFuzzer
#     harness over RunCompiler() (mayhem/harnesses/spcomp_fuzzer.cpp), with a fresh
#     CompileContext per input. driver.cpp (spcomp's main + option parsing) is left out.
SPC_SOURCES="assembler array-helpers ast-printer builtin-generator coercion-rules compile-context
code-generator constant-fold data-queue errors ir-node lexer main name-resolution parse-node parser
pool-objects rtti-builder sci18n semantics semantics-types scopes source-file source-manager symbols
types"
A="$OUT/spc"; mkdir -p "$A" "$OUT/include"
# The compiler's version header is generated from product.version, as AMBuild does.
python3 "$SP/tools/generate_version_header.py" "$SP/product.version" "$OUT/include/sourcemod_version.h"
spc_jobs=()
q() { printf '%q ' "$@"; }
# amtl's HashInt64 (am-hashtable.h, inlined into every compiler TU) is an intentionally
# wrapping integer hash; it overflows on nearly every compile, so only the signed-overflow
# check is relaxed for the compiler objects. utils/byte-buffer.h memcpy()s a null source with
# length 0 when the .smx writer emits an empty section (every successful compile), so the
# nonnull-attribute check is relaxed there too. ASan and the rest of UBSan stay on and halting.
SPC_RELAX=-fno-sanitize=signed-integer-overflow,nonnull-attribute,alignment
SPC_FLAGS=(-std=c++20 "${FUZZ_FLAGS[@]}" -fsanitize=fuzzer-no-link $SPC_RELAX -w "${VM_DEFS[@]}" "${VM_INC[@]}" -I"$SP/compiler" -I"$OUT/include")
for f in $SPC_SOURCES; do
  spc_jobs+=("$(q "$CXX" "${SPC_FLAGS[@]}" -c "$SP/compiler/$f.cpp" -o "$A/spc_$f.o")")
done
for f in libsmx/data-pool libsmx/smx-builder third_party/amtl/amtl/experimental/am-argparser; do
  spc_jobs+=("$(q "$CXX" "${SPC_FLAGS[@]}" -c "$SP/$f.cpp" -o "$A/spc_$(echo "$f" | tr '/' '_').o")")
done
printf '%s\n' "${spc_jobs[@]}" | xargs -d '\n' -P "$MAYHEM_JOBS" -I{} bash -c '{}'
$CXX "${SPC_FLAGS[@]}" -c "$S/mayhem/harnesses/spcomp_fuzzer.cpp" -o "$F/spcomp_fuzzer.o"
$CXX "${FUZZ_FLAGS[@]}" $LIB_FUZZING_ENGINE "$F/spcomp_fuzzer.o" "$A"/spc_*.o "$F/lsan_off.o" \
  "$F/libsp.a" -lpthread -lrt -lm -o "$OUT/spcomp_fuzzer"
$CXX "${FUZZ_FLAGS[@]}" "$F/standalone_main.o" "$F/spcomp_fuzzer.o" "$A"/spc_*.o "$F/lsan_off.o" \
  "$F/libsp.a" -lpthread -lrt -lm -o "$OUT/spcomp_fuzzer-standalone"
rm -rf "$OUT/afl" "$OUT/spcomp"   # the former AFL-wrapped CLI build (idempotent re-runs)

# 2) Functional-check tools with normal flags (no sanitizers), for mayhem/test.sh.
build_flavor test -O2 $COVERAGE_FLAGS
T="$OUT/test"
$CXX -std=c++17 -O2 $COVERAGE_FLAGS -w "${LOGIC_DEFS[@]}" "${LOGIC_INC[@]}" \
  "$S/mayhem/harnesses/text_check.cpp" "$T/liblogic.a" -o "$OUT/text_check"
$CXX -std=c++20 -O2 $COVERAGE_FLAGS -w "${VM_DEFS[@]}" "${VM_INC[@]}" \
  "$S/mayhem/harnesses/smx_check.cpp" "$T/libsp.a" -lpthread -lrt -lm -o "$OUT/smx_check"
# The compiler again with normal flags, for test.sh's compile-and-verify cases.
mkdir -p "$T/spc"
spc_jobs=()
for f in $SPC_SOURCES driver; do
  spc_jobs+=("$(q "$CXX" -std=c++20 -O2 $COVERAGE_FLAGS -w "${VM_DEFS[@]}" "${VM_INC[@]}" -I"$SP/compiler" -I"$OUT/include" -c "$SP/compiler/$f.cpp" -o "$T/spc/spc_$f.o")")
done
for f in libsmx/data-pool libsmx/smx-builder third_party/amtl/amtl/experimental/am-argparser; do
  spc_jobs+=("$(q "$CXX" -std=c++20 -O2 $COVERAGE_FLAGS -w "${VM_DEFS[@]}" "${VM_INC[@]}" -c "$SP/$f.cpp" -o "$T/spc/spc_$(echo "$f" | tr '/' '_').o")")
done
printf '%s\n' "${spc_jobs[@]}" | xargs -d '\n' -P "$MAYHEM_JOBS" -I{} bash -c '{}'
$CXX $COVERAGE_FLAGS "$T"/spc/spc_*.o "$T/libsp.a" -lpthread -lrt -lm -o "$OUT/spcomp_check"

ls -l "$OUT"
