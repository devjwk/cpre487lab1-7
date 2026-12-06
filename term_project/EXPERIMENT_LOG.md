# Term Project Experiment & Version Tracking Log

Iterative measurement-driven optimization log (**Problem Discovery → Root-Cause Analysis → Strategy → Implementation → Comparison vs. Previous Version**).

---

## Master Comparison Table (`v0` → `v3`)

| Version | Description | PL Clock (MHz) | WNS (ns) | LUT (%) | FF (%) | BRAM (%) | DSP (%) | Power (W) | ZedBoard Total (ms) | FPGA Conv (ms) | Energy (J/img) | Top-1 / Top-10 | Speedup vs v0 |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **v0** | **Lab 7 Dense Baseline** (4-PE OS, 50 MHz) | 50.0 | +4.035 | 8.04% | 3.97% | 48.57% | 1.82% | 1.694 | **719.0** | 655.0 | **1.218** | 23.8% / 59.3% | **1.00×** |
| **v1** | **HW 1-bit Bitmask + 0-cyc Prefetch Zero-Skip** | 50.0 | +0.002 | 8.95% | 4.08% | 54.29% | 1.82% | 1.699 | **500.7** | **386.7** | **0.851** | **Exact (3/3)** | **1.44× (FPGA 1.69×)** |
| **v2** | **Timing Diet (Parallel Row-Base) + 75 MHz Clock** | **75.0** | **+0.378** | **9.30%** | **4.18%** | **54.29%** | **1.82%** | **1.714** | **333.7** | **233.3** | **0.572** | **Exact (3/3)** | **2.15× (FPGA 2.81×)** |
| **v3-RLC4** | **Eyeriss `k=4` RLC Codec RTL (OOC @ 100 MHz)** | 100.0 | +6.647 (`298 MHz`) | **0.07%** (`36`) | **0.04%** (`44`) | 0% | 0% | 0.103 | — (Codec PPA) | — | — | Lossless | Worst Conv2: `66.4 KB` |
| **v3-BM** | **SparTen `1-bit Bitmask` Codec RTL (OOC @ 100 MHz)** | 100.0 | +6.345 (`274 MHz`) | **0.08%** (`43`) | **0.05%** (`51`) | 0% | 0% | 0.103 | — (Codec PPA) | — | — | Lossless | **Worst Conv2: `55.7 KB` (<64 KB!)** |

---

## Iteration 0 — Labs 1–7 Problem Discovery & `v0` Baseline (COMPLETE)
- **Labs 1–2**: Conv1–6 = `99.57%` of all MACs (`Conv2 = 61.0%`, `80.28M MACs`); ZedBoard ARM FP32 = `2,175.87 ms`.
- **Labs 4–5**: INT8 cuts model size `4×` (`24.2%` Top-1, ARM `1,372.33 ms`), but word-by-word AXI-FIFO transfer (`29,033 ms`) proved I/O was the bottleneck.
- **Lab 6**: ZedBoard ARM Tiling-32 reached only `2,121.5 ms` (`1.07×`), proving dedicated FPGA hardware is required.
- **Lab 7 (`v0` Baseline)**: AXI CDMA + double-buffered on-chip BRAMs solved I/O (`719.0 ms`, `655.0 ms` FPGA Conv vs `655.10 ms` theoretical minimum = `99.98%` efficiency, `23.8% Top-1 / 59.3% Top-10`).
- **New Bottlenecks Discovered in `v0`**:
  1. **BRAM Resource Imbalance**: BRAM is at **`48.57%` (`68/140`)** while LUTs (`8.04%`), FFs (`3.97%`), and DSPs (`1.82%`) are mostly idle.
  2. **ReLU Activation Sparsity**: Dense accelerator executes MACs on every activation even when ReLU zeroes it out.

---

## Iteration 1 — 1,000-Image Sparsity & Compression DSE (COMPLETE — Lab Linux i7-12700)
- Tool: `term_project/analysis/profile_sparsity.cpp`
- Output: `term_project/analysis/sparsity_profile.csv`, `term_project/docs/slide_iter1_dse.png`, `term_project/docs/slide_iter1_dse_kr.png`

