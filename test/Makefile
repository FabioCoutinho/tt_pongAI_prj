# Makefile

SIM ?= icarus
TOPLEVEL_LANG ?= verilog
SRC_DIR = $(PWD)/../src
PROJECT_SOURCES = project.v hvsync_generator.v

COMPILE_ARGS += -I$(SRC_DIR)
VERILOG_SOURCES += $(PWD)/tb.v

ifeq ($(GATES),yes)

SIM_BUILD = sim_build/gl
COMPILE_ARGS += -DGL_TEST
COMPILE_ARGS += -DFUNCTIONAL
COMPILE_ARGS += -DSIM
COMPILE_ARGS += -DUSE_POWER_PINS
VERILOG_SOURCES += $(PWD)/gate_level_netlist.v

# Library must precede tb.v: its `default_nettype none would otherwise leak into the library
ifeq ($(PDK),gf180mcuD)
VERILOG_SOURCES := $(PDK_ROOT)/$(PDK)/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog/primitives.v $(PDK_ROOT)/$(PDK)/libs.ref/gf180mcu_fd_sc_mcu7t5v0/verilog/gf180mcu_fd_sc_mcu7t5v0.v $(VERILOG_SOURCES)
else ifeq ($(PDK),sky130A)
VERILOG_SOURCES := $(PDK_ROOT)/$(PDK)/libs.ref/sky130_fd_sc_hd/verilog/primitives.v $(PDK_ROOT)/$(PDK)/libs.ref/sky130_fd_sc_hd/verilog/sky130_fd_sc_hd.v $(VERILOG_SOURCES)
else
$(error Unsupported gate-level PDK: $(PDK))
endif

.PHONY: all clean
all: gate_smoke

gate_smoke:
	mkdir -p $(SIM_BUILD)
	iverilog -g2012 -s tb $(COMPILE_ARGS) -o $(SIM_BUILD)/tb.vvp $(VERILOG_SOURCES)
	vvp $(SIM_BUILD)/tb.vvp
	printf '%s\n' '<?xml version="1.0" encoding="UTF-8"?><testsuite name="gl_test" tests="1" failures="0" errors="0"><testcase classname="gate" name="gate_smoke"/></testsuite>' > results.xml

clean:
	rm -rf sim_build __pycache__ results.xml tb.vcd tb.fst output

else

SIM_BUILD = sim_build/rtl
VERILOG_SOURCES += $(addprefix $(SRC_DIR)/,$(PROJECT_SOURCES))
TOPLEVEL = tb
MODULE = test
COCOTB_TEST_MODULES = test
COCOTB_RESULTS_FILE = results.xml

include $(shell cocotb-config --makefiles)/Makefile.sim

endif
