#include "polytoria/dumper.hpp"
#include "polytoria/console.hpp"
#include "polytoria/error.hpp"
#include "polytoria/process.hpp"
#include "polytoria/memory.hpp"
#include "polytoria/macho.hpp"
#include "polytoria/offsets.hpp"
#include <libproc.h>
#include <algorithm>
#include <cctype>
#include <chrono>
#include <filesystem>


namespace fs = std::filesystem;

int runDumper() {
    console::log(console::Level::Info, "Polytoria Dumper");
    console::log(console::Level::Info, "Made by kysonlol");
    console::log(console::Level::Info, "discord.gg/prismmacos");
    console::blank();
    console::log(console::Level::Progress, "Dumper starting..");
    auto start = std::chrono::steady_clock::now();
    auto clients = findClients();
    if (clients.empty()) {
        console::message(console::Level::Warning, "No running Polytoria Client found");
        return 1;
    }
    require(clients.size() == 1, "Multiple matching Polytoria Clients found; leave one client running and retry");
    const Client &client = clients.front();
    Task task;
    kern_return_t result = task_for_pid(mach_task_self(), client.pid, &task.port);
    require(result == KERN_SUCCESS, "task_for_pid failed: " + std::string(mach_error_string(result)) +
        ". Run with authorized task access; macOS may deny access based on the client's signing and entitlements.");
    char confirmed[PROC_PIDPATHINFO_MAXSIZE] = {};
    require(proc_pidpath(client.pid, confirmed, sizeof(confirmed)) > 0 && client.path == confirmed,
        "Client exited or its executable changed during attachment");
    std::vector<Module> modules;
    for (const auto &image : loadedImages(task.port)) {
        std::string path = readString(task.port, image.path);
        std::string name = fs::path(path).filename().string();
        std::transform(name.begin(), name.end(), name.begin(), [](unsigned char c) { return static_cast<char>(std::tolower(c)); });
        if (path != client.path && name.find("luau") == std::string::npos && name.find("polytoria") == std::string::npos)
            continue;
        auto module = inspectModule(task.port, image, path);
        if (module.offsets.count("luau_load") && module.offsets.count("lua_pushcclosurek"))
            modules.push_back(std::move(module));
    }
    require(!modules.empty(), "No loaded Luau VM exports found; open a world and run the dumper again");
    std::sort(modules.begin(), modules.end(), [](const auto &a, const auto &b) { return a.path < b.path; });
    writeOffsets(client, modules, start);
    return 0;
}
