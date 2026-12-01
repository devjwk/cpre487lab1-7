# Term Project Experiment & Version Tracking Log

Every hardware/software iteration is tracked below with identical test images (`image_0..2` on ZedBoard, 1,000 validation images for accuracy) and Vivado post-implementation PPA reports.

---

## Master Comparison Table (v0 → v3)

| Version | Description | PL Clock (MHz) | WNS (ns) | LUT (%) | FF (%) | BRAM (%) | DSP (%) | Power (W) | ZedBoard Total (ms) | FPGA Conv (ms) | ARM Pre+Tail (ms) | Top-1 / Top-10 | Speedup vs v0 |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **v0** | **Lab 7 Baseline** (4-PE OS, 50 MHz, `std::lround` preproc) | 50.0 | +4.035 | 8.04% | 3.97% | 48.57% | 1.82% | 1.694 | **719.0** | 655.0 | 51.0 + 13.0 | 23.8% / 59.3% | **1.00×** |
| **v1** | Pipeline + Clock Boost (`100 MHz`) + Fast Fixed-Point Preproc | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` |
| **v2** | Hardware Input Zero-Skipping (`in_q == zi` cycle skip) | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` |
| **v3** | Lightweight Bitmask / RLE Compression + Zero-Skipping | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` | `[TBD]` |

---

## Detailed Change Log

### v0 — Verified Lab 7 Baseline (2026-11-30)
- **Hardware**: `conv_accelerator_bd_wrapper` (4 parallel 2-stage `conv_mac`, multiplier-free `index_gen`, 2-stage `dequantization`, 3-state RMW `output_storage` + 2×2 MaxPooling).
- **Software**: `MLP.h` (D-cache flush/invalidate CDMA) + `Lab7Accel.h` (ping-pong filter DMA + activation BRAM swap).
- **Verified Metrics**:
  - `MEMCHECK` 100% PASS; `image_0/1/2` predicted classes `170, 106, 128` (100% match with ARM INT8).
  - `655.0 ms` FPGA Conv vs `655.1 ms` ideal floor (`99.98%` compute efficiency at 50 MHz).
  - Identified bottlenecks for Term Project: (1) 50 MHz PL clock, (2) 51 ms ARM `std::lround` preprocessing, (3) 48.57% BRAM usage, (4) wasted MAC cycles on ReLU-zero activations.

### Phase 1 — Sparsity & Compression Profiling (In Progress)
- Tool: `final_project/analysis/profile_sparsity.cpp`
- Output: `final_project/analysis/sparsity_profile.csv`
- Goal: Measure exact per-layer zero-point activation sparsity, weight sparsity, RLE/Bitmask compression ratio, and theoretical cycle reduction before modifying RTL.
