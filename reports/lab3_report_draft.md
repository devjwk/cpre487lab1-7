# CprE 487/587 – Lab 3 Final Report (Team 06 – Jongwoo Kim)

---

## 3.3 Fixed-Point MAC: No-Overflow / No-Saturation Proof

The weights and activations are signed 8-bit integers, ranging from −128 to 127. The largest product is $(-128) \times (-128) = 16{,}384$, which also bounds the absolute value of any product. In our model, the first Dense layer (`dense`) has the largest accumulation count, with 2,048 products per output. Starting from zero, the worst-case accumulation magnitude is:

$$2{,}048 \times 128^2 = 2^{11} \times 2^{14} = 2^{25} = 33{,}554{,}432$$

This is well within the signed 32-bit range:

$$-2^{31} < -2^{25} \le S \le 2^{25} < 2^{31} - 1$$

Therefore, the Dense layer does not overflow when the accumulator starts from zero. All other layers accumulate fewer products, so they also remain within the signed 32-bit range and do not require saturation.

In addition, if the bias is used as the initial accumulator value and represented as a signed 16-bit integer, its range is $-2^{15} \le \text{Bias} \le 2^{15} - 1$. Including this bias, the accumulated result is bounded by:

$$-2^{15} - 2{,}048 \times 128^2 \le S \le (2^{15} - 1) + 2{,}048 \times 128^2$$
$$-2^{31} < -33{,}587{,}200 \le S \le 33{,}587{,}199 < 2^{31} - 1$$

Thus, even with a signed 16-bit bias, neither the Dense layer nor any other layer requires overflow handling or saturation.

---

## 3.3.1 State Machine MAC (`staged_mac`)

### a. Module Functionality, Accumulator State Control, and Non-Zero Initial Value
The MAC module takes a signed 8-bit weight and a signed 8-bit activation, multiplies them, and adds each product to a 32-bit accumulator. For the selected `conv2d` layer, it accumulates 75 products ($5 \times 5 \times 3$) to produce one output value.

The accumulator is cleared to zero on active-low synchronous reset (`ARESETN = 0`). When an input handshake occurs (`SD_AXIS_TVALID = 1` and `SD_AXIS_TREADY = 1`), it accumulates the product; when no transfer occurs, it holds its value. When `SD_AXIS_TLAST = 1` is transferred, it adds the final product, transitions to `SEND_RESULT`, and holds `MO_AXIS_TDATA` and `MO_AXIS_TVALID = 1` until `MO_AXIS_TREADY = 1`. Once the output is accepted, the accumulator resets to zero for the next calculation.

A **non-zero initial value** is needed to load the convolution/dense layer **bias** before accumulating products. When `SD_AXIS_TUSER = 1` is transferred, the MAC skips multiplication, sign-extends the full 16-bit `SD_AXIS_TDATA` input to 32 bits, and loads it directly into the accumulator.

### b. Example Inputs and Expected Outputs

| Case | Input Sequence — `SD_AXIS_TDATA` (hex) | Function Tested | Expected Calculation | Expected `MO_AXIS_TDATA` |
| :---: | :--- | :--- | :--- | :---: |
| 1 | `0x0101` (`TLAST = 1`) | Single multiplication | $1 \times 1 = 1$ | `0x00000001` |
| 2 | `0x0102`, `0x0203`, `0x0301` (`TLAST = 1` on last) | Accumulation of multiple products | $(1\times2) + (2\times3) + (3\times1) = 11$ | `0x0000000B` |
| 3 | `0x0007` (`TUSER = 1`), then `0x0203` (`TLAST = 1`) | Bias initialization + MAC | $7 + (2 \times 3) = 13$ | `0x0000000D` |
| 4 | `0xFE03` (`TLAST = 1`) | Signed multiplication & sign extension | $(-2) \times 3 = -6$ | `0xFFFFFFFA` |
| 5 | `0x7F7F` (`TLAST = 1`); `0x8080` (`TLAST = 1`) | Signed 8-bit input limits | $127\times127 = 16129$; $(-128)\times(-128) = 16384$ | `0x00003F01`; `0x00004000` |
| 6 | `0x0203` (`TLAST = 1`); `0x0304` (`TLAST = 1`) | Accumulator clearing between sequences | $2\times3 = 6$, then $3\times4 = 12$ | `0x00000006`, `0x0000000C` |
| 7 | `0x0005` (`TUSER = 1`), then 75× `0x0203` (`TLAST = 1` on last) | Bias init + 75 MACs for one `conv2d` output | $5 + 75 \times (2 \times 3) = 455$ | `0x000001C7` |

### c. Module Interface
*(Insert Figure 1: Interface of the State Machine MAC Module)*

### d. Schematic Diagram
*(Insert Figure 2: Schematic of the State Machine MAC Module)*

### e. Required Bit-Widths for Selected Layer (`conv2d`: $5 \times 5 \times 3 = 75$ MACs)
- Input packed width: $8 + 8 = 16\text{ bits}$; Product width: $8 + 8 = 16\text{ bits}$.
- Minimum accumulator width: $8 + 8 + \lceil \log_2(75) \rceil = 23\text{ bits}$.
- With 16-bit signed bias: $[-1{,}251{,}968,\; +1{,}261{,}567] \subset [-2^{31},\; 2^{31}-1]$, so a 32-bit accumulator and output safely fit without overflow.

