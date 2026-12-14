# The CPU, a git submodule
CPU = ./sv-6502/verilog

# Verilator must read a package before anything that imports it, and cpu_pkg
# before the other packages, which use its types.
PACKAGES = $(CPU)/pkg/cpu_pkg.sv \
	$(filter-out $(CPU)/pkg/cpu_pkg.sv,$(sort $(wildcard $(CPU)/pkg/*.sv)))

# Checks the whole design, the CPU included, without building a simulation
.PHONY: lint
lint: $(CPU)/cpu_6502.sv
	verilator --lint-only -Wall --top-module nes -I./verilog -I$(CPU) \
		$(PACKAGES) ./verilog/nes.sv

$(CPU)/cpu_6502.sv:
	@echo "The CPU is missing. Run: git submodule update --init"
	@exit 1
