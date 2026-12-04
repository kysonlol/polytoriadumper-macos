#include "polytoria/macho.hpp"
#include "polytoria/memory.hpp"
#include "polytoria/error.hpp"
#include <mach-o/loader.h>
#include <algorithm>
#include <cstring>
#include <filesystem>
#include <vector>

namespace fs = std::filesystem;

static uint64_t uleb(const std::vector<uint8_t> &data, size_t &cursor, size_t end) {
    uint64_t value = 0;
    for (unsigned shift = 0; shift < 70; shift += 7) {
        require(cursor < end, "Truncated export trie integer");
        uint8_t byte = data[cursor++];
        require(shift != 63 || (byte & 0x7e) == 0, "Export trie integer overflow");
        value |= static_cast<uint64_t>(byte & 0x7f) << shift;
        if (!(byte & 0x80))
            return value;
    }
    throw std::runtime_error("Export trie integer overflow");
}

static bool luaName(const std::string &name) {
    return name.rfind("lua_", 0) == 0 || name.rfind("luaL_", 0) == 0 || name.rfind("luau_", 0) == 0;
}

Module inspectModule(mach_port_t task, const ImageInfo &image, const std::string &path) {
    Module module{fs::path(path).filename().string(), path, image.base, {}};
    auto header = readObject<mach_header_64>(task, image.base);
    require(header.magic == MH_MAGIC_64, "Invalid 64-bit Mach-O header in " + path);
    require(header.sizeofcmds <= 16 * 1024 * 1024 && header.ncmds <= header.sizeofcmds / sizeof(load_command), "Invalid Mach-O load commands");
    std::vector<uint8_t> commands(header.sizeofcmds);
    readMemory(task, image.base + sizeof(header), commands.data(), commands.size());
    std::vector<segment_command_64> segments;
    uint64_t preferred = 0;
    uint64_t exportOffset = 0;
    uint64_t exportSize = 0;
    bool foundBase = false;
    size_t cursor = 0;
    for (uint32_t i = 0; i < header.ncmds; ++i) {
        require(cursor + sizeof(load_command) <= commands.size(), "Truncated Mach-O load command");
        load_command command{};
        memcpy(&command, commands.data() + cursor, sizeof(command));
        require(command.cmdsize >= sizeof(command) && command.cmdsize <= commands.size() - cursor, "Invalid Mach-O command size");
        if (command.cmd == LC_SEGMENT_64) {
            require(command.cmdsize >= sizeof(segment_command_64), "Truncated segment command");
            segment_command_64 segment{};
            memcpy(&segment, commands.data() + cursor, sizeof(segment));
            segments.push_back(segment);
            if (segment.fileoff == 0 && segment.filesize >= sizeof(header)) {
                preferred = segment.vmaddr;
                foundBase = true;
            }
        } else if (command.cmd == LC_DYLD_EXPORTS_TRIE) {
            require(command.cmdsize >= sizeof(linkedit_data_command), "Truncated export command");
            linkedit_data_command exports{};
            memcpy(&exports, commands.data() + cursor, sizeof(exports));
            exportOffset = exports.dataoff;
            exportSize = exports.datasize;
        } else if ((command.cmd == LC_DYLD_INFO || command.cmd == LC_DYLD_INFO_ONLY) && !exportSize) {
            require(command.cmdsize >= sizeof(dyld_info_command), "Truncated dyld command");
            dyld_info_command exports{};
            memcpy(&exports, commands.data() + cursor, sizeof(exports));
            exportOffset = exports.export_off;
            exportSize = exports.export_size;
        }
        cursor += command.cmdsize;
    }
    if (!exportSize)
        return module;
    require(foundBase && image.base >= preferred && exportSize <= 64 * 1024 * 1024, "Invalid Mach-O export layout");
    uint64_t slide = image.base - preferred;
    uint64_t trieAddress = 0;
    for (const auto &segment : segments) {
        if (exportOffset >= segment.fileoff && exportOffset - segment.fileoff <= segment.filesize &&
            exportSize <= segment.filesize - (exportOffset - segment.fileoff)) {
            require(segment.vmaddr <= UINT64_MAX - slide, "Segment address overflow");
            uint64_t start = segment.vmaddr + slide;
            require(exportOffset - segment.fileoff <= UINT64_MAX - start, "Export address overflow");
            trieAddress = start + exportOffset - segment.fileoff;
            break;
        }
    }
    require(trieAddress != 0, "Export trie is outside the loaded segments");
    std::vector<uint8_t> trie(exportSize);
    readMemory(task, trieAddress, trie.data(), trie.size());
    struct Node { size_t offset; std::string name; std::vector<size_t> ancestors; };
    std::vector<Node> pending{{0, "", {}}};
    size_t visited = 0;
    while (!pending.empty()) {
        Node node = std::move(pending.back());
        pending.pop_back();
        require(++visited <= 1000000 && node.name.size() <= 4096 && node.offset < trie.size(), "Invalid export trie");
        size_t pos = node.offset;
        uint64_t terminalSize = uleb(trie, pos, trie.size());
        require(terminalSize <= trie.size() - pos, "Truncated export terminal");
        size_t children = pos + terminalSize;
        if (terminalSize) {
            uint64_t flags = uleb(trie, pos, children);
            if (!(flags & EXPORT_SYMBOL_FLAGS_REEXPORT) &&
                (flags & EXPORT_SYMBOL_FLAGS_KIND_MASK) == EXPORT_SYMBOL_FLAGS_KIND_REGULAR) {
                uint64_t offset = uleb(trie, pos, children);
                std::string name = node.name;
                if (!name.empty() && name[0] == '_')
                    name.erase(0, 1);
                bool executable = std::any_of(segments.begin(), segments.end(), [&](const auto &segment) {
                    if (!(segment.initprot & VM_PROT_EXECUTE) || segment.vmaddr < preferred)
                        return false;
                    uint64_t start = segment.vmaddr - preferred;
                    return offset >= start && offset - start < segment.vmsize;
                });
                if (luaName(name) && executable)
                    module.offsets.emplace(name, offset);
            }
        }
        pos = children;
        require(pos < trie.size(), "Missing export trie child count");
        unsigned childCount = trie[pos++];
        for (unsigned i = 0; i < childCount; ++i) {
            std::string edge;
            while (pos < trie.size() && trie[pos])
                edge.push_back(static_cast<char>(trie[pos++]));
            require(pos < trie.size(), "Unterminated export trie edge");
            ++pos;
            uint64_t child = uleb(trie, pos, trie.size());
            require(child != node.offset && child < trie.size(), "Invalid export trie child");
            require(std::find(node.ancestors.begin(), node.ancestors.end(), child) == node.ancestors.end(), "Cyclic export trie");
            auto ancestors = node.ancestors;
            ancestors.push_back(node.offset);
            pending.push_back({static_cast<size_t>(child), node.name + edge, std::move(ancestors)});
        }
    }
    return module;
}

