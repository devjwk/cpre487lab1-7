# CprE 487/587 – Lab 4 Final Report (Team 06 – Jongwoo Kim)

---

## 3.1 Estimate the Memory Size Needed to Store the TinyImageNet Parameters

I inspected the model and found **769,376 weights** and **840 biases**, totaling **770,216 parameters**. Assuming parameters are bit-packed at the selected precision and $1\text{ KB} = 1{,}000\text{ bytes}$:

- **FP32**: $770{,}216 \times (32 / 8) = 3{,}080{,}864\text{ bytes}$ ($3{,}080.864\text{ KB}$)
- **INT8**: $770{,}216 \times (8 / 8) = 770{,}216\text{ bytes}$ ($770.216\text{ KB}$)
- **INT2**: $770{,}216 \times (2 / 8) = 192{,}554\text{ bytes}$ ($192.554\text{ KB}$)

### Max Quantization Level Fitting Within 1,000 KB of Overall Memory

| Precision | Bits per Parameter | Theoretical Packed Size (bytes) | Size (KB) | Fits within 1,000 KB? |
| :--- | :---: | :---: | :---: | :---: |
| FP32 | 32 | 3,080,864 | 3,080.864 | No |
| INT16 | 16 | 1,540,432 | 1,540.432 | No |
| **INT8** | **8** | **770,216** | **770.216** | **Yes** |
| INT4 | 4 | 385,108 | 385.108 | Yes |
| INT2 | 2 | 192,554 | 192.554 | Yes |
| INT1 | 1 | 96,277 | 96.277 | Yes |

*Table 1. Model Parameter Memory at Different Precisions*

As shown in Table 1, **INT8** is the highest quantization level that fits within 1,000 KB for parameter storage (770.216 KB).

### Other Memory Types Needed for Inference & Impact of Quantization
Yes—inference also requires memory for the **input image** and **intermediate activations** (since each layer's output serves as the next layer's input). Quantizing activations reduces this memory proportionally. For the largest activation tensor in our model (`conv2d` output: $60 \times 60 \times 32 = 115{,}200$ values):
- **FP32**: $460.8\text{ KB}$
- **INT8**: $115.2\text{ KB}$ (**75.0% reduction**)
- **INT4**: $57.6\text{ KB}$ (**87.5% reduction**)
- **INT2**: $28.8\text{ KB}$ (**93.75% reduction**)

---

## 3.2 Weight Distribution Histograms & Min-Max Values

*(Insert Figure 1: FP32 Weight Distributions by Layer — `lab4/util/weight_histograms.png`)*

- **Observations**: Most weights are tightly concentrated near zero with sparse tails extending toward the min/max bounds. **The weights are not uniformly distributed**; they follow an approximately zero-centered, bell-shaped distribution.

| Layer | Weight Min | Weight Max | Bias Min | Bias Max |
| :--- | :---: | :---: | :---: | :---: |
| `conv2d` | -0.302879 | 0.234254 | -0.057268 | 0.097612 |
| `conv2d_1` | -0.486778 | 0.382551 | -0.070180 | 0.095580 |
| `conv2d_2` | -0.692378 | 0.324826 | -0.209900 | 0.152339 |
| `conv2d_3` | -0.541547 | 0.362909 | -0.295808 | 0.102229 |
| `conv2d_4` | -0.536679 | 0.362402 | -0.317999 | 0.180665 |
| `conv2d_5` | -0.510655 | 0.468192 | -0.136140 | 0.212835 |
| `dense` | -0.557585 | 0.512802 | -0.179310 | 0.182238 |
| `dense_1` | -1.324119 | 0.366575 | -0.239749 | 0.163579 |

*Table 2. Minimum and Maximum Weight and Bias Values by Layer*

---

## 3.3 Activation Min-Max Across 1,000 Random Training Images

| Layer | Activation Min | Activation Max |
| :--- | :---: | :---: |
| `conv2d` | 0.000000 | 1.709803 |
| `conv2d_1` | 0.000000 | 3.952060 |
| `max_pooling2d` | 0.000000 | 3.952060 |
| `conv2d_2` | 0.000000 | 2.921465 |
| `conv2d_3` | 0.000000 | 4.107682 |
| `max_pooling2d_1` | 0.000000 | 4.107682 |
| `conv2d_4` | 0.000000 | 5.769876 |
| `conv2d_5` | 0.000000 | 8.912045 |
| `max_pooling2d_2` | 0.000000 | 8.912045 |
| `flatten` | 0.000000 | 8.912045 |
| `dense` | 0.000000 | 21.451197 |
| `dense_1` | $5.01 \times 10^{-18}$ | 0.999929 |

