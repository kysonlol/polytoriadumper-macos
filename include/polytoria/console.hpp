#pragma once

#include <string>

namespace console {
enum class Level { Info, Progress, Offset, Success, Warning, Error };

void log(Level level, const std::string &text);
void log(Level level, const std::string &label, const std::string &text);
void message(Level level, const std::string &text);
void blank();
}
