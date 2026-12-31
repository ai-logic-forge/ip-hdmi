# Sanity test of hdmi_top_axi with Verilator.
#   make                build and run, 1280x720
#   make MODE=800x600
#   make SEED=3
#   make lint           both modes
SEED ?= 1
MODE ?= 720p
OUT  ?= build/$(MODE)

ifeq ($(MODE),800x600)
DEFINES := -DHDMI_800X600
CDEFINES := -DHDMI_800X600
else ifneq ($(MODE),720p)
$(error MODE is 720p or 800x600)
endif

SRC := ../src
RTL := $(addprefix $(SRC)/,$(shell cat $(SRC)/filelist.f)) $(CURDIR)/OSERDESE2.v
TB  := $(OUT)/tb

.PHONY: all run lint clean
all: run

$(TB): $(RTL) tests.cpp tmds_monitor.h
	@mkdir -p $(OUT)
	verilator --cc --exe --build --build-jobs 4 --assert -O3 -Wno-fatal -Wno-UNUSED $(DEFINES) \
	    -CFLAGS "-O2 -std=c++17 -I$(CURDIR) $(CDEFINES)" $(RTL) $(CURDIR)/tests.cpp \
	    --top-module hdmi_top_axi --Mdir $(OUT) -o tb > $(OUT).log 2>&1 || (cat $(OUT).log; false)

run: $(TB)
	$(TB) +seed=$(SEED)

lint:
	verilator --lint-only --assert -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM $(RTL) --top-module hdmi_top_axi
	verilator --lint-only --assert -Wall -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -DHDMI_800X600 $(RTL) --top-module hdmi_top_axi

clean:
	rm -rf build
