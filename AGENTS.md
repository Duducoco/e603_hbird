# Hummingbird E603 Submodule Guidelines

## Project Structure

- `design/core/` contains the E603 RISC-V core RTL, `design/soc/` contains the evaluation SoC and peripherals, and `design/tech/` contains technology models and wrappers (`design/rtl.vf` lists RTL sources).
- `tb/` contains `tb_top.v` and the DPI-C ELF loader (`elf_ini_mem.c`).
- `tools/nuclei-gcc-2024.06/` holds the local Nuclei RISC-V GCC toolchain (gitignored).
- `vsim/vcs_coverage/index.py` adapts the workspace VCS point-table/bitmap codec (`openc910/smart_run/vcs_coverage/`) for E603's sparse Line indices and excluded Toggle signals.

## Workspace Integration (`PreCov-Lab`)

- Unified VCS compilation (1 MiB SRAM patch, waveform stripping, optional retirement monitor) and coverage collection live in workspace `../dv/vcs/e603/run.sh`. See `vsim/vcs_coverage/README.md` for E603 VDB projection details.

## Coding Style

- Match surrounding Verilog style: two-space module indentation, aligned port lists, `snake_case` signals, `e603_` module prefixes, and `_n` suffixes for active-low signals.