*Table 3. Activation Min-Max Values Across 1,000 Training Images*

---

## 4 & 5.3 Linear Quantization Implementation & Output Channel Visualization

I implemented configurable 8-bit, 4-bit, and 2-bit post-training linear quantization in the C++ framework (`lab4/src/ML.cpp`, `Convolutional.cpp`, `Dense.h`, `MaxPooling.h`), keeping `int32` accumulation, ReLU aware of `zero_point`, integer-only MaxPooling, and dequantized FP32 Softmax.

### Output Feature Map Visualization Across Quantization Levels (`conv1`, Channel 0, `image_0`)
*(Insert Figure 2: `lab4/util/conv1_ch0_quantization_comparison.png`)*

| Precision | Shape | Min | Max | Mean | Non-Zero Pixels (%) |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **FP32 (32-bit)** | $60 \times 60$ | 0.0000 | 0.3393 | 0.0021 | 3.4% |
| **INT8 (8-bit)** | $60 \times 60$ | 0.0000 | 0.3300 | 0.0021 | 3.1% |
| **INT4 (4-bit)** | $60 \times 60$ | 0.0000 | 0.2395 | 0.0009 | 0.4% |
| **INT2 (2-bit)** | $60 \times 60$ | 0.0000 | 0.0000 | 0.0000 | 0.0% |

*Table 4. Conv1 Channel 0 Activation Statistics Across Quantization Levels*

**Observed Differences Across Levels**:
- **FP32 vs. INT8**: Visually nearly indistinguishable—all spatial edge activations, peak locations, and mean intensity (`0.0021`) are faithfully preserved (`max 0.3393` vs. `0.3300`).
- **INT4**: Coarse step sizes (`[-7, +7]`) quantize smaller weights and weaker feature responses down to zero, so only the strongest peak pixels survive (`0.4%` nonzero) and peak amplitude drops to `0.2395`.
- **INT2**: With only 3 signed quantization levels (`{-1, 0, +1}`), almost all bell-shaped weights near zero collapse to `0`, causing the entire channel to vanish after ReLU (`0.0%` nonzero).

---

## 6. Thorough Evaluation

### 6.1 4×4 Summary Comparison Table

| Implementation | On-Disk Storage (Actual / Packed) | Min Inference RAM (Model + Ping-Pong Buffers) | Latency (Host Avg / ZedBoard) | 1,000-Image Accuracy (Top-1 / Top-10) |
| :--- | :---: | :---: | :---: | :---: |
| **FP32 (32-bit)** | `3,080.86 KB` / `3,080.86 KB` | `3,943.07 KB` | `113.65 ms` / `2,175.87 ms` | **23.2%** / **60.7%** |
| **INT8 (8-bit)** | `773.27 KB` / `772.74 KB` | `988.29 KB` | **`46.63 ms`** / `[TODO]` | **24.2%** / **60.9%** |
| **INT4 (4-bit)** | `773.27 KB` / `388.05 KB` | `988.29 KB` (`495.8 KB` packed) | `48.72 ms` / `[TODO]` | **5.1%** / **24.3%** |
| **INT2 (2-bit)** | `773.28 KB` / `195.70 KB` | `988.29 KB` (`249.6 KB` packed) | `47.29 ms` / `[TODO]` | **0.7%** / **5.2%** |

*Table 5. 4×4 Evaluation Matrix Across Storage, Memory, Latency, and Accuracy*

---

### 6.2 On-Disk Storage: Formula vs. Actual Filesystem Size

- **Formula (Weights in $b$-bit + Biases in `int32` for quantized models, or all `fp32`)**:
  - **FP32**: $(769{,}376 + 840) \times 4\text{ B} = \mathbf{3{,}080{,}864\text{ bytes}}$ (`3,080.864 KB`).
  - **INT8 (Weights `int8`, Biases `int32`)**: $769{,}376 \times 1\text{ B} + 840 \times 4\text{ B} = 769{,}376 + 3{,}360 = \mathbf{772{,}736\text{ bytes}}$ (`772.736 KB`).
  - **INT4 (Theoretical Bit-Packed Weights + `int32` Biases)**: $769{,}376 \times 0.5\text{ B} + 3{,}360\text{ B} = \mathbf{388{,}048\text{ bytes}}$ (`388.048 KB`).
  - **INT2 (Theoretical Bit-Packed Weights + `int32` Biases)**: $769{,}376 \times 0.25\text{ B} + 3{,}360\text{ B} = \mathbf{195{,}704\text{ bytes}}$ (`195.704 KB`).
