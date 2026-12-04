#include "polytoria/memory.hpp"
#include "polytoria/error.hpp"
#include <libproc.h>
#include <mach/mach_vm.h>
#include <algorithm>
#include <chrono>
#include <cstring>
#include <thread>

void readMemory(mach_port_t task, uint64_t address, void *buffer, size_t size) {
    require(size <= 64 * 1024 * 1024, "Remote read exceeds size limit");
    require(address <= UINT64_MAX - size, "Remote address overflow");
    mach_vm_size_t copied = 0;
    kern_return_t result = mach_vm_read_overwrite(task, address, size, reinterpret_cast<mach_vm_address_t>(buffer), &copied);
    require(result == KERN_SUCCESS && copied == size, "Cannot read client memory: " + std::string(mach_error_string(result)));
}

std::string readString(mach_port_t task, uint64_t address) {
    std::string value;
    while (value.size() < PROC_PIDPATHINFO_MAXSIZE) {
        char buffer[256];
        size_t count = std::min(sizeof(buffer), static_cast<size_t>(4096 - (address & 4095)));
        readMemory(task, address, buffer, count);
        const char *end = static_cast<const char *>(memchr(buffer, 0, count));
        value.append(buffer, end ? static_cast<size_t>(end - buffer) : count);
        if (end)
            return value;
        address += count;
    }
    throw std::runtime_error("Unterminated image path");
}

std::vector<ImageInfo> loadedImages(mach_port_t task) {
    task_dyld_info_data_t info{};
    mach_msg_type_number_t count = TASK_DYLD_INFO_COUNT;
    kern_return_t result = task_info(task, TASK_DYLD_INFO, reinterpret_cast<task_info_t>(&info), &count);
    require(result == KERN_SUCCESS, "Cannot read dyld information: " + std::string(mach_error_string(result)));
    require(info.all_image_info_format == TASK_DYLD_ALL_IMAGE_INFO_64, "Only 64-bit clients are supported");
    for (unsigned attempt = 0; attempt < 20; ++attempt) {
        auto before = readObject<ImageList>(task, info.all_image_info_addr);
        if (before.array && before.count && before.count <= 16384) {
            std::vector<ImageInfo> images(before.count);
            readMemory(task, before.array, images.data(), images.size() * sizeof(ImageInfo));
            auto after = readObject<ImageList>(task, info.all_image_info_addr);
            if (before.array == after.array && before.count == after.count)
                return images;
        }
        std::this_thread::sleep_for(std::chrono::milliseconds(10));
    }
    throw std::runtime_error("Client image list is unavailable or changing; run the dumper again");
}

