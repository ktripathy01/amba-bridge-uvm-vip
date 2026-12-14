# Makefile for amba-bridge-uvm-vip. Recipe lines start with a TAB character.
# Usage examples:
#   make sim TOP=tb_apb_unit TEST=apb_smoke_test
#   make sim TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=7 WAVES=1
#   make compile TOP=tb_ahb_bridge COV=1
#   make sim TOP=tb_axi4l_bridge TEST=bridge_smoke_test DEFINES=+define+BUG_APB_PENABLE_EARLY
#   make waves TOP=tb_axi4l_bridge TEST=bridge_rand_test SEED=7
#   make sim TOP=counter_tb TEST=none FLIST=sandbox/01_sv/counter.f UVM=0

TOP      ?= tb_apb_unit
TEST     ?= apb_smoke_test
SEED     ?= 1
COV      ?= 0
WAVES    ?= 0
DEFINES  ?=
PLUSARGS ?=
VERB     ?= UVM_MEDIUM
FLIST    ?= flist/$(TOP).f
UVM      ?= 1
UVM_HOME ?= $(CURDIR)/uvm/uvm-core

LZ4_PREFIX := $(shell brew --prefix lz4)

# The build key names the build directory after everything that changes the binary:
# the top, the extra defines and the coverage switch. "+define+A +define+B" becomes "A_B".
EMPTY :=
SPACE := $(EMPTY) $(EMPTY)
DEFINE_TAG := $(subst $(SPACE),_,$(strip $(subst +define+,,$(DEFINES))))
# KEY= (used only by scripts/regress.py) overrides the computed key; by hand you never set it.
KEY        ?=
BUILD_KEY  := $(if $(KEY),$(KEY),$(TOP)$(if $(DEFINE_TAG),_$(DEFINE_TAG),)$(if $(filter 1,$(COV)),_cov,))
BUILD_DIR  := sim/build/$(BUILD_KEY)
RUN_DIR    := sim/runs/$(TOP)/$(TEST)/seed_$(SEED)
BIN        := $(BUILD_DIR)/V$(TOP)

# The UVM library is compiled into every project top. UVM=0 leaves it out for
# plain SystemVerilog sandbox tops (counter_tb, cg_probe, apb_mem_tb), which
# saves the minutes the library takes to compile.
ifeq ($(UVM),1)
UVM_ARGS := +define+UVM_NO_DPI +incdir+$(UVM_HOME)/src \
            verilator/uvm_waivers.vlt $(UVM_HOME)/src/uvm_pkg.sv
else
UVM_ARGS :=
endif

# docs/architecture.md section 13 rule 8
VFLAGS := --binary -j 0 --timescale 1ns/1ps -Wno-fatal --trace-fst \
          $(DEFINES) $(UVM_ARGS) \
          -f $(FLIST) --top-module $(TOP) --Mdir $(BUILD_DIR) \
          -CFLAGS -I$(LZ4_PREFIX)/include -LDFLAGS -L$(LZ4_PREFIX)/lib
ifeq ($(COV),1)
VFLAGS += --coverage-user
endif

# docs/architecture.md section 13 rule 9. The run recipe works inside RUN_DIR,
# so coverage.dat and waves.fst land there.
RUN_ARGS := +UVM_TESTNAME=$(TEST) +verilator+seed+$(SEED) +UVM_VERBOSITY=$(VERB) $(PLUSARGS)
ifeq ($(COV),1)
RUN_ARGS += +verilator+coverage+file+coverage.dat
endif
ifeq ($(WAVES),1)
RUN_ARGS += +WAVES
endif

.PHONY: compile run sim waves clean vars

compile:
	mkdir -p $(BUILD_DIR)
	verilator $(VFLAGS)

run:
	mkdir -p $(RUN_DIR)
	cd $(RUN_DIR) && $(CURDIR)/$(BIN) $(RUN_ARGS) 2>&1 | tee sim.log

sim: compile run

waves:
	surfer $(RUN_DIR)/waves.fst

clean:
	rm -rf sim/build sim/runs

vars:
	@echo "BUILD_KEY = $(BUILD_KEY)"
	@echo "BUILD_DIR = $(BUILD_DIR)"
	@echo "RUN_DIR   = $(RUN_DIR)"
	@echo "UVM_HOME  = $(UVM_HOME)"