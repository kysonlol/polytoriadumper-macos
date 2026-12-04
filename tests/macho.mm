#include "polytoria/macho.hpp"
#include "polytoria/memory.hpp"
#include "polytoria/error.hpp"
#include <mach-o/fat.h>
#include <mach-o/loader.h>
#include <libkern/OSByteOrder.h>
#include <cstring>
#include <fstream>
#include <iostream>
#include <iterator>
#include <vector>

static std::vector<uint8_t> image;
static std::vector<segment_command_64> segments;
static uint64_t preferred;
static constexpr uint64_t base = 0x10000000000;

void readMemory(mach_port_t, uint64_t address, void *buffer, size_t size) {
    for (const auto &segment : segments) {
        if (segment.vmaddr < preferred)
            continue;
        uint64_t start = base + segment.vmaddr - preferred;
        if (address < start || address - start > segment.filesize)
            continue;
        uint64_t offset = address - start;
        if (size > segment.filesize - offset)
            continue;
        uint64_t file = segment.fileoff + offset;
        require(file <= image.size() && size <= image.size() - file, "Test image read outside file");
        memcpy(buffer, image.data() + file, size);
        return;
    }
    throw std::runtime_error("Test image read outside mapped segments");
}

static Module inspect(std::vector<uint8_t> bytes, const std::string &name) {
    image = std::move(bytes);
    segments.clear();
    require(image.size() >= sizeof(mach_header_64), "Truncated test image");
    mach_header_64 header{};
    memcpy(&header, image.data(), sizeof(header));
    size_t pos = sizeof(header);
    preferred = 0;
    for (uint32_t i = 0; i < header.ncmds; ++i) {
        require(pos + sizeof(load_command) <= image.size(), "Truncated test commands");
        load_command command{};
        memcpy(&command, image.data() + pos, sizeof(command));
        if (command.cmd == LC_SEGMENT_64) {
            require(pos + sizeof(segment_command_64) <= image.size(), "Truncated test segment");
            segment_command_64 segment{};
            memcpy(&segment, image.data() + pos, sizeof(segment));
            segments.push_back(segment);
            if (!segment.fileoff && segment.filesize >= sizeof(header))
                preferred = segment.vmaddr;
        }
        pos += command.cmdsize;
    }
    return inspectModule(MACH_PORT_NULL, {base, 0, 0}, name);
}

static std::vector<uint8_t> fixture(const std::vector<uint8_t> &trie) {
    std::vector<uint8_t> bytes(512 + trie.size());
    mach_header_64 header{};
    header.magic = MH_MAGIC_64;
    header.ncmds = 2;
    header.sizeofcmds = sizeof(segment_command_64) + sizeof(linkedit_data_command);
    segment_command_64 segment{};
    segment.cmd = LC_SEGMENT_64;
    segment.cmdsize = sizeof(segment);
    segment.filesize = segment.vmsize = bytes.size();
    segment.initprot = VM_PROT_READ | VM_PROT_EXECUTE;
    linkedit_data_command exports{};
    exports.cmd = LC_DYLD_EXPORTS_TRIE;
    exports.cmdsize = sizeof(exports);
    exports.dataoff = 512;
    exports.datasize = trie.size();
    memcpy(bytes.data(), &header, sizeof(header));
    memcpy(bytes.data() + sizeof(header), &segment, sizeof(segment));
    memcpy(bytes.data() + sizeof(header) + sizeof(segment), &exports, sizeof(exports));
    memcpy(bytes.data() + 512, trie.data(), trie.size());
    return bytes;
}

int main(int argc, char **argv) {
    try {
        std::vector<uint8_t> trie{0, 1, 0, 4, 0, 1};
        const std::string name = "_lua_gettop";
        trie.insert(trie.end(), name.begin(), name.end());
        trie.push_back(0);
        trie.push_back(static_cast<uint8_t>(trie.size() + 1));
        trie.insert(trie.end(), {2, 0, 0x20, 0});
        auto module = inspect(fixture(trie), "empty-edge");
        require(module.offsets.at("lua_gettop") == 0x20, "Empty edge lost its function export");
        bool rejected = false;
        try {
            inspect(fixture({0, 1, 0, 4, 0, 1, 0, 0}), "cycle");
        } catch (const std::runtime_error &error) {
            rejected = std::string(error.what()) == "Cyclic export trie";
        }
        require(rejected, "Empty-edge cycle was not rejected");
        std::cout << "PASS empty edge and cycle regressions\n";
        for (int i = 1; i < argc; ++i) {
            std::ifstream file(argv[i], std::ios::binary);
            require(file.good(), "Cannot open test image");
            std::vector<uint8_t> bytes((std::istreambuf_iterator<char>(file)), {});
            uint32_t magic = 0;
            require(bytes.size() >= sizeof(fat_header), "Truncated input");
            memcpy(&magic, bytes.data(), sizeof(magic));
            if (magic == FAT_CIGAM) {
                fat_header header{};
                memcpy(&header, bytes.data(), sizeof(header));
                for (uint32_t j = 0; j < OSSwapBigToHostInt32(header.nfat_arch); ++j) {
                    fat_arch arch{};
                    size_t pos = sizeof(header) + j * sizeof(arch);
                    require(pos + sizeof(arch) <= bytes.size(), "Truncated fat header");
                    memcpy(&arch, bytes.data() + pos, sizeof(arch));
                    size_t offset = OSSwapBigToHostInt32(arch.offset);
                    size_t size = OSSwapBigToHostInt32(arch.size);
                    require(offset <= bytes.size() && size <= bytes.size() - offset, "Invalid fat slice");
                    auto parsed = inspect({bytes.begin() + offset, bytes.begin() + offset + size}, argv[i]);
                    std::cout << "PASS " << argv[i] << " architecture " << OSSwapBigToHostInt32(arch.cputype)
                              << ": " << parsed.offsets.size() << " Lua exports\n";
                }
            } else {
                auto parsed = inspect(std::move(bytes), argv[i]);
                std::cout << "PASS " << argv[i] << ": " << parsed.offsets.size() << " Lua exports\n";
            }
        }
        return 0;
    } catch (const std::exception &error) {
        std::cerr << error.what() << '\n';
        return 1;
    }
}
