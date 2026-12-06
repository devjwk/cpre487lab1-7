# CPRE 4870 — Hardware Design for Machine Learning (Labs 1–7 & Term Project)

**Author**: Jongwoo Kim (Team 06)  
**Course**: CPRE 4870 — Hardware Design for Machine Learning, Iowa State University  
**Target Platform**: Digilent ZedBoard (Xilinx Zynq-7020 FPGA + Dual-Core ARM Cortex-A9)  
**End-to-End Result**: Reduced CNN inference latency on real ZedBoard hardware from **2,176 ms** (Lab 2 ARM FP32) → **719 ms** (Lab 7 4-PE FPGA) → **334 ms** (Term Project Sparse 75 MHz FPGA) — a **6.5× total speedup** (**2.81× FPGA Conv speedup over Lab 7**) and **53% lower energy/image** with **lossless accuracy**.

![CPRE 4870 Full Semester Roadmap](term_project/docs/slide_repo_lab1_to_term.png)

---

## 1. What This Course & Repository Are About

CPRE 4870 builds a complete edge ML inference system from the ground up — starting from a high-level TensorFlow model and ending with a custom, sparse, timing-closed FPGA CNN accelerator running on physical silicon. Each lab exposes a real system bottleneck, and the next stage solves it in software or custom VHDL hardware:

| Stage | Folder | What Was Built | Core Concept Learned | Key Measured Result |
| :--- | :---: | :--- | :--- | :--- |
| **Lab 1** | *(pre-repo)* | TensorFlow GPU model analysis & MAC profiling | Compute breakdown — where CNN runtime actually goes | `Conv1–6` = **99.6%** of MACs (`56.8 ms` online / `0.44 ms` batch-200) |
| **Lab 2** | [`lab2/`](lab2/) | Bare-metal C++ FP32 CNN inference framework on ARM | Embedded CPU baseline, memory layout, and numerical verification | **2,176 ms/img** on ZedBoard ARM Cortex-A9 |
| **Lab 3** | [`lab3/`](lab3/) | Custom VHDL 8-bit MAC IP (`staged_mac`, `piped_mac`) | Pipelining, AXI-Stream handshaking, simulation & Vivado ILA debug | **7/7** test cases PASS; hardware verified on Vivado ILA |
| **Lab 4** | [`lab4/`](lab4/) | Post-training quantization (INT8 / INT4 / INT2) across 1,000 images | Bit-width vs. accuracy trade-off & fixed-point scaling (`Q = round(x/S) + Z`) | FP32 `23.2%` → **INT8 `24.2%`** (4× smaller, lossless); INT4 `5.1%` collapses |
| **Lab 5** | [`lab5/`](lab5/) | ARM INT8 inference vs. AXI-FIFO hardware MAC offload | **I/O bottleneck lesson** — fine-grained CPU-to-FPGA transfers destroy speedup | ARM INT8 **1,372 ms** vs. AXI-FIFO HW **29,033 ms** |
| **Lab 6** | [`lab6/`](lab6/) | Loop tiling, cache blocking, and multi-threaded SIMD | Data reuse, locality, and parallel scaling on CPU architectures | ARM Tile-32 **2,122 ms** (`1.07×`) \| Linux 16-Thread **3.46 ms** (`29.1×`) |
| **Lab 7 (`v0`)** | [`lab7/`](lab7/) | AXI CDMA + On-Chip BRAM + 4-PE Output-Stationary FPGA Accelerator | Dataflow architecture (OS + 1→4 broadcast), burst DMA, on-chip buffering | **719.0 ms/img** (`655 ms` FPGA, `1.22 J/img`, `23.8%` Top-1) |
| **Term Project (`v1–v3`)** | [`term_project/`](term_project/) | **Lossless Activation Compression & Sparse Zero-Skipping Accelerator** | Exploiting ReLU sparsity (`70.1%` zeros), zero-cycle prefetch, timing closure, and lossless codec hardware | **333.7 ms/img** (`233 ms` FPGA, **`0.57 J/img`**, `75 MHz`, 100% lossless) |

---

## 2. Term Project Progression (`v0 → v1 → v2 → v3`)

Extending Lab 7's dense accelerator (`v0`), the Term Project systematically profiles activation sparsity across 1,000 images and implements lossless zero-skipping, critical-path timing optimization, and standalone lossless compression codecs:

