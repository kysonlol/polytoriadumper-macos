#include "polytoria/console.hpp"
#include <unistd.h>
#include <cstdlib>
#include <cstring>
#include <iostream>

namespace console {
namespace {
const char *color(Level level) {
    switch (level) {
        case Level::Info: return "\033[36m";
        case Level::Progress: return "\033[34m";
        case Level::Offset: return "\033[35m";
        case Level::Success: return "\033[32m";
        case Level::Warning: return "\033[33m";
        case Level::Error: return "\033[31m";
    }
    return "";
}

const char *label(Level level) {
    switch (level) {
        case Level::Info: return "[Info]";
        case Level::Progress: return "[Dumper]";
        case Level::Offset: return "[Offset]";
        case Level::Success: return "[Done]";
        case Level::Warning: return "[Warning]";
        case Level::Error: return "[Error]";
    }
    return "";
}

bool colorsEnabled(Level level) {
    const char *term = std::getenv("TERM");
    return isatty(level == Level::Error ? STDERR_FILENO : STDOUT_FILENO) &&
        !std::getenv("NO_COLOR") && (!term || std::strcmp(term, "dumb") != 0);
}
}

void message(Level level, const std::string &text) {
    std::ostream &stream = level == Level::Error ? std::cerr : std::cout;
    bool colored = colorsEnabled(level);
    if (colored)
        stream << color(level);
    stream << text;
    if (colored)
        stream << "\033[0m";
    stream << '\n' << std::flush;
}

void log(Level level, const std::string &text) {
    log(level, label(level), text);
}

void log(Level level, const std::string &prefix, const std::string &text) {
    message(level, prefix + " " + text);
}

void blank() {
    std::cout << '\n' << std::flush;
}
}
