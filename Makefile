CXX ?= g++
AR ?= ar
LIBARCHIVE := build/libarchive-host/lib/libarchive.a
CPPFLAGS += -Iinclude -Ibuild/libarchive-host/include
CXXFLAGS ?= -std=c++20 -O2 -g -Wall -Wextra -Wpedantic
LDLIBS += $(LIBARCHIVE) -lz -pthread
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
$(LIBARCHIVE): tools/build-libarchive.sh
	tools/build-libarchive.sh host
$(BUILD)/src/data/archive_import.o: $(LIBARCHIVE)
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
	$(BUILD)/skyprobe --oblivion-location-test $(BUILD)/synthetic-oblivion-location
	python3 tools/test_full_game_zip.py
	python3 tools/test_full_oblivion_zip.py
	python3 tools/test_full_oblivion_rar.py
	python3 tools/test_compressed_rar5.py
	python3 tools/test_partial_oblivion_preview.py
clean:
	rm -rf $(BUILD)
-include $(OBJECTS:.o=.d)
