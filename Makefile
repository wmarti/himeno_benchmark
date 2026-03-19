CC ?= clang
CXX ?= clang++
CFLAGS ?= -O3 -std=c11 -Wall -Wextra
CXXFLAGS ?= -O3 -std=c++17 -Wall -Wextra -fobjc-arc
LDFLAGS ?=
FRAMEWORKS := -framework Foundation -framework Metal

BUILD_DIR := build
BASELINE_SRC := src/cpu/himeno_cpu_baseline.c
BASELINE_BIN := $(BUILD_DIR)/himeno_cpu_baseline
METAL_SRC := src/metal/himeno_metal.mm
METAL_KERNEL := src/metal/himeno_kernels.metal
METAL_AIR := $(BUILD_DIR)/himeno_kernels.air
METAL_LIB := $(BUILD_DIR)/himeno_kernels.metallib
METAL_BIN := $(BUILD_DIR)/himeno_metal
METAL_TOOLCHAIN := xcrun --sdk macosx

.PHONY: baseline smoke metal smoke-metal progress clean

baseline: $(BASELINE_BIN)
metal: $(METAL_BIN)

$(BASELINE_BIN): $(BASELINE_SRC)
	mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(BASELINE_SRC) -o $(BASELINE_BIN) $(LDFLAGS)

$(METAL_AIR): $(METAL_KERNEL)
	mkdir -p $(BUILD_DIR)
	$(METAL_TOOLCHAIN) metal -c $(METAL_KERNEL) -o $(METAL_AIR)

$(METAL_LIB): $(METAL_AIR)
	$(METAL_TOOLCHAIN) metallib $(METAL_AIR) -o $(METAL_LIB)

$(METAL_BIN): $(METAL_SRC) $(METAL_LIB)
	mkdir -p $(BUILD_DIR)
	$(CXX) $(CXXFLAGS) $(METAL_SRC) -o $(METAL_BIN) $(FRAMEWORKS) $(LDFLAGS)

smoke: baseline
	HIMENO_TARGET_SECONDS=$${HIMENO_TARGET_SECONDS:-1} ./$(BASELINE_BIN) $${SIZE:-XS}

smoke-metal: metal
	HIMENO_TARGET_SECONDS=$${HIMENO_TARGET_SECONDS:-1} ./$(METAL_BIN) $${SIZE:-XS}

progress:
	python3 tools/himeno_lab.py refresh-progress

clean:
	rm -rf $(BUILD_DIR)
