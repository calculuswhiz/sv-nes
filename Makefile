# The CPU, a git submodule
CPU_REPO = ./sv-6502
CPU = $(CPU_REPO)/verilog

# Verilator must read a package before anything that imports it, and cpu_pkg
# before the other packages, which use its types.
PACKAGES = $(CPU)/pkg/cpu_pkg.sv \
	$(filter-out $(CPU)/pkg/cpu_pkg.sv,$(sort $(wildcard $(CPU)/pkg/*.sv)))
DESIGN = -Wall --top-module nes -I./verilog -I$(CPU) $(PACKAGES) ./verilog/nes.sv

# IMPORTANT: If on mac, make sure you are using llvm's clang.
CXX := clang++

# Where this machine's Verilator keeps its headers
VERILATOR_INCLUDE := $(shell verilator --getenv VERILATOR_ROOT)/include

# Git doesn't track empty folders. obj_dir is for everything built here, and the
# tests write their waveforms to vcd_out.
$(shell mkdir -p ./obj_dir ./vcd_out)

# The simulation, and what the Odin tests need to use it
.PHONY: all
all: ./obj_dir/Vnes.binding.a ./obj_dir/VerilatedVcdC.binding.a \
	./obj_dir/VerilatedContext.binding.a ./obj_dir/VerilatorStatic.binding.a

# Checks the whole design, the CPU included, without building a simulation
.PHONY: lint
lint: $(CPU)/cpu_6502.sv
	verilator --lint-only $(DESIGN)

$(CPU)/cpu_6502.sv:
	@echo "The CPU is missing. Run: git submodule update --init"
	@exit 1

# Always runs: Verilator checks for itself whether anything changed. Makes
# libVnes.a (the design) and libverilated.a (Verilator's runtime).
.PHONY: verilate
verilate: $(CPU)/cpu_6502.sv
	verilator --cc --build -j 0 --trace --trace-structs \
		-CFLAGS -std=c++23 -MAKEFLAGS CXX=$(CXX) $(DESIGN)

# Verilating writes the header. This recipe does nothing, but make only looks at
# the header again if there is one.
./obj_dir/Vnes.h: verilate
	@:

# The C and Odin bindings come from the CPU's generator
./obj_dir/generateBindings: $(CPU_REPO)/scripts/generateBindings.odin
	odin build $< -file -out:$@

./obj_dir/Vnes.binding.cpp: ./obj_dir/Vnes.h ./obj_dir/generateBindings
	./obj_dir/generateBindings nes ./obj_dir/Vnes.h $@ \
		./tests/odin/nes/bindings.generated.odin nes

BINDING_FLAGS = -std=c++23 -fPIC -I$(VERILATOR_INCLUDE) -I./obj_dir

./obj_dir/Vnes.binding.a: ./obj_dir/Vnes.binding.cpp ./obj_dir/Vnes.h
	$(CXX) $(BINDING_FLAGS) -c $< -o $(@:.a=.o)
	ar rcs $@ $(@:.a=.o)

./obj_dir/%.binding.a: $(CPU_REPO)/tests/bindings/%.binding.cpp
	$(CXX) $(BINDING_FLAGS) -c $< -o $(@:.a=.o)
	ar rcs $@ $(@:.a=.o)

.PHONY: test
test: all
	odin test ./tests/odin/nes

# nestest, a 6502 test ROM by Kevin Horton, and the log of a good run. They
# aren't ours, so the CPU's Makefile downloads them and checks their hashes.
# Once downloaded, `make test` runs nestest too.
.PHONY: nestest
nestest: all
	$(MAKE) -C $(CPU_REPO) ./obj_dir/nestest.nes ./obj_dir/nestest.log
	odin test ./tests/odin/nes -define:ODIN_TEST_NAMES=nes.nestest

.PHONY: clean
clean:
	rm -rf ./obj_dir ./vcd_out
