# CprE 487/587 – Lab 3 Report Draft (Synced with Downloads/Lab3Report.docx + Fresh Remote Linux .rpt)

---

## 3.3 Show that such a MAC unit will never need to saturate or handle overflow for our model

The weights and activations are signed 8-bit integers, ranging from −128 to 127. The largest product is (−128) × (−128) = 16,384, which also bounds the absolute value of any product. To find the worst case, I checked the accumulation count of each layer in our model: the largest convolutional layer (conv2d_1) accumulates 5 × 5 × 32 = 800 products per output, while the first Dense layer accumulates 2,048 products per output, making it the upper bound for the entire model. Starting from zero, the worst-case accumulation magnitude is:

2,048 × 128² = 2¹¹ × 2¹⁴ = 2²⁵ = 33,554,432

This is within the signed 32-bit range:

−2³¹ < −2²⁵ ≤ S ≤ 2²⁵ < 2³¹ − 1

Therefore, the Dense layer does not overflow when the accumulator starts from zero. The other layers accumulate fewer products, so they also remain within the signed 32-bit range and do not require saturation.

In addition, if the bias is used as the initial accumulator value and represented as a signed 16-bit integer, its range is:

−2¹⁵ ≤ Bias ≤ 2¹⁵ − 1

Including this bias, the accumulated result is bounded by:

−2¹⁵ − 2,048 × 128² ≤ S ≤ (2¹⁵ − 1) + 2,048 × 128²

Comparing these bounds with the signed 32-bit range gives:

−2³¹ < −33,587,200 ≤ S ≤ 33,587,199 < 2³¹ − 1

Thus, even with a signed 16-bit bias, the accumulated result remains within the signed 32-bit range. Intermediate sums are also safe because they contain no more than 2,048 products. Under these conditions, neither the Dense layer nor the other layers require overflow handling or saturation.

---

## 3.3.1 State Machine MAC

### a. Describe the module's functionality, including how to control the accumulator state. Would you ever need to put a non-zero value in? Why?

The module (MAC) takes a weight and an activation, each represented as a signed 8-bit integer, multiplies them, and adds each product to the accumulator. For the conv2d layer I selected, it accumulates a total of 75 products to produce one output value.

The accumulator is initialized to zero when the reset signal is active. When an input is actually transferred, meaning input TVALID = 1 and TREADY = 1, it accumulates the product. When no input is transferred, it keeps the current accumulated value. When the last input with TLAST = 1 is transferred, it adds the last product and then outputs the result. It keeps the result unchanged until the receiving device accepts it (MO_AXIS_TREADY = 1), so the output is not lost if the downstream AXI-FIFO is stalled. Once the result is transferred, the accumulator is reset to zero for the next accumulation.

A non-zero initial value is needed to include the bias of the convolution layer directly inside the hardware accumulation instead of adding it separately in software. Starting from the bias, the MAC accumulates the products of the weights and activations. In my design, when an input with TUSER = 1 is transferred, the MAC does not multiply it. Instead, it reads the entire 16-bit input as a signed bias and sets it as the initial accumulator value.

### b. Identify a few example inputs and corresponding outputs that you expect for this module

| Case | Input Sequence — TDATA (hex) | Function Tested | Expected Calculation | Expected MO_AXIS_TDATA |
| :---: | :--- | :--- | :--- | :---: |
| 1 | 0x0101 (TLAST = 1) | Single multiplication | 1 × 1 = 1 | 0x00000001 |
| 2 | 0x0102, 0x0203, 0x0301 (TLAST = 1 on the last input) | Accumulation of multiple products | (1 × 2) + (2 × 3) + (3 × 1) = 11 | 0x0000000B |
| 3 | 0x0007 (TUSER = 1), followed by 0x0203 (TLAST = 1) | Bias initialization followed by multiplication and accumulation | 7 + (2 × 3) = 13 | 0x0000000D |
| 4 | 0xFE03 (TLAST = 1) | Signed multiplication and sign extension | (−2) × 3 = −6 | 0xFFFFFFFA |
| 5 | Two separate sequences: 0x7F7F (TLAST = 1); 0x8080 (TLAST = 1) | Multiplication at signed 8-bit input limits | 127 × 127 = 16129; (−128) × (−128) = 16384 | 0x00003F01; 0x00004000 |
| 6 | Two successive sequences: 0x0203 (TLAST = 1); 0x0304 (TLAST = 1) | Accumulator clearing between separate calculations | 2 × 3 = 6, then 3 × 4 = 12 | 0x00000006, then 0x0000000C |
| 7 | 0x0005 (TUSER = 1), followed by 75 inputs of 0x0203 (TLAST = 1 only on the final input) | Bias initialization and 75 MAC operations for one conv2d output | 5 + 75 × (2 × 3) = 455 | 0x000001C7 |

### c. Define the module interface
*(Figure 1. Interface of the State Machine MAC Module — already embedded in `Downloads/Lab3Report.docx`)*

