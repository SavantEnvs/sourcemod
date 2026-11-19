// Listeners that record every callback the SourceMod text parsers make into a
// canonical trace string, so the fuzz harnesses exercise the whole callback path
// and the test driver can compare the trace against a golden file.
#pragma once
#include <string>
#include <cstdio>
#include "TextParsers.h"

using namespace SourceMod;

struct TraceSMC : public ITextListener_SMC {
  std::string out;
  void ReadSMC_ParseStart() override { out += "start\n"; }
  void ReadSMC_ParseEnd(bool halted, bool failed) override {
    out += "end halted=" + std::to_string(halted) + " failed=" + std::to_string(failed) + "\n";
  }
  SMCResult ReadSMC_NewSection(const SMCStates *st, const char *name) override {
    out += "L" + std::to_string(st->line) + " section [" + name + "]\n";
    return SMCResult_Continue;
  }
  SMCResult ReadSMC_KeyValue(const SMCStates *st, const char *key, const char *value) override {
    out += "L" + std::to_string(st->line) + " kv [" + key + "]=[" + value + "]\n";
    return SMCResult_Continue;
  }
  SMCResult ReadSMC_LeavingSection(const SMCStates *st) override {
    out += "L" + std::to_string(st->line) + " leave\n";
    return SMCResult_Continue;
  }
  SMCResult ReadSMC_RawLine(const SMCStates *st, const char *line) override {
    (void)line;
    return SMCResult_Continue;
  }
};

struct TraceINI : public ITextListener_INI {
  std::string out;
  bool ReadINI_NewSection(const char *section, bool invalid_tokens, bool close_bracket,
                          bool extra_tokens, unsigned int *curtok) override {
    out += std::string("section [") + section + "] inv=" + std::to_string(invalid_tokens) +
           " close=" + std::to_string(close_bracket) + " extra=" + std::to_string(extra_tokens) + "\n";
    return true;
  }
  bool ReadINI_KeyValue(const char *key, const char *value, bool invalid_tokens,
                        bool equal_token, bool quotes, unsigned int *curtok) override {
    out += std::string("kv [") + key + "]=[" + (value ? value : "(null)") + "] inv=" +
           std::to_string(invalid_tokens) + " eq=" + std::to_string(equal_token) +
           " q=" + std::to_string(quotes) + "\n";
    return true;
  }
  bool ReadINI_RawLine(const char *line, unsigned int *curtok) override {
    (void)line;
    return true;
  }
};
