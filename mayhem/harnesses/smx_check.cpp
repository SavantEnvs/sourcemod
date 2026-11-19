// Functional check tool (built with normal flags, used by mayhem/test.sh): loads an
// .smx, validates it and prints its public functions and the verifier verdict.
#include <cstdio>
#include <memory>
#include "vm/environment.h"
#include "vm/api.h"
#include "vm/base-runtime.h"

using namespace sp;
using namespace SourcePawn;

int main(int argc, char **argv) {
  if (argc != 2) { fprintf(stderr, "usage: %s file.smx\n", argv[0]); return 2; }
  Environment *env = Environment::New();
  if (!env) return 2;
  int rc = 0;
  {
    ExceptionHandler eh(env);
    std::unique_ptr<BaseRuntime> rt(env->LoadBinaryFromFile(argv[1]));
    if (!rt) {
      printf("load failed: %s\n", eh.HasException() ? eh.Message() : "unknown");
      rc = 1;
    } else {
      uint32_t n = rt->GetPublicsNum();
      printf("publics %u\n", n);
      for (uint32_t i = 0; i < n; i++) {
        sp_public_t *pub;
        if (rt->GetPublicByIndex(i, &pub) == SP_ERROR_NONE) printf("public %s\n", pub->name);
      }
      printf("natives %u\n", rt->GetNativesNum());
      for (uint32_t i = 0; i < rt->GetNativesNum(); i++) {
        const sp_native_t *nat = rt->GetNative(i);
        if (nat) printf("native %s\n", nat->name);
      }
      bool ok = rt->PerformFullValidation();
      printf("valid %d %s\n", ok, (!ok && eh.HasException()) ? eh.Message() : "");
      rc = ok ? 0 : 1;
    }
  }
  env->Shutdown();
  delete env;
  return rc;
}