| Layer | Raw (KB) | Zero (%) | RLC 2b | RLC 3b | RLC 4b | RLC 5b | RLC 6b | RLC 8b | EscRLE | Bitmask | Worst-Case BM (KB) |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| Conv1 | 12.00 | 2.53% | 0.82× | 0.75× | 0.69× | 0.63× | 0.59× | 0.51× | 1.00× | 0.91× | 13.50 |
| Conv2 | 112.50 | **72.26%** | 1.62× | 2.03× | **2.16×** | 2.13× | 2.04× | 1.81× | **2.51×** | **2.49×** | **55.68** |
| Conv3 | 24.50 | **80.52%** | 1.80× | 2.49× | 2.84× | **2.92×** | 2.85× | 2.58× | 3.45× | 3.15× | 9.09 |
| Conv4 | 42.25 | **81.90%** | 1.84× | 2.63× | 3.08× | **3.20×** | 3.11× | 2.80× | 3.56× | 3.29× | 17.43 |
| Conv5 | 9.00 | **75.71%** | 1.70× | 2.22× | **2.42×** | 2.40× | 2.31× | 2.07× | 2.68× | 2.73× | 3.75 |
| Conv6 | 6.25 | **72.14%** | 1.61× | 2.02× | **2.15×** | 2.11× | 2.02× | 1.80× | 2.54× | 2.48× | 2.91 |

- **Worst-Case Peak Activation Size (Conv2 112.5 KB across 1,000 images)**:
  - `RLC 5-bit`: `68.96 KB` (exceeds 64 KB!)
  - `RLC 4-bit`: `66.42 KB` (exceeds 64 KB!)
  - `Escape-RLE`: `66.03 KB` (exceeds 64 KB!)
  - **`1-bit Bitmask`: `55.68 KB` (UNIQUELY FITS UNDER 64 KB / 16 BRAM36!)**
- **Key Findings & Locked Design Decisions**:
  1. **Eyeriss RLC Reproduction**: `k=4` peaks on Conv2 (`2.16×`), `k=5` peaks on Conv4 (`3.20×`), reproducing the classic counter-width vs. run-splitting tradeoff.
  2. **1-bit Bitmask Wins Worst-Case Hardware Sizing**: Although Escape-RLE slightly edges Bitmask on average (`2.51×` vs `2.49×`), **only 1-bit Bitmask stays below 64 KB (`55.68 KB`) in the worst case across all 1,000 images**, enabling a safe `2×` activation BRAM cut (`128 KB → 64 KB`) AND `O(1)` hardware zero-skipping.
  3. **Conv1 Bypass**: Conv1 RGB input has only `2.53%` zeros (Bitmask expands `12.0 → 13.5 KB`), so compression & zero-skipping are applied strictly to Conv2–Conv6 (`70.10%` MAC-weighted zeros → `3.35×` ideal compute speedup).

---

## Iteration 2 (`v1`) — Hardware 1-bit Bitmask & 0-Cycle Prefetch Zero-Skipping (COMPLETE — ZedBoard Verified!)
- **Architecture**: Dual-bank `bitmask_bram.vhd` (`2×16 KB = 8 BRAM36`), `output_storage.vhd` parallel RMW (`0` extra cycles), `index_gen.vhd` 0-cycle next-address prefetch + 5-pixel priority-encoder jump, `conv_mac.vhd` lossless `(in_q - zi) * w_q`, `conv_config.vhd` Reg `0x08` + Read-Only HW counters `0x50/0x54`. Zero external wrapper port / Vivado BD changes.
- **Pre-Silicon Analytical Model Catch**: Caught 2-cycle BRAM miss bottleneck on `IW > 32` rows (`1.07×`) before synthesis; upgraded to 0-cycle next-address prefetch (`1.88×` predicted FPGA speedup).
- **Vivado Post-Impl PPA (`50 MHz`)**:
  - `LUT`: `4,764 / 53,200` (`8.95%`, `+489 LUTs` vs `v0`)
  - `FF`: `4,337 / 106,400` (`4.08%`, `+111 FFs` vs `v0`)
  - `BRAM`: `76 / 140` (`54.29%`, exactly `+8` BRAM36 tiles vs `v0` — matched prediction!)
  - `DSP`: `4 / 220` (`1.82%`, unchanged)
  - `WNS`: **`+0.002 ns`** (`0` failing endpoints; `27` logic levels inside 0-cycle prefetch loop → motivates Iteration 3 `v2`!)
  - `Power`: `1.699 W` (`+5 mW` vs `v0`)