### d. Create a schematic diagram of your design with signal names, widths, and ports defined
*(Figure 2. Schematic of the State Machine MAC Module — already embedded in `Downloads/Lab3Report.docx`)*

### e. Calculate (and report) all of the required bit-widths you will need based on the specific layer you implemented

For my selected conv2d layer, one output requires 75 MAC operations:
N = 5 × 5 × 3 = 75

Both the weight and activation are signed 8-bit values. The packed input and multiplication result therefore require 16 bits:
Input width = 8 + 8 = 16 bits
Product width = 8 + 8 = 16 bits

Using the textbook formula, the accumulator requires 23 bits. The extra bits allow it to hold the sum of 75 products:
Accumulator width = 8 + 8 + ⌈log₂(75)⌉ = 23 bits

My design uses the full signed 16-bit input as the initial bias. Including this bias, the accumulated result is bounded by:
Minimum result = −2¹⁵ + 75 × (−128 × 127) = −1,251,968
Maximum result = (2¹⁵ − 1) + 75 × (−128 × −128) = 1,261,567

Both bounds fit within the signed 32-bit range:
−2³¹ ≤ −1,251,968 ≤ result ≤ 1,261,567 ≤ 2³¹ − 1

Therefore, my design uses a 32-bit accumulator and output. The MUX selection and minimum FSM state widths are:
Selection width = ⌈log₂(3)⌉ = 2 bits
Minimum state width = ⌈log₂(2)⌉ = 1 bit

### f. Justify why your tests were sufficient

I designed my 18 test cases in tb_staged_mac.vhd to verify both the arithmetic datapath and the AXI-Stream control FSM. For the datapath, I tested signed 8-bit limits (−128 and 127), negative products, signed 16-bit bias bounds (−32,768 and 32,767), and a full 75-product sequence matching one conv2d output (Case 7 = 455). For protocol and state control, I added input idle gaps (TVALID = 0) and 4-cycle output stalls (MO_AXIS_TREADY = 0) to confirm that the accumulator and output metadata remain unchanged while waiting. Finally, I tested resets during both accumulation and output states, as well as consecutive sequences, to ensure previous results do not affect the next calculation. Because all 18 automated checks passed without hitting the 100 us timeout watchdog, I considered the tests sufficient.

### g. Report the maximum frequency, resource utilization, and critical path of the design. Calculate maximum throughput and PE scaling.

From the Vivado post-implementation reports generated on the lab Linux machine (`timing_summary.rpt`, `critical_path.rpt`, `utilization.rpt`), my staged MAC uses 118 LUTs, 41 flip-flops, 0 DSPs, and 0 block RAMs. Under the 5.000 ns clock period constraint, the worst-case setup slack is +0.898 ns (MET), giving an estimated maximum frequency of:

Fmax = 1000 / (5.000 − 0.898) = 1000 / 4.102 ≈ 243.78 MHz

The critical path goes from state_reg/C to acc_reg[5]/D, with a data path delay of 3.712 ns.

I selected the first Conv2D layer for the throughput calculation. Each output needs 75 MAC operations, and the output size is 60 × 60 × 32:
Total MAC operations = 60 × 60 × 32 × 75 = 8,640,000

Each MAC operation takes one cycle. Loading the bias takes one extra cycle, and sending the result and clearing the accumulator takes another cycle:
Cycles per output = 75 + 1 + 1 = 77
Total cycles = 60 × 60 × 32 × 77 = 8,870,400
Time per layer = 8,870,400 / (243.78 × 10⁶) ≈ 36.39 ms
Maximum throughput ≈ 27.48 layer executions per second

With multiple PEs, different outputs can be calculated in parallel. For example, because conv2d has 32 output channels, P PEs can compute P output channels simultaneously, ideally making the calculation P times faster if the work is divided evenly. I think this estimate is reasonable when memory and data transfer overheads are ignored, as the instructions allow. In practice, however, feeding P MAC units every cycle requires P times the data bandwidth, so waiting for data over off-chip memory or AXI-FIFO transfers will limit the actual speedup on the ZedBoard.

---

## 3.4 Manual Pipelining

### a. Identify and report "natural" spots for pipeline registers, overall approach (with figure), and maximum number of stages
*(Figure 3. Pipelined MAC schematic — already embedded in `Downloads/Lab3Report.docx`)*

I would place registers at the input and after the multiplier, as shown in Figure 3. This separates multiplication from accumulation and reduces the amount of calculation that must finish in one cycle. I would also pass the control signals through the registers with the data.

For my design, I chose three stages: input, multiplication, and accumulation. The final result is saved during the accumulation stage, so the output register does not add another stage.

Three stages are the natural split for my approach, with the multiplier and adder each kept as a single-cycle operation. More stages could be added by dividing the arithmetic internally. However, splitting accumulation would require additional handling because each addition needs the previous accumulated result.

### b. Justify why your tests were sufficient

