// Functional check tool (built with normal flags, used by mayhem/test.sh): runs one of
// SourceMod's text parsers on a file and prints the callback trace.
//   text_check smc <file> | ini <file> | lump <file>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <sstream>
#include "text_listeners.h"
#include "LumpManager.h"

extern TextParsers g_TextParser;

int main(int argc, char **argv) {
  if (argc != 3) { fprintf(stderr, "usage: %s smc|ini|lump file\n", argv[0]); return 2; }
  if (!strcmp(argv[1], "smc")) {
    TraceSMC l; SMCStates st; char err[256] = "";
    SMCError e = g_TextParser.ParseSMCFile(argv[2], &l, &st, err, sizeof(err));
    fputs(l.out.c_str(), stdout);
    printf("result %d line %u col %u err [%s]\n", (int)e, st.line, st.col, err);
    return 0;
  }
  if (!strcmp(argv[1], "ini")) {
    TraceINI l; unsigned line = 0, col = 0;
    bool ok = g_TextParser.ParseFile_INI(argv[2], &l, &line, &col);
    fputs(l.out.c_str(), stdout);
    printf("result %d line %u col %u\n", ok, line, col);
    return 0;
  }
  if (!strcmp(argv[1], "lump")) {
    std::ifstream f(argv[2], std::ios::binary);
    std::stringstream ss; ss << f.rdbuf();
    EntityLumpManager m;
    auto r = m.Parse(ss.str().c_str());
    printf("status %d\n", (int)r.m_Status);
    if (r.m_Status == Status_OK) fputs(m.Dump().c_str(), stdout);
    return 0;
  }
  return 2;
}
