// Fuzzes the BSP entity-lump parser, EntityLumpManager::Parse (core/logic/LumpManager.cpp),
// which parses the map's entity string; then Dump()s and re-parses the result, as
// SourceMod does when plugins edit the lump.
#include <cstdint>
#include <cstddef>
#include <string>
#include "LumpManager.h"

extern "C" int LLVMFuzzerTestOneInput(const uint8_t *data, size_t size) {
  std::string s(reinterpret_cast<const char *>(data), size);  // Parse takes a C string
  EntityLumpManager m;
  if (m.Parse(s.c_str()).m_Status != Status_OK) return 0;
  std::string dumped = m.Dump();
  EntityLumpManager m2;
  m2.Parse(dumped.c_str());
  return 0;
}
