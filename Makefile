CC ?= clang
CFLAGS ?= -O3 -std=c11 -Wall -Wextra
LDFLAGS ?=

BUILD_DIR := build
BASELINE_SRC := src/cpu/himeno_cpu_baseline.c src/shared/himeno_problem.c
BASELINE_BIN := $(BUILD_DIR)/himeno_cpu_baseline

.PHONY: baseline smoke progress clean

baseline: $(BASELINE_BIN)

$(BASELINE_BIN): $(BASELINE_SRC)
	mkdir -p $(BUILD_DIR)
	$(CC) $(CFLAGS) $(BASELINE_SRC) -o $(BASELINE_BIN) $(LDFLAGS)

smoke: baseline
	HIMENO_TARGET_SECONDS=$${HIMENO_TARGET_SECONDS:-1} ./$(BASELINE_BIN) $${SIZE:-XS}

progress:
	python3 tools/himeno_lab.py refresh-progress

clean:
	rm -rf $(BUILD_DIR)
