// The smoke configuration also enables a simulation-only TAP observer in this file.
// Keep the same core RTL for VCS coverage and RTL graph synthesis.
`ifdef E603_COVERAGE_SMOKE
    `undef E603_COVERAGE_SMOKE
    `include "e603_core_wrapper.v"
    `define E603_COVERAGE_SMOKE
`else
    `include "e603_core_wrapper.v"
`endif
