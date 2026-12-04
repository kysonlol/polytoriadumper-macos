#include "polytoria/process.hpp"
#include "polytoria/error.hpp"
#include <libproc.h>
#include <algorithm>
#include <cerrno>
#include <cstring>

std::vector<Client> findClients() {
    int bytes = proc_listpids(PROC_ALL_PIDS, 0, nullptr, 0);
    require(bytes > 0, "Cannot enumerate processes: " + std::string(strerror(errno)));
    std::vector<pid_t> pids;
    int actual = 0;
    for (unsigned attempt = 0; attempt < 8; ++attempt) {
        pids.resize(static_cast<size_t>(bytes) / sizeof(pid_t) + 256);
        actual = proc_listpids(PROC_ALL_PIDS, 0, pids.data(), static_cast<int>(pids.size() * sizeof(pid_t)));
        require(actual > 0, "Cannot enumerate processes: " + std::string(strerror(errno)));
        if (static_cast<size_t>(actual) < pids.size() * sizeof(pid_t))
            break;
        bytes = actual + 4096;
    }
    std::vector<Client> clients;
    const std::string marker = "/Library/Application Support/Polytoria/Client/";
    const std::string suffix = "/Polytoria Client.app/Contents/MacOS/Polytoria";
    for (size_t i = 0; i < static_cast<size_t>(actual) / sizeof(pid_t); ++i) {
        if (pids[i] <= 0)
            continue;
        char buffer[PROC_PIDPATHINFO_MAXSIZE] = {};
        if (proc_pidpath(pids[i], buffer, sizeof(buffer)) <= 0)
            continue;
        std::string path(buffer);
        if (path.compare(0, 7, "/Users/") != 0)
            continue;
        size_t userEnd = path.find('/', 7);
        if (userEnd == std::string::npos || path.compare(userEnd, marker.size(), marker) != 0)
            continue;
        size_t start = userEnd + marker.size();
        size_t end = path.find('/', start);
        if (end == std::string::npos || path.substr(end) != suffix)
            continue;
        std::string version = path.substr(start, end - start);
        if (version.empty() || !std::all_of(version.begin(), version.end(), [](unsigned char c) {
            return (c >= '0' && c <= '9') || c == '.';
        }))
            continue;
        clients.push_back({pids[i], path, version});
    }
    std::sort(clients.begin(), clients.end(), [](const Client &a, const Client &b) { return a.pid < b.pid; });
    return clients;
}