- **Actual Filesystem Measurements (`lab4/data/model*`)**:
  - `data/model` (FP32): **`3,080,864 bytes`** (16 `.bin` files) — **exact match** to formula.
  - `data/model_int8`: **`773,269 bytes`** (`772,736 bytes` in 16 `.bin` files + `533 bytes` in `quant_params.txt`) — **exact match** to formula.
  - `data/model_int4`: **`773,271 bytes`** (`772,736 bytes` `.bin` + `535 bytes` `quant_params.txt`).
  - `data/model_int2`: **`773,281 bytes`** (`772,736 bytes` `.bin` + `545 bytes` `quant_params.txt`).
  - **Why INT4/INT2 match INT8 on disk**: In our C++ implementation, 4-bit and 2-bit quantized weights are stored unpacked in `int8_t` (1 byte per element) so the same C++ `LayerData` loader and MAC loops run without bit-unpacking overhead; packing 2 weights/byte (INT4) or 4 weights/byte (INT2) would achieve the theoretical `388 KB` and `196 KB` disk sizes.

---

### 6.3 Minimum RAM Required for End-to-End Inference

To run end-to-end inference with minimal RAM, a layer only needs (1) model parameters resident in memory (or streamed layer-by-layer) and (2) **two ping-pong activation buffers** sized to hold the largest consecutive `(input, output)` activation pair in the network.

The largest consecutive activation pair occurs at **Conv2 (`conv2d_1`)**:
- Input (`conv2d` output): $60 \times 60 \times 32 = 115{,}200$ elements
- Output (`conv2d_1` output): $56 \times 56 \times 32 = 100{,}352$ elements
- Combined peak live activations $= 115{,}200 + 100{,}352 = \mathbf{215{,}552\text{ elements}}$.

Adding full resident model parameters + peak ping-pong activations:
- **FP32**: $3{,}080{,}864 + (215{,}552 \times 4) = 3{,}080{,}864 + 862{,}208 = \mathbf{3{,}943{,}072\text{ bytes}}$ (`3,943.07 KB` $\approx 3.94\text{ MB}$).
- **INT8 (and unpacked INT4/INT2)**: $772{,}736 + (215{,}552 \times 1) = 772{,}736 + 215{,}552 = \mathbf{988{,}288\text{ bytes}}$ (`988.29 KB` — **fits under 1 MB!**).
- **Bit-Packed INT4**: $388{,}048 + (215{,}552 \times 0.5) = \mathbf{495{,}824\text{ bytes}}$ (`495.82 KB`).
- **Bit-Packed INT2**: $195{,}704 + (215{,}552 \times 0.25) = \mathbf{249{,}592\text{ bytes}}$ (`249.59 KB`).

*(Note: If weights are streamed from flash/SD card one layer at a time, only the largest single weight tensor `dense` = `524,288` weights plus `215,552` activations is needed simultaneously.)*

---

### 6.4 Inference Latency Analysis

- **Measured Host Latency (`-O3`, `lab4/build/ml`)**:
  - **FP32**: `image_0: 114.10 ms`, `image_1: 113.96 ms`, `image_2: 112.89 ms` (avg **`113.65 ms`**).
  - **INT8**: `image_0: 68.97 ms` (cold cache), `image_1: 46.31 ms`, `image_2: 46.94 ms` (warm avg **`46.63 ms`** — **`2.44×` faster than FP32**).
  - **INT4**: `image_0: 48.78 ms`, `image_1: 48.83 ms`, `image_2: 48.54 ms` (avg **`48.72 ms`**).
  - **INT2**: `image_0: 47.53 ms`, `image_1: 47.19 ms`, `image_2: 47.15 ms` (avg **`47.29 ms`**).
- **Is latency identical for every image? Why or why not?**
  - The number of arithmetic operations is **identical** for every image because every layer has fixed dense tensor dimensions. However, small run-to-run variations (e.g., `68.97 ms` on cold-cache `image_0` vs. `46.31 ms` on warm-cache `image_1`) occur due to **CPU cache warm-up, OS background scheduling, and dynamic CPU frequency scaling**.
