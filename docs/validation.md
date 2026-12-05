# v0.1 validation and roadmap

## Reproduction record

- Icarus Verilog 12.0, Python 3.12, Yosys 0.52, Debian 13 x86-64.
- Four fixed seeds (103, 719, 1725, 4117) generate 300 integer ALU instructions each. Every generated instruction is tested in both memory schedules. The testbench uses 4 KiB of little-endian word RAM.
- Directed programs cover all branch conditions, taken and untaken paths, a backward loop, jumps and link values, upper immediates, signed/unsigned extension, subword stores, x0, alignment, unsupported encodings, and halt reasons.
- Memory responds immediately or on one cycle out of four. Every blocked transaction is checked for address, strobe and write-data stability until the accepting edge. Registers/PC are compared at retirement, not at a fixed cycle.
- Synthesis is generic, no ABC and no target library. The cell count depends on synthesis version, scripts and options and is provided only as a reproducibility check.
- This is not an exhaustive ISA verification result. The Python checker is original test code, not Spike, not a hardware oracle and not a formal proof. No GDS, board clock rate or benchmark is included.

## Proposed milestones

1. Grow the reference coverage: independent Spike comparison at retirement and RISC-V architectural tests; exercise back-to-back byte lanes and randomized memory traffic.
2. Make latency measurable: build a bare-metal ROM/RAM harness with cycle and retirement counters. Compare immediate and stalled RAM for the same workload; identify fetch vs data stalls.
3. Put it on a board: adapt RAM to the FPGA block memory, add UART, pin/clock constraints and record post-route slack plus a serial boot transcript.
4. Add a pipelined front end, scoreboard, then a two-wide experiment only after the single-issue architectural trace remains stable. RV64, privilege and Linux would be separate milestones, not configuration flags.

## What success looks like

A new implementation must reproduce the same retirement and memory-side-effect order for the same program, even when timing changes. New paths require their own tests; cell counts and throughput comparisons require pinned tools and matching workloads.