I implemented the pipelined MAC in piped_mac.vhd and verified it in Vivado using a self-checking VHDL testbench (tb_piped_mac.vhd) that validates 15 expected outputs (T1 through T11b) along with a 100 us timeout watchdog to catch deadlocks. All tests passed.

I consider these tests sufficient because they verify both the arithmetic datapath and pipeline-specific control behavior. Tests T1 through T7 check single multiplication, multi-beat accumulation, bias loading (T3), negative sign extension (T4), signed 8-bit limits (T5a and T5b), accumulator clearing between groups (T6), and a full 75-MAC conv2d output with bias (T7 = 455). Beyond arithmetic, tests T8 through T11 specifically target pipeline hazards: T9 sends consecutive groups with zero idle cycles between them, T10 verifies that data presented while TVALID = 0 (0x0505) is ignored, and T8 and T11 assert MO_AXIS_TREADY = 0 while valid data is still in flight inside the pipeline stages. The testbench monitor process checks on every clock edge that SD_AXIS_TREADY deasserts during stalls, that MO_AXIS_TDATA, MO_AXIS_TID, and MO_AXIS_TLAST remain unchanged until accepted, and that all 15 outputs match their expected values and TIDs without data loss or mixing.

### c. Report the maximum frequency and layer throughput

From the Vivado timing report on the lab Linux machine (`lab3/piped_mac/critical_path.rpt`, 5.000 ns clock period constraint), the worst negative slack is −0.910 ns, with a critical data path delay of 5.881 ns inside the Stage 2 multiplier (s2_val0__4 to s2_val_reg[13]). The synthesized pipelined MAC uses 153 LUTs, 127 flip-flops, 0 DSPs, and 0 block RAMs. The estimated maximum frequency is:

Fmax = 1000 / (5.000 − (−0.910)) = 1000 / 5.910 ≈ 169.20 MHz

For my first Conv2D layer, there are 60 × 60 × 32 outputs. Each output requires 75 MAC inputs and one bias input, so I used 76 cycles per output:
Total cycles = 60 × 60 × 32 × 76 = 8,755,200
Time per layer = 8,755,200 / (169.20 × 10⁶) ≈ 51.74 ms
Throughput = 169,200,000 / 8,755,200 ≈ 19.33 layers per second

### d. Pipeline Hazards and Conditions Requiring Attention in Our DNN Layer

Based on my piped_mac.vhd implementation (3 pipeline stages: STAGE1 input register, STAGE2 multiply/bias register, and STAGE3 accumulate with output capture), two main hazards must be considered as pipeline depth increases:

1. Read-After-Write (RAW) Data Hazard on the Accumulator (acc):
In STAGE3, accumulation computes sum = acc + resize(s2_val, 32) and writes sum back into acc on the next rising clock edge. Because each MAC operation depends on the previous cycle's acc value, the loop-carried dependency distance is 1 cycle. In my 3-stage design, the 32-bit addition completes within a single cycle, so no RAW hazard occurs (one MAC per cycle, II = 1). However, if the accumulator adder itself were split into K ≥ 2 pipeline stages to push Fmax higher, a new product arriving every cycle would read a stale acc value K − 1 cycles before the previous sum finishes. For my selected conv2d layer (N = 75 MACs per output), avoiding this hazard would either require stalling K − 1 cycles between consecutive MACs—increasing cycles per output from 75 to 75 × K and cutting throughput by K×—or interleaving K independent output channels through the pipeline. Because conv2d has M = 32 output channels, channel interleaving can hide the hazard only when K ≤ 32; if K > 32, stalls would be unavoidable.

2. Back-Pressure / Output-Overwrite Control Hazard (stall):
In OUTPUT_STAGE, when s2_valid = 1 and s2_last = 1, the finished result is captured into mo_data and mo_valid is set to 1. If the previous result has not yet been accepted by the downstream AXI-FIFO (mo_valid = 1 and MO_AXIS_TREADY = 0), advancing the pipeline would overwrite mo_data or corrupt acc. In piped_mac.vhd, I prevent this with a global stall signal (stall = mo_valid and not MO_AXIS_TREADY), which deasserts SD_AXIS_TREADY and freezes all pipeline registers simultaneously. For conv2d, one output is produced every 76 cycles (1 bias + 75 MACs), so this hazard only degrades throughput if the downstream receiver stalls for more than 76 cycles (or in a hypothetical layer with very short accumulation length N ≤ 2 where TLAST pulses arrive back-to-back faster than the receiver can drain mo_data).

---

## 5. ZedBoard System Integration & Testing (`[TODO: Add ZedBoard Serial Output & ILA Screenshot]`)

- **[TODO — Physical ZedBoard Required]**:
  - `5.6`: Insert readable Vivado ILA screenshot showing `MO_AXIS_TDATA == 0x00000006` (Team 06) from the `TEAM` test in `main.cpp`.
  - `5.7`: Add ZedBoard serial output (`T1, T2, T4, T5a, T5b, TEAM, T7` PASS + us timings), testing strategy summary, and design status table.
