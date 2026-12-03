# Term Project Experiment & Version Tracking Log

Iterative measurement-driven optimization log (**Problem Discovery → Root-Cause Analysis → Strategy → Implementation → Comparison vs. Previous Version**).

---

## Master Comparison Table (`v0` → `v2`)

| Version | Description | PL Clock (MHz) | WNS (ns) | LUT (%) | FF (%) | BRAM (%) | DSP (%) | Power (W) | ZedBoard Total (ms) | FPGA Conv (ms) | Energy (J/img) | Top-1 / Top-10 | Speedup vs v0 |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **v0** | **Lab 7 Dense Baseline** (4-PE OS, 50 MHz) | 50.0 | +4.035 | 8.04% | 3.97% | 48.57% | 1.82% | 1.694 | **719.0** | 655.0 | **1.218** | 23.8% / 59.3% | **1.00×** |
| **v1** | **Hardware 1-bit Bitmask & Zero-Skipping** | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` |
| **v2** | **Lightweight RLE vs. Bitmask Encoder/Decoder RTL** | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | — (RTL PPA) | — | — | Lossless | — |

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

## Iteration 1 — 1,000-Image Sparsity & Compression Profiling (COMPLETE — Lab Linux i7-12700)
- Tool: `term_project/analysis/profile_sparsity.cpp`
- Output: `term_project/analysis/sparsity_profile.csv`, `term_project/docs/fig1_sparsity_compression.png`

| Layer | Raw Input (KB) | MACs (M) | Input Zero (`== zi`) | Weight Zero (`== 0`) | Zero-Run RLE | 1-bit Bitmask |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| Conv1 | 12.00 | 8.64 | 2.53% | 1.08% | 1.00× | 0.91× |
| Conv2 | 112.50 | 80.28 | **72.26%** | 2.55% | **2.51×** | **2.49×** |
| Conv3 | 24.50 | 12.46 | **80.52%** | 3.04% | **3.45×** | **3.15×** |
| Conv4 | 42.25 | 21.23 | **81.90%** | 2.34% | **3.56×** | **3.29×** |
| Conv5 | 9.00 | 3.69 | **75.71%** | 2.27% | **2.68×** | **2.73×** |
| Conv6 | 6.25 | 4.72 | **72.14%** | 2.50% | **2.54×** | **2.48×** |

- **Key Findings**:
  - **Weight sparsity is low (`1.1–3.0%`)**, whereas **ReLU activation sparsity is `72.1–81.9%`** across Conv2–Conv6 (**`70.10%`** MAC-weighted → **`3.35×`** theoretical zero-skipping compute speedup).
  - On Conv2's peak `112.5 KB` activation buffer, both **Zero-Run RLE (`2.51×`)** and **1-bit Bitmask (`2.49×`)** shrink storage to **`~45 KB`**.

---

## Iteration 2 (`v1`) — Hardware 1-bit Bitmask & Zero-Skipping (NEXT)
- **Strategy**: Track non-zero activations with a 1-bit bitmask and skip zero-point (`val == zi`) inputs in hardware without changing 8-bit arithmetic or losing accuracy.
- **Next Step**: Design minimal-change VHDL architecture across `conv_config.vhd`, `index_gen.vhd` / `mac_stream_provider.vhd`, and `output_storage.vhd`.
