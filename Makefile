CXX = clang++
CPPFLAGS = -Iinclude
CXXFLAGS = -std=c++17 -O2 -Wall -Wextra -Wpedantic -fobjc-arc
TARGET = bin/PolytoriaDumper
SOURCES = $(wildcard src/*.mm)
OBJECTS = $(patsubst src/%.mm,build/%.o,$(SOURCES))
DEPS = $(OBJECTS:.o=.d)

all: $(TARGET)

$(TARGET): $(OBJECTS) | bin
	$(CXX) $(CXXFLAGS) $(OBJECTS) -framework Foundation -o $@

build/%.o: src/%.mm | build
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -MMD -MP -c $< -o $@

build bin:
	mkdir -p $@

clean:
	rm -rf build
	rm -f $(TARGET)

build/macho-tests: tests/macho.mm build/macho.o | build
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) tests/macho.mm build/macho.o -o $@

test: build/macho-tests
	./build/macho-tests

-include $(DEPS)

.PHONY: all clean test
