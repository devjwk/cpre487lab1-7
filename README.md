<div align="center">

<!-- SHARP-CORNERED SLIDE-STYLE BADGE HEADER -->
<p>
  <img src="https://img.shields.io/badge/CPRE_4870-HARDWARE_DESIGN_FOR_ML-B91C1C?style=flat-square&logoColor=white" alt="CPRE 4870"/>
  <img src="https://img.shields.io/badge/PLATFORM-ZEDBOARD_ZYNQ--7020-1E293B?style=flat-square" alt="ZedBoard"/>
  <img src="https://img.shields.io/badge/TEAM_06-JONGWOO_KIM-475569?style=flat-square" alt="Team 06"/>
</p>

# Hardware Design for Machine Learning
### From Bare-Metal ARM FP32 (`2,176 ms`) to a Sparse 75 MHz FPGA Accelerator (`334 ms`)

<p>
  <img src="https://img.shields.io/badge/TOTAL_SPEEDUP-6.5x_vs_Lab_2-B91C1C?style=flat-square" alt="6.5x Speedup"/>
  <img src="https://img.shields.io/badge/FPGA_SPEEDUP-2.81x_vs_Lab_7-991B1B?style=flat-square" alt="2.81x FPGA"/>
  <img src="https://img.shields.io/badge/ENERGY_SAVED--53.0%25_(0.57_J)-1E293B?style=flat-square" alt="-53% Energy"/>
  <img src="https://img.shields.io/badge/TIMING-75_MHz_(+0.378_ns)-334155?style=flat-square" alt="75 MHz"/>
  <img src="https://img.shields.io/badge/ACCURACY-100%25_LOSSLESS-7F1D1D?style=flat-square" alt="Lossless"/>
</p>

<p>
  <strong>Language:</strong>
  &nbsp;<strong>🇺🇸 English (README.md)</strong>
  &nbsp;|&nbsp;
  <a href="README_KR.md">🇰🇷 한국어 (README_KR.md)</a>
  &nbsp;|&nbsp;
  <a href="term_project/docs/CPRE4870_Term_Project_Slides_EN.pdf">📄 Full Slide Deck PDF (EN)</a>
  &nbsp;|&nbsp;
  <a href="term_project/docs/CPRE4870_Term_Project_Slides_KR.pdf">📄 전체 슬라이드 PDF (KR)</a>
</p>

</div>

---

> [!IMPORTANT]
> **One-Sentence Summary** — Across Labs 1–7 and the Term Project (`v0 → v1 → v2 → v3`), this repository builds a complete CNN inference system on a Digilent ZedBoard (Zynq-7020), cutting real hardware inference latency by **6.5×** (`2,176 → 334 ms/img`) and energy by **53%** (`1.22 → 0.57 J/img`) with **zero accuracy loss**.

---

## 01 · Semester Roadmap — How Every Lab Solves the Previous Bottleneck

![Full Repository Overview — Lab 1 to Term Project v3](term_project/docs/slide_repo_lab1_to_term.png)

```mermaid
flowchart LR
    L1["Lab 1: TF GPU<br/>99.6% MACs in Conv"] --> L2["Lab 2: ARM FP32<br/>2,176 ms baseline"]
    L2 --> L3["Lab 3: VHDL MAC<br/>8-bit IP + ILA"]
    L3 --> L4["Lab 4: INT8 Quant<br/>4x smaller, 24.2%"]
    L4 --> L5["Lab 5: AXI-FIFO<br/>29,033 ms I/O wall!"]
    L5 --> L6["Lab 6: Tiling/SIMD<br/>Data reuse lesson"]
    L6 --> L7["Lab 7 (v0): FPGA<br/>CDMA+4PE = 719 ms"]
    L7 --> TP["Term Project (v1-v3)<br/>Zero-Skip+75M = 334 ms"]

    style L1 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L2 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L3 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L4 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L5 fill:#FEF2F2,stroke:#B91C1C,color:#7F1D1D
    style L6 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L7 fill:#1E293B,stroke:#1E293B,color:#FFFFFF
    style TP fill:#B91C1C,stroke:#7F1D1D,color:#FFFFFF
```

### What Each Lab Built & What It Teaches

