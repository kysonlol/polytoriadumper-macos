#pragma once

#include "types.hpp"
#include <chrono>
#include <vector>

void writeOffsets(const Client &client, const std::vector<Module> &modules,
                  std::chrono::steady_clock::time_point start);
