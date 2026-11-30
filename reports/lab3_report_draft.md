# CprE 487/587 – Lab 3 Report Draft (Team 06 – Jongwoo Kim)

---

## 3.3 Fixed-Point MAC

### Show that such a MAC unit will never need to saturate or handle overflow for our model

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

### c. Define the module interface (i.e., draw the symbol box around the basic design provided by the textbook)

![Figure 1. Interface of the State Machine MAC Module](lab3_figures/fig1_staged_mac_interface.png)

*Figure 1. Interface of the State Machine MAC Module*

### d. Create a schematic diagram of your design with signal names, widths, and ports defined

![Figure 2. Schematic of the State Machine MAC Module](lab3_figures/fig2_staged_mac_schematic.png)

*Figure 2. Schematic of the State Machine MAC Module*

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

Therefore, my design uses a 32-bit accumulator and output. The widths used in the design are listed below.

| Signal or Component | Bit Width | Reason |
| :--- | :---: | :--- |
| Weight | 8 | Specified signed input precision |
| Activation | 8 | Specified signed input precision |
| SD_AXIS_TDATA | 16 | Two packed 8-bit operands |
| Initial bias | 16 | Full input interpreted as a signed value |
| Multiplication result | 16 | 8-bit × 8-bit multiplication |
| Extended product and bias | 32 | Sign-extended to match the accumulator |
| Adder inputs and result | 32 | Match the accumulator width |
| MUX data inputs and output | 32 | Select zero, bias, or accumulated sum |
| Accumulator | 32 | Satisfies the calculated width requirement |
| MO_AXIS_TDATA | 32 | Defined by the template |
| SD_AXIS_TID, ID register, and MO_AXIS_TID | 8 each | Defined by the template |
| MUX selection, sel | 2 | Three possible selections |
| acc_en and id_en | 1 each | Enable or hold |
| TVALID, TREADY, TLAST, and TUSER ports | 1 each | Boolean control signals |
| ACLK and ARESETN | 1 each | Clock and reset |
| FSM state | Minimum 1 | Two states; actual encoding depends on synthesis |

The MUX selection and minimum FSM state widths are:

Selection width = ⌈log₂(3)⌉ = 2 bits
Minimum state width = ⌈log₂(2)⌉ = 1 bit

### f. Justify why your tests were sufficient

I designed my 18 test cases in tb_staged_mac.vhd to verify both the arithmetic datapath and the AXI-Stream control FSM. For the datapath, I tested signed 8-bit input limits (−128 and 127), negative products, signed 16-bit bias bounds (−32,768 and 32,767), and a full 75-product sequence matching one conv2d output (Case 7 = 455). For protocol and state control, I added input idle gaps (TVALID = 0) and 4-cycle output stalls (MO_AXIS_TREADY = 0) to confirm that the accumulator and output metadata remain unchanged while waiting. Finally, I tested resets during both accumulation and output states, as well as consecutive sequences, to ensure previous results do not affect the next calculation. Because all 18 automated checks passed without hitting the 100 us timeout watchdog, I considered these tests sufficient to verify the module.

### g. Report the maximum frequency, resource utilization, and the critical path of the design. Calculate the maximum throughput of your design for a single layer of your choosing, and discuss multi-PE scaling.

My MAC used 119 LUTs, 41 flip-flops, 0 DSPs, and 0 block RAMs.
Estimated maximum frequency with the current timing constraints is 257.14 MHz.
Critical path goes from acc_reg[1] through the adder to acc_reg[31], with a delay of 3.753 ns.

I selected the first Conv2D layer. Each output needs 75 MAC operations, and the output size is 60 × 60 × 32:

Total MAC operations = 60 × 60 × 32 × 75 = 8,640,000

Each MAC operation takes one cycle. Loading the bias takes one extra cycle, and sending the result and clearing the accumulator takes another cycle:

Cycles per output = 75 + 1 + 1 = 77
Total cycles = 60 × 60 × 32 × 77 = 8,870,400
Time per layer = 8,870,400 / (257.14 × 10⁶) ≈ 34.50 ms
Maximum throughput ≈ 28.99 layer executions per second

With multiple PEs, different outputs can be calculated in parallel. For example, because conv2d has 32 output channels, P PEs can compute P output channels simultaneously, ideally making the calculation P times faster if the work is divided evenly. I think this estimate is reasonable when memory and data transfer overheads are ignored, as the instructions allow. In practice, however, feeding P MAC units every cycle requires P times the data bandwidth, so waiting for data over off-chip memory or AXI-FIFO transfers will make it slower on the board.

---

## 3.4 Manual Pipelining

### a. Identify and report "natural" spots where you would consider inserting pipeline registers in your design. Describe your overall approach, including a figure. What are the maximum number of stages you could achieve?

![Figure 3. Pipelined MAC Schematic](lab3_figures/fig3_piped_mac_schematic.png)

