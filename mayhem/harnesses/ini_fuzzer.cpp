// Fuzzes SourceMod's INI parser, TextParsers::ParseFile_INI (core/logic/TextParsers.cpp).
// The API takes a path, so each input is written to a private temp file first.
#include <cstdint>
#include <cstddef>
#include <cstdlib>
#include <string>
#include <unistd.h>
#include "text_listeners.h"

extern TextParsers g_TextParser;
static std::string g_path;

extern "C" int LLVMFuzzerInitialize(int *argc, char ***argv) {
  const char *tmp = getenv("TMPDIR");
  std::string tmpl = std::string(tmp && *tmp ? tmp : "/tmp") + "/sm_ini_XXXXXX";
  int fd = mkstemp(&tmpl[0]);
  if (fd < 0) abort();
  close(fd);
  g_path = tmpl;
  return 0;
}

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  if (g_path.empty()) LLVMFuzzerInitialize(nullptr, nullptr);
  FILE *fp = fopen(g_path.c_str(), "wb");
  if (!fp) abort();
  fwrite(data, 1, size, fp);
  fclose(fp);
  TraceINI listener;
  unsigned int line = 0, col = 0;
  g_TextParser.ParseFile_INI(g_path.c_str(), &listener, &line, &col);
  return 0;
}
