// Link-time definitions of the sourcemod.logic globals that core/logic/TextParsers.cpp
// references. The parser itself never dereferences them on the ParseSMCStream /
// ParseFile_INI / ParseFile_SMC paths; in the real extension they are filled in by
// the SourceMod core at load time.
#include "common_logic.h"

namespace SourceMod {
class CoreProvider;
}
using namespace SourceMod;

CoreProvider *bridge = nullptr;
IHandleSys *handlesys = nullptr;
ISourceMod *g_pSM = nullptr;
ILibrarySys *libsys = nullptr;
IShareSys *sharesys = nullptr;
SMGlobalClass *SMGlobalClass::head = nullptr;
