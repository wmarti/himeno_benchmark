CC ?= clang
CFLAGS ?= -O3 -std=c11 -Wall -Wextra
LDFLAGS ?=

BUILD_DIR := build
BASELINE_SRC := src/cpu/himeno_cpu_baseline.c
BASELINE_BIN := $(BUILD_DIR)/himeno_cpu_baseline

.PHONY: baseline smoke clean

baseline: $(BASELINE_BIN)

$(BASELINE_BIN): $(BASELINE_SRC)
	mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(BASELINE_SRC) -o $(BASELINE_BIN) $(LDFLAGS)

smoke: baseline
	HIMENO_TARGET_SECONDS=$${HIMENO_TARGET_SECONDS:-1} ./$(BASELINE_BIN) $${SIZE:-XS}

clean:
	rm -rf $(BUILD_DIR)

