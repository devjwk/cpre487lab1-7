# Term Project Experiment & Version Tracking Log

Iterative measurement-driven optimization log (**Problem Discovery → Root-Cause Analysis → Strategy → Implementation → Comparison vs. Previous Version**).

---

## Master Comparison Table (`v0` → `v3`)

| Version | Description | PL Clock (MHz) | WNS (ns) | LUT (%) | FF (%) | BRAM (%) | DSP (%) | Power (W) | ZedBoard Total (ms) | FPGA Conv (ms) | Energy (J/img) | Top-1 / Top-10 | Speedup vs v0 |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **v0** | **Lab 7 Dense Baseline** (4-PE OS, 50 MHz) | 50.0 | +4.035 | 8.04% | 3.97% | 48.57% | 1.82% | 1.694 | **719.0** | 655.0 | **1.218** | 23.8% / 59.3% | **1.00×** |
| **v1** | **HW 1-bit Bitmask + Zero-Skipping + Skip Counter** | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` |
| **v2** | **Timing & Frequency Scaling (`68-BRAM` Reset Fix)** | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` |
| **v3** | **Compression RTL (`k=4` RLC vs 1-bit Bitmask Enc/Dec)** | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | — (RTL PPA) | — | — | Lossless | — |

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

## Iteration 2 (`v1`) — Hardware 1-bit Bitmask & Zero-Skipping (NEXT)
- **Strategy**: Track non-zero activations with a 1-bit bitmask and skip zero-point (`val == zi`) inputs in hardware without changing 8-bit arithmetic or losing accuracy.
- **Next Step**: Design minimal-change VHDL architecture across `conv_config.vhd`, `index_gen.vhd` / `mac_stream_provider.vhd`, and `output_storage.vhd`.