| Phase | Folder | Problem Faced | What We Built | Core ML-Hardware Lesson | Measured Result |
| :--- | :---: | :--- | :--- | :--- | :--- |
| **Lab 1** | *(pre-repo)* | Where does CNN compute go? | TensorFlow GPU layer & MAC profiler | Profiling before optimizing: `Conv1–6` dominates compute | `Conv1–6` = **99.6%** MACs (`56.8 ms` online) |
| **Lab 2** | [`lab2/`](lab2/) | Need an embedded CPU baseline | Bare-metal C++ FP32 CNN engine on ARM | Embedded memory layout & reference verification | **2,176 ms/img** on ZedBoard ARM |
| **Lab 3** | [`lab3/`](lab3/) | Need custom FPGA compute unit | VHDL 8-bit `staged_mac` & `piped_mac` IP | Pipelining, AXI-Stream handshaking, Vivado ILA debug | **7/7** tests PASS on real silicon |
| **Lab 4** | [`lab4/`](lab4/) | FP32 weights/activations too big | Post-training INT8 / INT4 / INT2 study (1K imgs) | Bit-width vs. accuracy (`Q = round(x/S) + Z`) | FP32 `23.2%` → **INT8 `24.2%`** (4× smaller) |
| **Lab 5** | [`lab5/`](lab5/) | Can we just stream MACs over FIFO? | ARM INT8 vs. AXI-FIFO HW MAC offload | **I/O Bottleneck**: word-by-word CPU-FPGA transfer fails | SW **1,372 ms** vs. FIFO **29,033 ms** |
| **Lab 6** | [`lab6/`](lab6/) | How to maximize data reuse? | Loop tiling, cache blocking & 16-thread SIMD | Locality & parallel scaling across memory hierarchy | ARM **2,122 ms** \| Linux 16T **3.46 ms** (`29.1×`) |
| **Lab 7 (`v0`)** | [`lab7/`](lab7/) | How to feed FPGA without I/O stall? | **AXI CDMA + On-Chip BRAM + 4-PE OS FPGA** | Output-Stationary 1→4 broadcast + burst DMA | **719.0 ms** (`655 ms` FPGA, `1.22 J`, `23.8%`) |
| **Term (`v1–v3`)** | [`term_project/`](term_project/) | **70.1%** of Lab 7 MACs multiply by 0! | **Bitmask Zero-Skip + 75 MHz + Codec RTL** | Co-designing sparsity, timing closure & lossless compression | **333.7 ms** (`233 ms` FPGA, **`0.57 J`**) |

---

## 02 · Term Project Visual Walkthrough (`v0 → v1 → v2 → v3`)

Each iteration follows a strict hardware engineering loop: **Profile → Model → Build RTL → Measure on Real ZedBoard → Find Next Bottleneck**.

### Iteration 0 & 1 — The Hidden Waste & 1,000-Image Sparsity DSE

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter0_story.png" alt="Iter 0 Story" width="100%"/>
      <p><strong>Iter 0 — Starting Point (Lab 7 v0):</strong> Lab 7 runs all 131M MACs blindly in <code>655 ms</code>. Because ReLU zeros out most activations, <strong>70.1% of all multiplications are wasted on zeros</strong>.</p>
    </td>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter1_dse.png" alt="Iter 1 DSE" width="100%"/>
      <p><strong>Iter 1 — 1,000-Image Profiling:</strong> Across 1,000 images, <code>1-bit Bitmask</code> is the <em>only</em> codec whose worst-case Conv2 buffer stays under <code>64 KB</code> (<code>55.7 KB</code> vs. RLC-4 <code>66.4 KB</code>) while enabling <code>O(1)</code> zero-skipping.</p>
    </td>
  </tr>
</table>

### Iteration 2 (`v1`) — 0-Cycle Prefetch Zero-Skipping on Real ZedBoard

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter2_design.png" alt="Iter 2 Design" width="100%"/>
      <p><strong>Hardware Architecture (v1):</strong> Added dual-bank <code>bitmask_bram.vhd</code> (8 BRAM36) + 0-cycle next-address prefetch in <code>index_gen.vhd</code> + lossless <code>(in_q - zi) * w_q</code> MAC — with <strong>zero external port changes</strong>.</p>
    </td>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter2_results.png" alt="Iter 2 Results" width="100%"/>
      <p><strong>ZedBoard Result (v1 @ 50 MHz):</strong> Skipped <strong>68.8%</strong> of MACs → FPGA time cut 41% (<code>655 → 387 ms</code>), energy cut 30% (<code>1.22 → 0.85 J</code>), exact 3/3 match. <em>New bottleneck found:</em> WNS hit <code>+0.002 ns</code>!</p>
    </td>
  </tr>
</table>

