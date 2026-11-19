// Fuzzes the SourcePawn .smx plugin loader and bytecode verifier — what SourceMod
// runs on every plugin file it loads: sp::Environment::LoadBinaryFromMemory (smx-image.cpp:
// header, zlib decompression, section table, names, RTTI, debug info) followed by
// BaseRuntime::PerformFullValidation (method verifier over every function), as
// sourcepawn/tools/verifier does for a file.
#include <cstdint>
#include <cstddef>
#include <cstring>
#include <memory>
#include "vm/environment.h"
#include "vm/api.h"
#include "vm/base-runtime.h"

using namespace sp;
using namespace SourcePawn;

static Environment *g_env = nullptr;

static void FreeImage(uint8_t *p) { delete[] p; }

extern "C" int LLVMFuzzerInitialize(int *argc, char ***argv) {
  g_env = Environment::New();
  if (!g_env) abort();
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  if (!g_env) LLVMFuzzerInitialize(nullptr, nullptr);
  // The image takes ownership of an exact-size heap copy, so any read past the
  // end of the file is caught by ASan.
  uint8_t *buf = new uint8_t[size ? size : 1];
  if (size) memcpy(buf, data, size);
  ExceptionHandler eh(g_env);
  std::unique_ptr<BaseRuntime> rt(g_env->LoadBinaryFromMemory("fuzz.smx", buf, size, FreeImage));
  if (!rt) return 0;
  rt->PerformFullValidation();
  return 0;
}
