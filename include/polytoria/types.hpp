#pragma once

#include <mach/mach.h>
#include <cstdint>
#include <map>
#include <string>
#include <sys/types.h>

struct Client {
    pid_t pid;
    std::string path;
    std::string version;
};

struct Task {
    mach_port_t port = MACH_PORT_NULL;
    ~Task() {
        if (port != MACH_PORT_NULL)
            mach_port_deallocate(mach_task_self(), port);
    }
};

struct ImageInfo {
    uint64_t base;
    uint64_t path;
    uint64_t modified;
};

struct ImageList {
    uint32_t version;
    uint32_t count;
    uint64_t array;
};

struct Module {
    std::string name;
    std::string path;
    uint64_t base;
    std::map<std::string, uint64_t> offsets;
};