| Signal or Component | Bit Width | Reason |
| :--- | :---: | :--- |
| Weight / Activation | 8 each | Specified signed input precision |
| `SD_AXIS_TDATA` / Initial bias / Product | 16 | Two packed 8-bit operands / 16-bit bias / 8×8 product |
| Extended product, bias, Adder, MUX, Accumulator, `MO_AXIS_TDATA` | 32 | Sign-extended to match accumulator & template output |
| `SD_AXIS_TID`, ID reg, `MO_AXIS_TID` | 8 each | Defined by template |
| MUX select (`sel`) | 2 | $\lceil \log_2(3) \rceil = 2$ bits (clear, bias, sum) |
| `acc_en`, `id_en`, `TVALID`, `TREADY`, `TLAST`, `TUSER`, `ACLK`, `ARESETN` | 1 each | Control / handshake / clock & reset |
| FSM state | Min 1 | $\lceil \log_2(2) \rceil = 1$ bit (`WAIT_FOR_VALUES`, `SEND_RESULT`) |

### f. Test Sufficiency Justification
The VHDL testbench verifies arithmetic accuracy and AXI-Stream protocol control across 18 test cases: signed min/max bounds (`-128`, `127`), bias loading (`TUSER = 1`), full 75-MAC `conv2d` accumulation, input idle gaps (`TVALID = 0`), downstream stalls (`MO_AXIS_TREADY = 0`), synchronous reset, and back-to-back sequences confirming accumulator clearing. All 18 tests passed.

### g. Synthesis Results, Throughput, and Multi-PE Scaling
- **Utilization**: **119 LUTs**, **41 Flip-Flops**, **0 DSPs**, **0 BRAMs**.
- **Estimated $F_{\max}$**: **257.14 MHz** (Critical path: `acc_reg[1]` through adder to `acc_reg[31]`, **3.753 ns**).
- **Single-Layer Throughput (`conv2d`: $60 \times 60 \times 32$ outputs, 75 MACs/output)**:
  - Total MACs $= 60 \times 60 \times 32 \times 75 = 8{,}640{,}000$
  - Cycles per output $= 75 + 1\text{ (bias)} + 1\text{ (output/clear)} = 77 \Rightarrow$ Total cycles $= 8{,}870{,}400$
  - Time per layer $= 8{,}870{,}400 / 257.14\text{ MHz} \approx \mathbf{34.50\text{ ms}}$ (**28.99 layers/sec**).
- **Multi-PE Scaling**: With $P$ PEs computing independent outputs in parallel, ideal throughput scales linearly ($P\times$). This is reasonable under the zero-memory-overhead assumption, but in real hardware off-chip DDR/FIFO bandwidth and data distribution overhead limit scaling.

---

## 3.4 Manual Pipelining (`piped_mac`)

### a. Pipeline Register Placement, Approach, and Maximum Stages
*(Insert Figure 3: Pipelined MAC Schematic)*

Pipeline registers are inserted at the input and immediately after the multiplier/bias MUX, creating **3 stages**: (1) Input registration, (2) Multiply / bias selection, and (3) 32-bit Accumulation & output capture. Sideband control signals (`valid`, `user`, `last`, `tid`) advance alongside data in lockstep. Three stages represent the natural maximum while keeping multiplication and accumulation as single-cycle atomic operations; splitting accumulation further introduces loop-carried feedback hazards.

### b. Test Sufficiency Justification
The Vivado VHDL testbench verified all arithmetic cases (positive/negative, bias loading, 75-MAC `conv2d` outputs) alongside pipeline-specific protocol edge cases: back-to-back streams without bubbles, `TVALID = 0` gaps, and `MO_AXIS_TREADY = 0` stalls confirming the global `stall` signal freezes all pipeline stages without dropping or corrupting data. All tests passed.

### c. Maximum Frequency and Layer Throughput
- **Estimated $F_{\max}$**: $1000 / (5 - (-1.567)) \approx \mathbf{152.28\text{ MHz}}$ (standalone synthesis with 5 ns clock constraint).
- **Single-Layer Throughput (`conv2d`)**: 75 MACs + 1 bias = 76 cycles/output (no separate idle output cycle needed in steady state) $\Rightarrow 60 \times 60 \times 32 \times 76 = 8{,}755{,}200\text{ cycles} \Rightarrow \mathbf{17.4\text{ layers/sec}}$ ($\approx 57.50\text{ ms/layer}$).

### d. Pipeline Hazards and Conditions Requiring Attention in Our DNN Layer
In a pipelined MAC of depth $D$ stages (here $D = 3$), two primary hazards can arise:

