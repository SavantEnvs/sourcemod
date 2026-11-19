// Fuzzes the SourcePawn compiler (spcomp) on one .sp plugin source per input, through its
// public entry point RunCompiler() — what spcomp's own main() (sourcepawn/compiler/driver.cpp)
// does after option parsing: lexer + preprocessor, parser, name binding, semantic analysis,
// constant folding, code generation, the assembler and the .smx writer/verifier.
//
// This is what upstream's sourcepawn/compiler/fuzzing/llvm.cpp intends, but that stub never
// passes its input to the compiler. Each input is written to a relative scratch file in the
// working directory (RunCompiler reads its source from a path), compiled with a fresh
// CompileContext, and the plugin is written to a relative scratch .smx.
#include <cstddef>
#include <cstdint>
#include <cstdio>

#include "compile-context.h"
#include "compile-options.h"
#include "sc.h"

using namespace sp;
using namespace sp::cc;

static const char kInput[] = "spcomp-fuzz-input.sp";
static const char kOutput[] = "spcomp-fuzz-output.smx";

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  FILE *fp = fopen(kInput, "wb");
  if (!fp) return 0;
  if (size && fwrite(data, 1, size, fp) != size) { fclose(fp); return 0; }
  fclose(fp);

  CompileContext cc;
  cc.options()->source_files.emplace_back(kInput);
  cc.options()->verbosity = 0;
  cc.set_outfname(kOutput);
  // spcomp re-loads the plugin it wrote into the VM to verify it (assembler.cpp VerifyBinary),
  // through sp::Environment::New(), which asserts that it is called once per process (the
  // environment singleton is never reset). That check is what spcomp --no-verify skips; it is
  // turned off here so every input compiles in-process. The smx-fuzzer target fuzzes that
  // loader and verifier directly.
  cc.set_verify_output(false);

  // argv[0] has no directory, so setconfig() adds no implicit include path: only the
  // input itself is compiled (the default "sourcemod" include is a tryinclude).
  char prog[] = "spcomp";
  char *argv[] = {prog, nullptr};
  RunCompiler(1, argv, cc);
  return 0;
}
