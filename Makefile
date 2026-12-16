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
# tests write their waveforms to vcd_out and their pictures to png_out.
$(shell mkdir -p ./obj_dir ./vcd_out ./png_out)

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

# The generated Odin names the model's libraries by their paths. sed turns
# those into NES_MODEL_DIR (nes.odin), so the window can link another build.
BINDINGS_ODIN = ./tests/odin/nes/bindings.generated.odin

./obj_dir/Vnes.binding.cpp: ./obj_dir/Vnes.h ./obj_dir/generateBindings
	./obj_dir/generateBindings nes ./obj_dir/Vnes.h $@ $(BINDINGS_ODIN) nes
	sed 's|"[./]*obj_dir/|NES_MODEL_DIR + "/|g' $(BINDINGS_ODIN) > $(BINDINGS_ODIN).tmp
	mv $(BINDINGS_ODIN).tmp $(BINDINGS_ODIN)

BINDING_FLAGS = -std=c++23 -fPIC -I$(VERILATOR_INCLUDE) -I./obj_dir

./obj_dir/Vnes.binding.a: ./obj_dir/Vnes.binding.cpp ./obj_dir/Vnes.h
	$(CXX) $(BINDING_FLAGS) -c $< -o $(@:.a=.o)
	ar rcs $@ $(@:.a=.o)

./obj_dir/%.binding.a: $(CPU_REPO)/tests/bindings/%.binding.cpp
	$(CXX) $(BINDING_FLAGS) -c $< -o $(@:.a=.o)
	ar rcs $@ $(@:.a=.o)

# The window's build of the model: the same design without waveform tracing,
# which makes it about 6% faster. Verilator's runtime and the bindings are the
# same for both builds, so only the model's two libraries differ, and those go
# here.
UNTRACED = ./obj_dir/untraced

# Always runs, like verilate
.PHONY: verilate-untraced
verilate-untraced: $(CPU)/cpu_6502.sv
	verilator --cc --build -j 0 --Mdir $(UNTRACED) \
		-CFLAGS -std=c++23 -MAKEFLAGS CXX=$(CXX) $(DESIGN)

$(UNTRACED)/Vnes.h: verilate-untraced
	@:

# The same bindings, built against this model's header
$(UNTRACED)/Vnes.binding.a: ./obj_dir/Vnes.binding.cpp $(UNTRACED)/Vnes.h
	cp ./obj_dir/Vnes.binding.cpp $(UNTRACED)/Vnes.binding.cpp
	$(CXX) $(BINDING_FLAGS) -c $(UNTRACED)/Vnes.binding.cpp -o $(@:.a=.o)
	ar rcs $@ $(@:.a=.o)

# A window to play an NROM cartridge in: `make play ROM=game.nes`
.PHONY: play
play: ./obj_dir/play
	@test -n "$(ROM)" || { echo "Say which cartridge: make play ROM=game.nes"; exit 1; }
	./obj_dir/play "$(ROM)"

# Always runs: Odin doesn't check what changed. It links the untraced model, by
# a path relative to the bindings.
.PHONY: ./obj_dir/play
./obj_dir/play: all $(UNTRACED)/Vnes.binding.a
	odin build ./play -o:speed -define:NES_MODEL_DIR=../../../obj_dir/untraced -out:$@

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

# blargg's tests of the PPU's vblank flag and NMI (ppu_vbl_nmi). Like nestest,
# they're downloaded instead of kept here, and checked against hashes. They go in
# test_roms, which `make clean` leaves alone. Once there, `make test` runs them.
TEST_ROMS_URL = https://raw.githubusercontent.com/christopherpow/nes-test-roms/95d8f621ae55cee0d09b91519a8989ae0e64753b
PPU_VBL_NMI = ./test_roms/ppu_vbl_nmi
$(PPU_VBL_NMI)/readme.txt: SHA = 3f6f7095cc2868b3dae63b0c36ccbaddfe0496aa3585a3f0189674748aa6dd2c
$(PPU_VBL_NMI)/01-vbl_basics.nes: SHA = 06aea5af4edab4e3141c939cd5ac9936f8758203b25dcaf84ae1a09db49e024a
$(PPU_VBL_NMI)/02-vbl_set_time.nes: SHA = dd98856130078844e3aa4bd95a9be8ab501ea84c089f1d8ad49a1b20af4b3a80
$(PPU_VBL_NMI)/03-vbl_clear_time.nes: SHA = 787fdaa4dd6c5b6df5f4308fb6d55b57e2c2f69bd5ecdf8ad5c69735db4fcc72
$(PPU_VBL_NMI)/04-nmi_control.nes: SHA = 84722c75b896c47c8642f83220230fe14f0a31e55e26ecb83c400e6a26d91b32
$(PPU_VBL_NMI)/05-nmi_timing.nes: SHA = 72e515d689d7404ae5779b8c9c4c7b3563a755a94bd44864516f1b03df044482
$(PPU_VBL_NMI)/06-suppression.nes: SHA = 811dd5997bbf48c2e5687ab06845f17ea76b2be472786596c334137582cc72aa
$(PPU_VBL_NMI)/07-nmi_on_timing.nes: SHA = 1ed154363660b5775b112ae63ce9bb4e400ebde2afef4d0ac12fc433efda3702
$(PPU_VBL_NMI)/08-nmi_off_timing.nes: SHA = 1d2a4093091c8e58a7f99d6a3531bbc6346b52cfc59bcb17ca04c1f2376cf2fc
$(PPU_VBL_NMI)/09-even_odd_frames.nes: SHA = 1ac04283021ddd9294cc74ee709c55e20a350dc4815c15a8a93b3654837e858d
$(PPU_VBL_NMI)/10-even_odd_timing.nes: SHA = 7217d2d172ce11ad45c4da40c2f22201cf0eb758bc2cd8dd39d2cf0a7d4ca83e

$(PPU_VBL_NMI)/readme.txt: URL = $(TEST_ROMS_URL)/ppu_vbl_nmi/readme.txt
$(PPU_VBL_NMI)/%.nes: URL = $(TEST_ROMS_URL)/ppu_vbl_nmi/rom_singles/$*.nes
$(PPU_VBL_NMI)/%:
	mkdir -p $(@D)
	curl -fsSL --max-time 60 -o $@.tmp $(URL)
	echo "$(SHA)  $@.tmp" | shasum -a 256 -c -
	mv $@.tmp $@

.PHONY: test-roms
test-roms: $(PPU_VBL_NMI)/readme.txt $(PPU_VBL_NMI)/01-vbl_basics.nes \
	$(PPU_VBL_NMI)/02-vbl_set_time.nes $(PPU_VBL_NMI)/03-vbl_clear_time.nes \
	$(PPU_VBL_NMI)/04-nmi_control.nes $(PPU_VBL_NMI)/05-nmi_timing.nes \
	$(PPU_VBL_NMI)/06-suppression.nes $(PPU_VBL_NMI)/07-nmi_on_timing.nes \
	$(PPU_VBL_NMI)/08-nmi_off_timing.nes $(PPU_VBL_NMI)/09-even_odd_frames.nes \
	$(PPU_VBL_NMI)/10-even_odd_timing.nes

.PHONY: clean
clean:
	rm -rf ./obj_dir ./vcd_out ./png_out
