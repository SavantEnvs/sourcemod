// Fuzzes SourceMod's SMC (KeyValues-like) text parser, TextParsers::ParseSMCStream —
// the parser under every gamedata, translation, admin and core config file
// (core/logic/TextParsers.cpp). The input is the file content.
#include <cstdint>
#include <cstddef>
#include "text_listeners.h"

extern TextParsers g_TextParser;

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  TraceSMC listener;
  SMCStates states;
  char err[256];
  g_TextParser.ParseSMCStream(reinterpret_cast<const char *>(data), size, &listener, &states,
                              err, sizeof(err));
  return 0;
}
