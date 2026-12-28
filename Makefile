CXX ?= g++
AR ?= ar
CPPFLAGS += -Iinclude
CXXFLAGS ?= -std=c++20 -O2 -g -Wall -Wextra -Wpedantic
LDLIBS += -lz -pthread
BUILD := build/host
CORE := $(wildcard src/data/*.cpp src/assets/*.cpp src/world/*.cpp src/runtime/*.cpp) $(wildcard src/render/render_core.cpp) src/library.cpp src/import.cpp src/probe.cpp
OBJECTS := $(patsubst %.cpp,$(BUILD)/%.o,$(CORE))
TEST_SOURCES := $(wildcard tests/test_*.cpp)
TEST_BINS := $(patsubst tests/%.cpp,$(BUILD)/%,$(TEST_SOURCES))
.PHONY: all test clean
all: $(BUILD)/skyprobe $(TEST_BINS)
$(BUILD)/%.o: %.cpp
	@mkdir -p $(@D)
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) -MMD -MP -c $< -o $@
$(BUILD)/libskycore.a: $(OBJECTS)
	$(AR) rcs $@ $^
$(BUILD)/skyprobe: tools/skyprobe.cpp $(BUILD)/libskycore.a
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) $< $(BUILD)/libskycore.a $(LDLIBS) -o $@
$(BUILD)/test_%: tests/test_%.cpp $(BUILD)/libskycore.a
	$(CXX) $(CPPFLAGS) $(CXXFLAGS) $< $(BUILD)/libskycore.a $(LDLIBS) -o $@
test: all
	@set -e; for t in $(TEST_BINS); do echo "=== $$t ==="; "$$t"; done
	$(BUILD)/skyprobe --self-test $(BUILD)/synthetic
	$(BUILD)/skyprobe --terrain-test $(BUILD)/synthetic-terrain
	$(BUILD)/skyprobe --location-test $(BUILD)/synthetic-location
clean:
	rm -rf $(BUILD)
-include $(OBJECTS:.o=.d)
