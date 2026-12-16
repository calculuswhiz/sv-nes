# sv-nes

A NES in SystemVerilog, simulated with Verilator. So far it has the CPU, its RAM, NROM cartridges, and the PPU, which draws the background but not sprites yet. There's no sound or controllers.

The CPU is [sv-6502](https://github.com/calculuswhiz/sv-6502), a git submodule pinned to one of its releases. Its README explains its interrupt, stall and reset behaviour.

## Getting started

Clone it with the CPU:

    git clone --recurse-submodules https://github.com/calculuswhiz/sv-nes.git

If you've already cloned it without, run `git submodule update --init`.

It needs the same tools as the CPU, except xa: Verilator, LLVM's `clang++` and Odin. The [CPU's README](https://github.com/calculuswhiz/sv-6502#requirements) says how to install them.

Check the design (only needs Verilator):

    make lint

Build the simulation and run the tests, which write waveforms to `vcd_out` and pictures of the screen to `png_out`:

    make test

Run [nestest](https://www.nesdev.org/wiki/Emulator_tests) on the whole NES and compare it with the log of a good run, PPU position included. This downloads the ROM and the log into the CPU's `obj_dir` the first time, and `make test` includes it from then on:

    make nestest

Download blargg's tests of the PPU's vblank flag and NMI (`ppu_vbl_nmi`) into `test_roms`, which `make test` then runs too. Their `readme.txt` there says what each checks:

    make test-roms

## Clocks

`clk` runs once per PPU dot, and `verilog/cpu_clock.sv` divides it by 3 for the CPU. The CPU's bus does one access per CPU cycle, on the `clk` edge marked by `bus_access`. Anything a read or write changes should change on that edge: the CPU gets what was there just before it.

Reset starts the PPU's frame and a CPU cycle together, and holds the CPU 4 cycles longer than the PPU, so that its reset takes the 6502's 7 cycles. The CPU and PPU then line up as in nestest's log. The NES's reset doesn't restart the PPU's frame, but this way every run is the same.

The PPU's timing passes all of blargg's `ppu_vbl_nmi` tests, to the PPU clock. Not done yet:

- The PPU ignores writes to some registers for about a frame after reset. Here it doesn't.
- Bits of the PPU's registers that nothing drives read back what was last on its bus. On the NES that fades after a while. Here it doesn't.
- Reading or writing `$2007` while the PPU draws moves its address as on the NES, but writes are lost, and reads get whatever is on the PPU's bus.
- The colour emphasis bits of `$2001` aren't drawn.

## Pictures

The PPU puts out a colour number (0-63) per dot, and the tests' PNGs turn those into RGB with a palette worked out from the NES's video signal. `png_out/palette.png` shows all 64. It's close to the NES's colours, but not exact, as no two TVs agree anyway.

## Structure

- `verilog/nes.sv` is the whole NES, and holds the CPU's memory map.
- `verilog/ppu.sv` is the PPU. The nametables' RAM is in `nes.sv`, and the cartridge (`nrom.sv`) chooses how they're mirrored.
- `verilog/nrom.sv` also has 8K of RAM at $6000, as emulators give every iNES cartridge. Test ROMs write their results there.
- `tests/odin/nes` has the tests. `nes.odin` there loads cartridges, runs the clock and keeps the picture, `program.odin` writes small test programs, and `png.odin` writes pictures. `background_tests.odin` checks the PPU's background against its own renderer, pixel by pixel.
- `tests/odin/LibVerilator` is copied from the CPU's tests, because it has to link with this repo's `obj_dir`.

## Updating the CPU

Check out the release you want in the submodule, then commit the change here:

    git -C sv-6502 fetch --tags
    git -C sv-6502 checkout v1.0.0
    git add sv-6502
