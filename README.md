# sv-nes

A NES in SystemVerilog, simulated with Verilator. So far it's only the CPU.

The CPU is [sv-6502](https://github.com/calculuswhiz/sv-6502), a git submodule pinned to one of its releases. Its README explains its interrupt, stall and reset behaviour.

## Getting started

Clone it with the CPU:

    git clone --recurse-submodules https://github.com/calculuswhiz/sv-nes.git

If you've already cloned it without, run `git submodule update --init`.

Check the design (needs Verilator):

    make lint

## Updating the CPU

Check out the release you want in the submodule, then commit the change here:

    git -C sv-6502 fetch --tags
    git -C sv-6502 checkout v1.0.0
    git add sv-6502