### Iteration 3 (`v2`) & Iteration 4 (`v3`) — Timing Diet (`75 MHz`) & Lossless Codec RTL

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter3_timing.png" alt="Iter 3 Timing" width="100%"/>
      <p><strong>Iter 3 (v2 @ 75 MHz):</strong> Replaced chained address math with parallel <code>r_row_base</code> + flat 5-bit priority encoder (<code>~6.1 ns</code> saved). Cleanly closed <strong>75 MHz (<code>+0.378 ns</code> WNS)</strong> → <strong>333.7 ms total / 233.3 ms FPGA (2.81×) / 0.57 J (-53%)</strong>.</p>
    </td>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter4_compression.png" alt="Iter 4 Codec RTL" width="100%"/>
      <p><strong>Iter 4 (v3 Codec RTL):</strong> Synthesized standalone Eyeriss <code>k=4</code> RLC vs. <code>1-bit Bitmask</code> encoders/decoders @ 100 MHz OOC. Bitmask takes just <strong>43 LUTs (0.08%)</strong>, runs at <strong>274 MHz</strong>, and proves <strong>2× Conv2 BRAM reduction</strong>.</p>
    </td>
  </tr>
</table>

---

## 03 · Final Verified Metrics (`v0 → v1 → v2 → v3`)

| Version | Architecture | Clock / WNS | LUT (%) | BRAM (%) | Power | ZedBoard Total | FPGA Conv | Energy/img | Accuracy |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`v0`** | Lab 7 Dense 4-PE OS | `50 MHz` / `+4.035 ns` | `8.04%` (`4,275`) | `48.57%` (`68`) | `1.694 W` | `719.0 ms` (`1.00×`) | `655.0 ms` | `1.218 J` | `23.8%` Top-1 |
| **`v1`** | 1-bit Bitmask + 0-Cyc Skip | `50 MHz` / `+0.002 ns` | `8.95%` (`4,764`) | `54.29%` (`76`) | `1.699 W` | `500.7 ms` (`1.44×`) | `386.7 ms` (`1.69×`) | `0.851 J` (`-30.1%`) | Exact 3/3 |
| **`v2`** | **Timing Diet + 75 MHz** | **`75 MHz`** / **`+0.378 ns`** | `9.30%` (`4,948`) | `54.29%` (`76`) | `1.714 W` | **`333.7 ms` (`2.15×`)** | **`233.3 ms` (`2.81×`)** | **`0.572 J` (`-53.0%`)** | **Exact 3/3** |
| **`v3`** | RLC-4 vs. Bitmask Codec | `100 MHz` (`298 / 274 MHz`) | `0.07% / 0.08%` (`36 / 43`) | `0%` (`0`) | `0.103 W` | — | — | Conv2 worst: `66.4` vs. **`55.7 KB`** | **Lossless** |

---

## 04 · Deep-Dive Summary Slides (Click to Expand)

<details>
<summary><strong>View 4 Executive Summary Slides (Logic Flow · Predicted vs. Measured · Pros & Cons · Code Story)</strong></summary>
<br/>
<table>
  <tr>
    <td width="50%"><img src="term_project/docs/slide_summary_1_logic.png" alt="Summary 1 Logic" width="100%"/></td>
    <td width="50%"><img src="term_project/docs/slide_summary_2_pred_vs_real.png" alt="Summary 2 Pred vs Real" width="100%"/></td>
  </tr>
  <tr>
    <td width="50%"><img src="term_project/docs/slide_summary_3_pros_cons.png" alt="Summary 3 Pros Cons" width="100%"/></td>
    <td width="50%"><img src="term_project/docs/slide_summary_4_code_story.png" alt="Summary 4 Code Story" width="100%"/></td>
  </tr>
</table>
</details>

---

## 05 · Repository Directory & Quick Links

| Directory / File | Contents |
| :--- | :--- |
| [`term_project/README.md`](term_project/README.md) | Complete Term Project file map & exact Vivado / Vitis / xsim build commands |
| [`term_project/EXPERIMENT_LOG.md`](term_project/EXPERIMENT_LOG.md) | Full versioned engineering log (`v0 → v1 → v2 → v3`) with raw ZedBoard & Vivado outputs |
| [`term_project/hw/hdl/`](term_project/hw/hdl/) | Modified VHDL accelerator RTL (`bitmask_bram.vhd`, `index_gen.vhd`, `conv_mac.vhd`, `output_storage.vhd`, `compression/`) |
| [`term_project/sw/src/`](term_project/sw/src/) | ZedBoard bare-metal C++ driver (`MLP.h`, `Lab7Accel.h`, `ML.cpp`) |
| [`term_project/results/`](term_project/results/) | 15 Vivado 2020.1 Post-Implementation reports (`v0_baseline/`, `v1_zeroskip/`, `v2_timing/`, `v3_compression/`) |
| [`lab2/`](lab2/) – [`lab7/`](lab7/) | Progressive course labs (FP32 ARM → VHDL MAC → INT8 Quant → AXI-FIFO → Tiling/SIMD → 4-PE FPGA) |
| [`reports/`](reports/) | Lab 3–7 report drafts and supporting figures |