*Figure 3. Pipelined MAC schematic*

I would place registers at the input and after the multiplier, as shown in Figure 3. This separates multiplication from accumulation and reduces the amount of calculation that must finish in one cycle. I would also pass the control signals through the registers with the data.

For my design, I chose three stages: input, multiplication, and accumulation. The final result is saved during the accumulation stage, so the output register does not add another stage.

Three stages are the natural split for my approach, with the multiplier and adder each kept as a single-cycle operation. More stages could be added by dividing the arithmetic internally. However, splitting accumulation would require additional handling because each addition needs the previous accumulated result.

### b. Justify why your tests were sufficient

I implemented the pipelined MAC in piped_mac.vhd and verified it in Vivado using a self-checking VHDL testbench (tb_piped_mac.vhd) that checks 15 expected outputs (T1 through T11b) along with a 100 us timeout watchdog to catch deadlocks. All tests passed.

I think these tests are sufficient because they check both the arithmetic calculations and how data moves through the pipeline. Tests T1 through T7 verify multiplication, accumulation, bias loading (T3), negative sign extension (T4), signed 8-bit limits (T5a and T5b), separate groups (T6), and 75 MAC operations for one Conv2D output (T7 = 455). Beyond arithmetic, tests T8 through T11 specifically check pipeline behavior: T9 sends consecutive groups with no idle gap, T10 checks that data while TVALID = 0 (0x0505) is ignored, and T8 and T11 stall MO_AXIS_TREADY = 0 while valid data is still inside the pipeline stages. The testbench monitor checks on every clock edge that SD_AXIS_TREADY drops during stalls, that the output data, TID, and TLAST stay unchanged until accepted, and that all 15 outputs match without mixing or losing data.

### c. Report the maximum frequency and calculate the maximum throughput of a layer of your choosing

The estimated maximum frequency under the current timing constraints is:

Fmax = 1000 / (5 − (−1.567)) ≈ 152.28 MHz

For my first Conv2D layer, there are 60 × 60 × 32 outputs. Each output requires 75 MAC inputs and one bias input, so I used 76 cycles per output:

Total cycles = 60 × 60 × 32 × 76 = 8,755,200

Ignoring the short pipeline startup and drain time, the estimated maximum throughput is:

Throughput = 152,280,000 / 8,755,200 ≈ 17.4 layers per second

### d. Considering the maximum depth of your pipeline, what are the hazards that exist? Under what conditions for your specific DNN layer would these hazards require attention? Show your calculations and describe your reasoning.

Based on my piped_mac.vhd design (three stages: input register, multiply/bias register, and accumulate with output capture), two main hazards exist when considering pipeline depth:

1. Read-After-Write (RAW) Data Hazard on the Accumulator (acc):
In Stage 3, each accumulation computes sum = acc + resize(s2_val, 32) and stores it back into acc on the next rising clock edge. Because each addition depends on the previous cycle's acc value, the dependency distance is 1 cycle. In my 3-stage design, the 32-bit addition completes in one cycle, so no RAW hazard occurs. However, if the accumulator adder itself were split into K ≥ 2 stages to increase pipeline depth, a new product arriving every cycle would read an old acc value K − 1 cycles before the previous sum finishes. For my conv2d layer (N = 75 MACs per output), handling this would require either stalling K − 1 cycles between MACs (increasing cycles per output from 75 to 75 × K and cutting throughput by K×), or interleaving K independent output channels. Because conv2d has M = 32 output channels, interleaving can hide the hazard only when K ≤ 32; if K > 32, stalls would still be required.

2. Back-Pressure / Output-Overwrite Control Hazard (stall):
When s2_valid = 1 and s2_last = 1, the finished result is captured into mo_data and mo_valid is set to 1. If the downstream receiver is not ready to accept the previous result (mo_valid = 1 and MO_AXIS_TREADY = 0), letting the pipeline advance would overwrite mo_data or corrupt acc. In piped_mac.vhd, I prevent this with stall = mo_valid and not MO_AXIS_TREADY, which lowers SD_AXIS_TREADY and holds all pipeline registers. For conv2d, one output is produced every 76 cycles (1 bias + 75 MACs), so this hazard only reduces throughput if the receiver stalls for more than 76 cycles, or in a layer with very few MACs per output (N ≤ 2) where TLAST arrives faster than the receiver can read mo_data.

---

## 5. ZedBoard System Integration & Testing

### 5.4 Communicating with the MAC Unit

To communicate with my staged MAC on the ZedBoard, I wrote pack() and mac_hw() in software_testing/src/main.cpp using the AXI-Stream FIFO registers. Because the FIFO transfers 32-bit words while my MAC expects a 16-bit packed input, pack() places the signed 8-bit weight in bits [15:8] and the signed 8-bit activation in bits [7:0] of a 32-bit word.