- **Physical ZedBoard Measurements (3-Image Avg, `v1_zeroskip.xsa`)**:
  - `image_0`: `84,271,776 / 131,020,288` (`64.32%` MACs skipped) | `Conv = 385.0 ms` | `Total = 498.0 ms` | `cls 170` (Exact match!)
  - `image_1`: `94,594,816 / 131,020,288` (`72.20%` MACs skipped) | `Conv = 387.0 ms` | `Total = 501.0 ms` | `cls 106` (Exact match!)
  - `image_2`: `91,540,384 / 131,020,288` (`69.87%` MACs skipped) | `Conv = 388.0 ms` | `Total = 503.0 ms` | `cls 128` (Exact match!)
  - **3-Image Average**: **FPGA Conv `655.0 → 386.7 ms` (`1.69×`, `-41.0%`)**, **Total `719.0 → 500.7 ms` (`1.44×`, `2.00 img/s`, `2.74×` vs SW INT8)**, **Energy `1.218 → 0.851 J/img` (`-30.1%`)**.
  - **Model vs. Silicon Gap**: Analytical FPGA prediction (`347.6 ms`) vs. measured (`386.7 ms`, `+11.2%` gap due to real spatial 0-run fragmentation + JTAG UART telemetry print in `HW_TOTAL`).

---

## Iteration 3 (`v2`) — Timing Diet & Guard-Band Clock Scaling (COMPLETE — ZedBoard Verified!)
- **Root Cause Found in `v1`**: `v1_impl_timing.rpt` showed `WNS = +0.002 ns` (`19.077 ns` data delay, `27` logic levels, `CARRY4=12`) on `g_index_gen/r_fc_reg → g_bitmask_bram/ADDRARDADDR`.
- **Course-Aligned Strategy (`Lecture 19` + `Lab 3`)**: Pre-compute boundary `*_max` and `row_stride`/`slice_stride` registers while idle, compute next-row/slice addresses in parallel with a flat 5-bit priority encoder, move JTAG UART skip print outside `HW_TOTAL`/`HW_CONV` timers, and scale `FCLK_CLK0` to `75 MHz` with positive guard-band slack (`WNS > 0`).
- **Vivado Post-Impl PPA (`75 MHz`)**:
  - `LUT`: `4,948 / 53,200` (`9.30%`, `+184 LUTs` vs `v1`)
  - `FF`: `4,448 / 106,400` (`4.18%`, `+111 FFs` vs `v1`)
  - `BRAM`: `76 / 140` (`54.29%`, unchanged vs `v1`)
  - `DSP`: `4 / 220` (`1.82%`, unchanged)
  - `WNS`: **`+0.378 ns`** (`0` failing endpoints across 16,185 paths → `Fmax ≈ 77.2 MHz`, `+54%` over `v1`!)
  - `Power`: `1.714 W` (`+15 mW` vs `v1`, `+20 mW` vs `v0`)
- **Physical ZedBoard Measurements (3-Image Avg, `v2_timing.xsa` @ 75 MHz)**:
  - `image_0` (`64.32%` skipped): `Conv = 247.0 ms` | `Total = 334.0 ms` | `cls 170` (`maxProbDiff=0.068`, Exact!)
  - `image_1` (`72.20%` skipped): `Conv = 220.0 ms` | `Total = 333.0 ms` | `cls 106` (`maxProbDiff=0.058`, Exact!)
  - `image_2` (`69.87%` skipped): `Conv = 233.0 ms` | `Total = 334.0 ms` | `cls 128` (`maxProbDiff=0.089`, Exact!)
  - **3-Image Average**: **FPGA Conv `655.0 → 233.3 ms` (`2.81×`, `-64.4%`)**, **Total `719.0 → 333.7 ms` (`2.15×`, `3.00 img/s`, `4.11×` vs SW INT8)**, **Energy `1.218 → 0.572 J/img` (`-53.0%`!)**.
  - **Clean Sparsity-Latency Scaling**: Higher skip ratio directly lowers FPGA Conv time (`64.3% → 247 ms`, `69.9% → 233 ms`, `72.2% → 220 ms`).

---