- **Fastest implementation & why INT8/INT4/INT2 have nearly identical speed**:
  - **INT8 (`46.63 ms`)** was fastest (`2.44×` faster than FP32) because 1-byte `int8` weights and activations reduce memory traffic by $4\times$ and keep much more of the working set inside L1/L2 cache.
  - **INT4 (`48.72 ms`) and INT2 (`47.29 ms`)** run at essentially the same speed as INT8 because standard CPUs do not have native 4-bit or 2-bit scalar registers/ALU instructions—all three execute on `int8_t` arrays and `int32_t` accumulators.

---

### 6.5 1,000-Image Validation Accuracy Comparison

Evaluated across all 1,000 TinyImageNet validation images (`lab4/data/validation/`, 200 classes; random guess baseline = `0.5%` Top-1, `5.0%` Top-10):

| Precision | Top-1 Correct | Top-1 Accuracy (%) | Top-10 Correct | Top-10 Accuracy (%) |
| :--- | :---: | :---: | :---: | :---: |
| **FP32 (Baseline)** | 232 / 1,000 | **23.2%** | 607 / 1,000 | **60.7%** |
| **INT8** | 242 / 1,000 | **24.2%** | 609 / 1,000 | **60.9%** |
| **INT4** | 51 / 1,000 | **5.1%** | 243 / 1,000 | **24.3%** |
| **INT2** | 7 / 1,000 | **0.7%** | 52 / 1,000 | **5.2%** |

*Table 6. 1,000-Image Validation Set Accuracy Across Quantization Levels*

**Reasons for Observed Differences**:
- **INT8 (`24.2%` Top-1 / `60.9%` Top-10)**: With 255 discrete levels (`[-128, 127]`), quantization step size is small enough to preserve the bell-shaped weight and activation distributions almost losslessly (the slight +1.0% Top-1 difference over FP32 is normal quantization-noise variance on borderline Top-1 predictions).
- **INT4 (`5.1%` Top-1 / `24.3%` Top-10)**: With only 15 levels (`[-7, 7]`), post-training linear quantization loses fine resolution around zero (where most weights live), degrading accuracy noticeably, though still ~10× above random chance for Top-1 and ~5× above random chance for Top-10.
- **INT2 (`0.7%` Top-1 / `5.2%` Top-10)**: With only 3 signed levels (`{-1, 0, +1}`), uniform linear quantization rounds nearly all weights near zero to `0`, causing feature maps to collapse (as seen in Figure 2) and accuracy to fall to the 200-class random-guessing floor (`0.5%` / `5.0%`). Recovering 2-bit accuracy would require quantization-aware training (QAT) rather than post-training quantization.

---

### 6.6 Converting FP32 Dequantization Division to `int32` Fixed-Point Integer Arithmetic

In software dequantization/requantization, converting an `int32` accumulator $A$ to the next layer's `int8` activation requires multiplying by a real scalar constant $M = \frac{S_{\text{next}}}{S_i \cdot S_w}$ (equivalent to dividing by $S_i \cdot S_w$ and multiplying by $S_{\text{next}}$). Hardware accelerators without an FP32 divider/multiplier can eliminate floating-point arithmetic completely using **fixed-point scaling via integer multiplication and arithmetic right-shift** (Jacob et al., 2018 — *Quantization and Training of Neural Networks for Efficient Integer-Arithmetic-Only Inference*):

1. Express the real multiplier $M \in (0, 1)$ in normalized fixed-point form:
   $$M \approx \frac{M_0}{2^{32}} \quad \text{or} \quad M = 2^{-n} M_0, \quad M_0 \in [2^{30}, 2^{31}-1]$$
   where $M_0 = \text{round}(M \cdot 2^{32})$ (or $M \cdot 2^{31+n}$) is a precomputed **32-bit integer constant** computed once offline.
2. At runtime in hardware, compute the requantized output using only a **single 32×32 integer multiply (64-bit product)** followed by a **constant bit-shift** (free in hardware wiring), optional ReLU, integer addition of `zero_point`, and clamping:
   $$y_{\text{int8}} = \text{clamp}_{[-128, 127]}\!\left(\left(\frac{\text{ReLU}(A) \cdot M_0}{2^{32}}\right) + z_{\text{next}}\right) = \text{clamp}_{[-128, 127]}\!\left(\left((\text{ReLU}(A) \cdot M_0) \gg 32\right) + z_{\text{next}}\right)$$

This removes all FP32 division and floating-point hardware while matching FP32 scaling to within $< 10^{-9}$ precision—and is the exact integer-only requantization architecture used in our Lab 7 `dequantization.vhd` hardware pipeline.
