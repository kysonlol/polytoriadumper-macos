#import <Foundation/Foundation.h>
#include "polytoria/console.hpp"
#include "polytoria/dumper.hpp"
#include <exception>

int main() {
    @autoreleasepool {
        try {
            return runDumper();
        } catch (const std::exception &error) {
            console::log(console::Level::Error, error.what());
            return 1;
        }
    }
}
