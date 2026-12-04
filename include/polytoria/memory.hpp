#pragma once

#include "types.hpp"
#include <cstddef>
#include <vector>

void readMemory(mach_port_t task, uint64_t address, void *buffer, size_t size);
std::string readString(mach_port_t task, uint64_t address);
std::vector<ImageInfo> loadedImages(mach_port_t task);

template <typename T> T readObject(mach_port_t task, uint64_t address) {
    T value{};
    readMemory(task, address, &value, sizeof(value));
    return value;
}

