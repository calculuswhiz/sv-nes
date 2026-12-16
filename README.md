# sv-nes

A NES in SystemVerilog, simulated with Verilator. So far it has the CPU, its RAM and NROM cartridges, but no graphics, sound or controllers.

The CPU is [sv-6502](https://github.com/calculuswhiz/sv-6502), a git submodule pinned to one of its releases. Its README explains its interrupt, stall and reset behaviour.

## Getting started

Clone it with the CPU:

    git clone --recurse-submodules https://github.com/calculuswhiz/sv-nes.git

If you've already cloned it without, run `git submodule update --init`.

It needs the same tools as the CPU, except xa: Verilator, LLVM's `clang++` and Odin. The [CPU's README](https://github.com/calculuswhiz/sv-6502#requirements) says how to install them.

Check the design (only needs Verilator):

    make lint

Build the simulation and run the tests, which write waveforms to `vcd_out`:

    make test

Run [nestest](https://www.nesdev.org/wiki/Emulator_tests) on the whole NES and compare it with the log of a good run. This downloads the ROM and the log into the CPU's `obj_dir` the first time, and `make test` includes it from then on:

    make nestest

## Clocks

`clk` runs once per PPU dot, and `verilog/cpu_clock.sv` divides it by 3 for the CPU. The CPU's bus does one access per CPU cycle, on the `clk` edge marked by `bus_access`. Anything a read or write changes should change on that edge: the CPU gets what was there just before it.

## Structure

- `verilog/nes.sv` is the whole NES, and holds the CPU's memory map.
- `tests/odin/nes` has the tests, and `nes.odin` there loads programs and runs the clock.
- `tests/odin/LibVerilator` is copied from the CPU's tests, because it has to link with this repo's `obj_dir`.

## Updating the CPU

Check out the release you want in the submodule, then commit the change here:

    git -C sv-6502 fetch --tags
    git -C sv-6502 checkout v1.0.0
    git add sv-6502