## Iteration 4 (`v3`) — Compression Codec RTL: Eyeriss `k=4` RLC vs. SparTen `1-bit Bitmask` (COMPLETE — Vivado Post-Impl Verified!)
- **HDL Modules**: `term_project/hw/hdl/compression/{rlc4_encoder, rlc4_decoder, rlc4_codec_top, bitmask_encoder, bitmask_decoder, bitmask_codec_top}.vhd`
- **Verification**: `tb_compression.vhd` (64-byte sparse vector with `zp=-128`, 18-zero run > 15, fragmented zeros) + Vivado OOC `synth_v3_compression.tcl` on `xc7z020clg484-1` @ `100 MHz` (`0` errors, `0` critical warnings).
- **4-Axis Comparison (Matching `Mod4-acc-sparsity.pdf` P16)**:
  1. **Memory Size (Conv2 112.5 KB Avg / Worst-Case)**: `RLC-4` = `52.1 / 66.4 KB` (exceeds 64 KB!) vs. **`1-bit Bitmask` = `45.2 / 55.7 KB` (uniquely fits under 64 KB = 2× BRAM cut!)**.
  2. **Access Cost**: `RLC-4` = sequential `O(N)` decode vs. **`1-bit Bitmask` = `O(1)` direct bit lookup** (directly powers `v1/v2` zero-skipping!).
  3. **Hardware Cost (Vivado Post-Impl PPA @ 100 MHz)**:
     - `rlc4_codec_top`: **`36 LUTs (0.07%)`**, `44 FFs (0.04%)`, `WNS = +6.647 ns` (`Fmax = 298.2 MHz`), `0.103 W`.
     - `bitmask_codec_top`: **`43 LUTs (0.08%)`**, `51 FFs (0.05%)`, `WNS = +6.345 ns` (`Fmax = 273.6 MHz`), `0.103 W`.
     - Both codecs cost **`<0.1%` LUTs** and run at **`>270 MHz`** (3.6× faster than `v2`'s 75 MHz clock!), proving **idle LUTs (`90.7%` free) can trivially trade for a `2×` activation BRAM reduction (`RQ1` SOLVED!)**.
  4. **Data Characteristics**: `RLC` shines on ultra-long zero runs (`Conv4 81.9%`), whereas `1-bit Bitmask` enforces a strict `1.125×` worst-case bound under fragmented zeros.

---

## Iteration 3.5 (`v2` Ablation) — Per-Layer `Conv1..Conv6` Dense vs. Sparse & Bit-Exact Verification on ZedBoard (`75 MHz`)
- **Objective**: Separate pure clock gain (`50 → 75 MHz`) from pure zero-skipping gain on the exact same `v2` bitstream (`CSR 0x08[8]` toggled `0 → 1`) and verify bit-exact equality between Dense HW and Sparse HW output tensors.
- **Measured Per-Layer Latency & HW Skip Rate (3-Image Average, `v2 @ 75 MHz`)**:
  - `Conv1` (bypass): Dense `28.00 ms` → Sparse `28.00 ms` (**`1.000×`**, `0.00%` skipped)
  - `Conv2`: Dense `260.00 ms` → Sparse `133.33 ms` (**`1.950×`**, `70.51%` skipped; `146 / 121 / 133 ms` across images 0/1/2)
  - `Conv3`: Dense `40.00 ms` → Sparse `20.67 ms` (**`1.935×`**, `78.39%` skipped)
  - `Conv4`: Dense `69.00 ms` → Sparse `34.33 ms` (**`2.010×`**, `82.91%` skipped)
  - `Conv5`: Dense `12.00 ms` → Sparse `6.00 ms` (**`2.000×`**, `74.68%` skipped)
  - `Conv6`: Dense `15.00 ms` → Sparse `8.33 ms` (**`1.800×`**, `72.13%` skipped)
  - **Sum of Conv1..6**: Dense `75 MHz` = **`424.00 ms`** (`1.54×` pure clock gain vs `v0 655 ms`) → Sparse `75 MHz` = **`230.67 ms`** (**`1.838×` pure zero-skipping speedup** at identical `75 MHz` clock; **`2.84×` combined FPGA speedup** vs `v0`!)
- **Bit-Exact Lossless Proof**: **`6,144 / 6,144` Conv6+Pool3 output bytes (`0` mismatches)** across all 3 test images between Dense HW and Sparse HW!
- *(Note: Initial run used `Timer::stop()` per layer which printed 6 UART lines inside the outer `HW_CONV` timer; patched `Lab7Accel.h` to use raw `XTime_GetTime` so outer timers remain print-free for the Dec 17 live demo.)*

---

## Next Steps (Phase 4 — Final Submission by Dec 14 & Live Demo Dec 17)
- **Final Report (350 pts)**: Write comprehensive report covering `v0 → v1 → v2 → v3`, all rubric sections, and Syllabus AI Policy Rule #2 statement.
- **Code Deliverables ZIP (50 pts)**: Package clean `term_project/` with `README.md`, `EXPERIMENT_LOG.md`, HDL, SW, analysis, and Vivado reports.
- **Live Demo (50 pts, Dec 17)**: Demonstrate `v0` vs. `v2` (`719 ms → 334 ms`, `68.8%` live HW skip counter, 100% lossless class match) on ZedBoard.