1. **Read-After-Write (RAW) Data Hazard on the Accumulator Register**:
   - Accumulation computes $\text{ACC}[t] = \text{ACC}[t-1] + P[t]$, which is a loop-carried dependency of distance 1 cycle.
   - Because Stage 3 performs the 32-bit addition and registers `ACC` within **1 clock cycle**, our 3-stage design resolves the RAW hazard with zero bubbles (II = 1).
   - **When it requires attention**: If the accumulator adder itself were split into $K \ge 2$ pipeline stages to push clock frequency higher, a new partial product arriving every cycle would read a stale `ACC` value $K - 1$ cycles before the prior sum finishes. For our `conv2d` layer ($N = 75$ MACs per output), avoiding this hazard would require either (a) stalling $K - 1$ cycles between inputs (reducing throughput by $K\times$), or (b) **interleaving $K$ independent output channels** in time (possible since `conv2d` has $M = 32 \ge K$ output channels) and reducing $K$ partial sums at the end.
2. **Structural / Back-Pressure Control Hazard at Output Capture (`TLAST` + `MO_AXIS_TREADY = 0`)**:
   - When `s2_last = 1` finishes an output while a previous output is still waiting in `mo_data` (`mo_valid = 1` and `MO_AXIS_TREADY = 0`), overwriting `mo_data` would corrupt data.
   - Our design prevents this via a global `stall = mo_valid AND NOT MO_AXIS_TREADY` signal that deasserts `SD_AXIS_TREADY` and freezes all stage registers simultaneously.
   - **Condition in our DNN**: Back-pressure becomes critical if the accumulation length $N$ is very small (e.g., $N \le 2$) so `TLAST` arrives faster than the downstream AXI-FIFO/consumer drains `mo_data`. In our `conv2d` layer, $N = 75 \gg 1$, so outputs are emitted only once every 76 cycles, making downstream stalls rare unless the ARM CPU stops polling the RX FIFO.

---

## 5. ZedBoard System Integration & Verification (`software_testing/src/main.cpp`)

### 5.4 & 5.7 C++ AXI-FIFO Interface, Testing Strategy, and Design Status Table

I implemented the AXI-Stream FIFO driver in `lab3/software_testing/src/main.cpp` using `Xil_Out32` / `Xil_In32` (`XLLF_TDFD_OFFSET`, `XLLF_TLF_OFFSET`, `XLLF_RDFO_OFFSET`, `XLLF_RLF_OFFSET`, `XLLF_RDFD_OFFSET`), packing each `(int8 weight, int8 activation)` pair into the lower 16 bits of a 32-bit FIFO word (`pack(w, a)`) and timing each hardware MAC call with `XTime_GetTime()`.

**Testing Strategy & Comprehensiveness**:
Every hardware test vector (`mac_hw`) is checked automatically against an identical software reference (`mac_sw`) with PASS/FAIL verification and microsecond latency profiling (`XTime`):
- **`T1`**: Single multiplication ($1 \times 1 = 1$) — verifies basic AXI-FIFO TX/RX handshake and `TLAST`.
- **`T2`**: Multi-element accumulation ($(1\times2)+(2\times3)+(3\times1)=11$) — verifies accumulator persistence across beats.
- **`T4`**: Negative signed operand ($(-2)\times3 = -6$) — verifies 8-bit signed arithmetic and 32-bit two's-complement sign extension (`0xFFFFFFFA`).
- **`T5a` / `T5b`**: Extreme signed 8-bit limits ($127\times127 = 16129$ and $(-128)\times(-128) = 16384$) — verifies no internal 16-bit product overflow.
- **`TEAM`**: Team 06 identifier test ($2 \times 3 = 6 = \text{0x00000006}$), looped continuously in `main()` so the Vivado ILA can be armed and triggered on `MO_AXIS_TDATA == 0x00000006`.
- **`T7`**: Full `conv2d` filter volume (75 MACs of $2 \times 3 = 450$) — verifies realistic layer-length streaming and timing.

Because these tests cover boundary values, negative sign extension, multi-beat accumulation, back-to-back clearing, and full 75-MAC convolution length against an exact software oracle, the test suite is comprehensive for both functional correctness and AXI-FIFO protocol integration.

#### Current Design Status Table

| Design Component | VHDL / C++ Implemented | Vivado Simulation (TB) | Vivado Synthesis / Timing | ZedBoard Integration (`.xsa` / ILA) |
| :--- | :---: | :---: | :---: | :---: |
| `staged_mac` (8-bit) | Complete | 18/18 PASS | Complete (257.14 MHz, 119 LUT, 41 FF) | `.xsa` built (`test_hardware.xsa`) |
| `piped_mac` (8-bit) | Complete | All PASS | Complete (152.28 MHz) | `.xsa` built (Lab 5 `piped_8bit.xsa`) |
| `simple_interface` + `main.cpp` | Complete | N/A (SW) | Complete | `[TODO: Add ZedBoard PASS log & ILA screenshot]` |

### 5.6 Vivado ILA Screenshot (Team 06 = `0x00000006`)
- **[TODO — Physical ZedBoard Required]**: Capture a readable Vivado ILA screenshot triggered on `MO_AXIS_TDATA == 0x00000006` (from the `TEAM` test in `main.cpp`) and insert it here, along with the serial terminal PASS/timing log from `run_tests()`.