In mac_hw(), I write all n packed inputs to XLLF_TDFD_OFFSET and then write the total byte length (n × 4) to XLLF_TLF_OFFSET so the FIFO sets TLAST on the final word. To read the result back, the function waits until XLLF_RDFO_OFFSET is non-zero, reads XLLF_RLF_OFFSET, and reads the signed 32-bit accumulated output from XLLF_RDFD_OFFSET. I wrapped all ZedBoard-specific register calls inside #ifdef ZEDBOARD so the same file also compiles and runs on the lab Linux computer for software verification.

### 5.6 Vivado ILA Screenshot (Team 06 = 0x00000006)

![Figure 4. Vivado ILA Capture of staged_mac_0 Outputting Team Number 6 (0x00000006)](lab3_figures/fig4_ila_team06.png)

*Figure 4. Vivado ILA Capture of `staged_mac_0` Outputting Team Number 6 (`0x00000006`)*

Figure 4 shows the Vivado ILA capture triggered on `MO_AXIS_TDATA == 0x00000006` with `TVALID = 1` while running the `TEAM` test (`2 × 3 = 6`) on the ZedBoard. At sample 2,048, `staged_mac_0` outputs `0x00000006` with `TVALID = 1`, `TREADY = 1`, and `TLAST = 1`, confirming a valid AXI-Stream transfer.

### 5.7 Testing Strategy, Comprehensiveness, and Design Status

To test the hardware integration, I wrote check() and run_tests() in main.cpp. For each test case, check() calculates the expected result in software using mac_sw(), runs the same inputs on the FPGA using mac_hw(), compares the two outputs to print PASS or FAIL, and measures the hardware execution time in microseconds using XTime_GetTime(). After verifying the software path on the lab Linux machine and building the Vitis project with `staged_mac_bd_wrapper.xsa`, I flashed and ran the design on the ZedBoard using `./scripts/flash_vitis`. All 7 tests (T1 through T7, including TEAM) passed on the board with exact matches between `mac_hw()` and `mac_sw()`, taking ~0.97–1.40 us for single/short transactions and 16.563 us for a full 75-MAC `conv2d` output (T7).

I think this testing strategy is comprehensive because it checks both basic arithmetic correctness and the main edge cases for my conv2d layer against an exact software copy. As listed in Table 3, the tests check single multiplication (T1), multi-input accumulation (T2), signed negative multiplication and 32-bit sign extension (T4), signed 8-bit maximum and minimum limits (T5a and T5b), the Team 06 output value for the ILA trigger (TEAM = 6), and a full 75-MAC sequence matching one conv2d output (T7 = 450). In addition, repeating the TEAM transaction in a loop at the end of main() allows the Vivado ILA to capture the AXI-Stream output cleanly at runtime.

#### Table 3. Software-Hardware Test Cases in `main.cpp`

| Test | Input Sequence (w, a) | Function Tested | Expected (`mac_sw`) | ZedBoard (`mac_hw`) | Time (us) |
| :---: | :--- | :--- | :---: | :---: | :---: |
| T1 | (1, 1) | Single multiplication & AXI-FIFO handshake | 1 | 1 (PASS) | 1.353 |
| T2 | (1, 2), (2, 3), (3, 1) | Multi-beat accumulation | 11 | 11 (PASS) | 1.395 |
| T4 | (−2, 3) | Signed negative product & sign extension | −6 | −6 (PASS) | 0.975 |
| T5a | (127, 127) | Positive signed 8-bit limit | 16,129 | 16,129 (PASS) | 0.969 |
| T5b | (−128, −128) | Negative signed 8-bit limit | 16,384 | 16,384 (PASS) | 0.969 |
| TEAM | (2, 3) | Team 06 output for ILA trigger (`0x00000006`) | 6 | 6 (PASS) | 0.975 |
| T7 | 75 × (2, 3) | Full 75-MAC `conv2d` output & timing | 450 | 450 (PASS) | 16.563 |

#### Table 4. Current Status of Lab 3 Designs

| Design Component | Implementation | Simulation (Testbench) | Synthesis / Bitstream | ZedBoard Verification |
| :--- | :--- | :--- | :--- | :--- |
| `staged_mac` (8-bit) | Complete (`staged_mac.vhd`) | Complete (18/18 PASS) | Complete (`staged_mac_bd_wrapper.xsa` with System ILA) | Complete (7/7 PASS on ZedBoard, ILA `0x00000006` captured) |
| `piped_mac` (8-bit) | Complete (`piped_mac.vhd`) | Complete (15/15 PASS) | Complete (Synthesized & `.xsa` built) | Complete in simulation & synthesis (integrated in Lab 5) |
| `software_testing` (`main.cpp`) | Complete (`pack`, `mac_hw`, `mac_sw`, `run_tests`) | Complete (Lab Linux SW build & `T1–T7` verified) | Complete (Vitis ARM `.elf` build 0 errors) | Complete (Lab Linux SW & ZedBoard `flash_vitis` 7/7 PASS) |