| Version | Design Change | Clock / WNS | LUT (%) | BRAM (%) | Power | ZedBoard Total | FPGA Conv | Energy/img |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`v0`** | Lab 7 Dense 4-PE Output-Stationary Baseline | `50 MHz` / `+4.035 ns` | `8.04%` (`4,275`) | `48.57%` (`68`) | `1.694 W` | `719.0 ms` (`1.00×`) | `655.0 ms` | `1.218 J` |
| **`v1`** | 1-bit Bitmask BRAM + 0-Cycle Prefetch Zero-Skipping | `50 MHz` / `+0.002 ns` | `8.95%` (`4,764`) | `54.29%` (`76`) | `1.699 W` | `500.7 ms` (`1.44×`) | `386.7 ms` (`1.69×`) | `0.851 J` (`-30.1%`) |
| **`v2`** | Timing Diet (Parallel Row-Base + Flat 5b Enc) + `75 MHz` | **`75 MHz`** / **`+0.378 ns`** | `9.30%` (`4,948`) | `54.29%` (`76`) | `1.714 W` | **`333.7 ms` (`2.15×`)** | **`233.3 ms` (`2.81×`)** | **`0.572 J` (`-53.0%`)** |
| **`v3`** | Standalone Codec RTL: Eyeriss `k=4` RLC vs. `1-bit Bitmask` (OOC) | `100 MHz` (`298 / 274 MHz` Fmax) | `0.07% / 0.08%` (`36 / 43`) | `0%` (`0`) | `0.103 W` | — | — | Conv2 worst: `66.4 KB` vs. **`55.7 KB`** (`<64 KB`) |

- Full build/run guide & file map: [`term_project/README.md`](term_project/README.md)
- Detailed versioned engineering log: [`term_project/EXPERIMENT_LOG.md`](term_project/EXPERIMENT_LOG.md)
- Visual Slide Decks: [English PDF (11p)](term_project/docs/CPRE4870_Term_Project_Slides_EN.pdf) | [Korean PDF (12p)](term_project/docs/CPRE4870_Term_Project_Slides_KR.pdf)

---

## 3. Core Engineering Lessons Learned

1. **Compute vs. Data Movement (Labs 5 & 7)**: Moving data word-by-word over AXI-FIFO (`29,033 ms`) is 21× slower than running on ARM CPU alone. High-throughput ML hardware requires burst DMA (`AXI CDMA`) and on-chip `BRAM` data reuse (`719 ms`).
2. **Quantization Enables Hardware Efficiency (Lab 4)**: INT8 cuts memory footprint by 4× with zero accuracy loss (`23.2% → 24.2%`), making on-chip BRAM buffering feasible on a resource-constrained Zynq-7020.
3. **Co-Designing Sparsity with Dataflow (Term Project `v1` & `v3`)**: ReLU creates `70.1%` MAC-weighted activation sparsity. Because Lab 7 uses Output-Stationary 1→4 broadcast, skipping one zero activation skips 4 MACs simultaneously with 0% load imbalance. Across 1,000 images, `1-bit Bitmask` beats Eyeriss `k=4` RLC on worst-case buffer safety (`55.7 KB < 64 KB` = 2× Conv2 BRAM reduction) and supports `O(1)` zero-skipping at only `43 LUTs (0.08%)`.
4. **Timing Closure & Amdahl's Law on Real Silicon (Term Project `v2`)**: Adding zero-skipping initially pushed timing slack to `+0.002 ns` (`27` logic levels) at `50 MHz`. Pre-computing strides, running row-base tracking in parallel, and flattening the priority encoder reclaimed `~6.1 ns`, unlocking a clean `75 MHz` clock (`+0.378 ns` WNS, 0 timing failures).

---

## 4. Repository Structure

```text
cpre487lab1-7/
├── README.md                  # This overview (Lab 1–7 + Term Project roadmap)
├── lab2/                      # C++ FP32 CNN inference framework (ARM baseline)
├── lab3/                      # VHDL 8-bit MAC IP (staged_mac, piped_mac) + testbenches
├── lab4/                      # INT8/INT4/INT2 quantization study (1,000-image eval)
├── lab5/                      # ARM INT8 vs. AXI-FIFO hardware offload benchmark
├── lab6/                      # Loop tiling & multi-threaded SIMD CPU optimization
├── lab7/                      # AXI CDMA + 4-PE Output-Stationary FPGA accelerator (v0)
├── reports/                   # Lab 3–7 report drafts & figures
└── term_project/              # Sparse zero-skipping & lossless compression accelerator (v1–v3)
    ├── analysis/              # 1,000-image sparsity & compression DSE profiler
    ├── hw/                    # VHDL RTL (bitmask_bram, index_gen, v3 codecs) + Vivado Tcl
    ├── sw/                    # ZedBoard C++ driver (MLP.h, Lab7Accel.h, ML.cpp) + Vitis scripts
    ├── results/               # 15 Vivado Post-Impl reports (v0, v1, v2, v3)
    └── docs/                  # Visual slides (EN/KR PNGs + merged PDFs) & proposal
```
