# REI River

**A small RISC-V research core with instruction-by-instruction evidence.** River v0.1 is an original, single-issue, multicycle, in-order SystemVerilog implementation of an RV32I integer subset. It is a baseline for experiments on how memory latency and pipeline changes affect retirement, not a Linux-capable processor.

```text
          +-------------------- REI River --------------------+
  PC ---> Fetch ---> Decode / Execute ---> Data memory (opt.) |
   ^                      |                          |         |
   |                      +--------> Commit <--------+         |
   |                                    |                      |
   +------------------------------------+-------> retire trace |
          +----------------- unified bus ----------------------+
```

## Run the evidence

```sh
# Requires Python 3, make, Icarus Verilog; Yosys only for the second command.
make test
make synth
```

| Gate | Result for v0.1 |
| --- | --- |
| RTL simulation | 25 programs × two memory response schedules = 50 passing runs |
| Observed and checked | 2,546 retirement events, 6 accepted stores, 2,648 blocked bus cycles |
| Generic synthesis | Yosys 0.52, noABC: 7,468 generic cells, zero problems in final structural check |
| Not run | Official RISC-V architectural certification, FPGA place-and-route, timing/power, Linux, CoreMark |

The retirement checker compares PC, raw instruction, write enable, destination and result against directed or Python-generated expectations. It also checks store addresses, write lanes and values, plus the halt reason. The RTL testbench rejects a changed bus request under backpressure. A generic cell is not a gate equivalent, technology-mapped area, or FPGA LUT.

## Design contract

- Full 32-bit addresses, aligned instruction fetch, separate fetch/execute/data-access states, and no overlapping instructions. The register file has 32 entries; x0 reads as zero and ignores writes.
- Integer register/immediate ALU, LUI/AUIPC, JAL/JALR, six branch conditions, byte/halfword/word loads and stores, and an in-order FENCE. ECALL and EBREAK halt the standalone core. Unsupported encodings halt; FENCE.I, extensions, CSRs and interrupts are not implemented.
- One unified synchronous handshake: valid/ready completes on a rising edge. Read and write addresses are word-aligned on the port. A nonzero write mask enables little-endian byte lanes; a zero mask means read. Data and address are held until completion. No bus-error input; external memory mapping is the platform's responsibility.
- Misaligned instruction targets and misaligned halfword/word data accesses halt without the faulting instruction retiring. Halt causes: 1 instruction alignment, 2 unsupported encoding, 3 EBREAK, 4 load alignment, 5 store alignment, 6 ECALL. This is a debug interface, not a RISC-V privileged trap implementation.
- retire_valid pulses once per retired instruction. Stores retire only once accepted by memory. Unsupported instructions and stops do not appear as retired instructions.

See [validation and roadmap](docs/validation.md). Inspired by Munetomo Maruyama’s [mmRISC-3](https://github.com/munetomo-maruyama/mmRISC-3) as a public hardware-evidence project. River is independently written from the [RISC-V specification](https://docs.riscv.org/reference/isa/unpriv/rv32), not a fork or a performance comparison. No upstream RTL or benchmarks are included.

## Contribute an edge case

A useful first issue contains a minimal instruction sequence, an expected retirement or store trace, and the observed trace. Useful gaps: broader randomized load/store stress, a second simulator, and Spike differential tests against a matched execution environment.
