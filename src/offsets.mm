#import <Foundation/Foundation.h>
#include "polytoria/offsets.hpp"
#include "polytoria/console.hpp"
#include "polytoria/error.hpp"
#include <algorithm>
#include <cctype>
#include <filesystem>
#include <iomanip>
#include <set>
#include <sstream>

namespace fs = std::filesystem;

static std::string identifier(std::string value) {
    for (char &c : value)
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')))
            c = '_';
    return "module_" + value;
}

void writeOffsets(const Client &client, const std::vector<Module> &modules,
                  std::chrono::steady_clock::time_point start) {
    std::ostringstream body;
    body << "#pragma once\n\n#include <cstdint>\n\nnamespace offsets {\n\n";
    size_t total = 0;
    std::set<std::string> namespaces;
    for (const auto &module : modules) {
        std::string scope = identifier(module.name);
        while (!namespaces.insert(scope).second)
            scope += "_";
        body << "    namespace " << scope << " {\n\n"
             << "        inline constexpr const char* module = " << std::quoted(module.path) << ";\n\n";
        for (const auto &[name, offset] : module.offsets) {
            require(std::all_of(name.begin(), name.end(), [](unsigned char c) { return std::isalnum(c) || c == '_'; }), "Invalid export identifier");
            body << "        inline constexpr std::uintptr_t " << name << " = 0x" << std::hex << std::uppercase << offset << ";\n";
            std::ostringstream message;
            message << name << ", 0x" << std::hex << std::uppercase << offset;
            console::log(console::Level::Offset, message.str());
            ++total;
        }
        body << "\n    }\n\n";
    }
    body << "}\n";
    fs::path output = fs::current_path() / "offsets.h";
    double elapsed = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start).count();
    std::ostringstream content;
    content << "// " << client.version << "\n// Dumped in " << std::fixed << std::setprecision(3) << elapsed
        << " milliseconds\n// https://github.com/kysonlol/polytoriadumper-macos\n\n" << body.str();
    std::string contents = content.str();
    NSString *text = [[NSString alloc] initWithBytes:contents.data() length:contents.size() encoding:NSUTF8StringEncoding];
    NSError *error = nil;
    BOOL written = [text writeToFile:[NSString stringWithUTF8String:output.c_str()] atomically:YES encoding:NSUTF8StringEncoding error:&error];
    require(written, error ? std::string(error.localizedDescription.UTF8String) : "Cannot write offsets.h");
    console::log(console::Level::Success, "[Offset]", "Complete! " + std::to_string(total) + " offsets written to offsets.h");
    console::log(console::Level::Success, "[Done]", "Dump complete! File is located in " + output.string());
}
