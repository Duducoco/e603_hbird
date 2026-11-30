# Repository Guidelines

## Project Structure

- `design/core/` contains the Hummingbird E603 RISC-V core RTL, `design/soc/` contains the evaluation SoC and peripherals, and `design/tech/` contains technology models and wrappers. `design/rtl.vf` lists RTL sources.
- `tb/` contains the simulation testbench and ELF loader. `vsim/` drives simulation, `riscv-tests/isa_origs/` holds ISA test sources, and `nuclei-sdk/` contains E603 firmware examples and build support.
- `fpga/boards/` contains board-specific RTL, Vivado scripts, and constraints. `syn/` contains ASIC synthesis flows. See `doc/` for hardware specifications, `pics/` for documentation images, and `prebuilt/` for FPGA and Linux boot artifacts.

## Build, Test, and Development

- `cd vsim && make install` prepares the testbench and builds the RV64 ISA tests with Nuclei's `riscv64-unknown-elf-gcc`.
- `cd vsim && make compile` compiles the testbench with Synopsys VCS. `cd vsim && make run_test TESTCASE=/absolute/path/to/test.elf DUMPWAVE=0` runs one firmware image without dumping waveforms.
- `cd vsim && make regress` runs the generated ISA suite after installation and collects results in `vsim/run/regress.res`.
- `cd fpga && make bit BOARD_NAME=ddr200t` builds the DDR200T bitstream with Vivado. The default core clock is 50 MHz.

## Coding Style and Naming

Match the surrounding RTL style. Use two-space indentation for module-level RTL where established, align multiline port declarations, and use lowercase snake case for signals. Keep module and file names aligned, as in `e603_subsys_top.v`, and preserve established prefixes and suffixes such as `e603_` and `_n` for active-low signals. Use tabs for Makefile recipes.

## Testing Guidelines

Run a focused self-checking test before the full regression. Follow ISA case names such as `rv64ui-p-lb`. Check the simulator log for `TEST_PASS` or `TEST_FAIL` and record the simulator, board if applicable, and test case used.

## Commits and Pull Requests

The available history uses a short, imperative subject with an area prefix, such as `fpga: make DDR clock exception hierarchy independent`. In pull requests, describe the affected RTL or board, include validation commands and results, and link any relevant issue. Include waveforms or timing reports when they help reviewers verify the change.
