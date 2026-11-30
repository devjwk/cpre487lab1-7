# CprE 487/587 — Lab 4 Report Draft (Team 06)

**Author**: Jongwoo Kim (Team 06)  
**Measurement Environment**: ISU Lab Remote Linux PC (`g++ -O3`, 1,000 TinyImageNet validation images)  

---

## 3.1 Estimate the memory size needed to store the TinyImageNet parameters

I checked the model and found 769,376 weights and 840 biases, totaling 770,216 parameters. I assumed that weights and biases are packed using the selected bit width and that 1 KB = 1,000 bytes.

- FP32: `770,216 × (32 / 8) = 3,080,864 bytes`
- INT8: `770,216 × (8 / 8) = 770,216 bytes`
- INT2: `770,216 × (2 / 8) = 192,554 bytes`

### Which is the max quantization level among 1, 2, 4, 8, 16 bits that would allow the TinyImageNet model to fit on a device with 1,000 KB of overall memory?

#### Table 1. Model Parameter Memory at Different Precisions

| Precision | Bits per parameter | Memory (bytes) | Memory (KB) | Fits within 1,000 KB |
| :---: | :---: | :---: | :---: | :---: |
| FP32 | 32 | 3,080,864 | 3,080.864 | No |
| INT16 | 16 | 1,540,432 | 1,540.432 | No |
| INT8 | 8 | 770,216 | 770.216 | Yes |
| INT4 | 4 | 385,108 | 385.108 | Yes |
| INT2 | 2 | 192,554 | 192.554 | Yes |
| INT1 | 1 | 96,277 | 96.277 | Yes |

I calculated the memory size by multiplying the 770,216 parameters by the bits per parameter and dividing by 8. As shown in Table 1, INT8 is the highest precision that fits within 1,000 KB for parameter storage, requiring 770.216 KB. Even when I add the two largest consecutive intermediate outputs (115.2 KB for `conv2d` and 100.352 KB for `conv2d_1`), the total is about 985.8 KB, which still fits within 1,000 KB. (If biases are kept as INT32 as in Section 4, INT8 parameters take 772.736 KB and INT2 takes 195.704 KB.)

### Are there any other types of memory than the raw model memory that need to be taken into account to enable inference?

Yes, inference also needs memory for the input image and intermediate outputs because each layer's output is used as the next layer's input.

### What impact could quantization have on this memory size (please quantify for your model)?

If intermediate outputs also use fewer bits, quantization reduces their memory size. My first Conv2D output contains 115,200 values, requiring 460.8 KB in FP32, 115.2 KB in INT8, and 28.8 KB in INT2. This reduces its memory size by 75% and 93.75%, respectively.

---

## 3.2 Plot the Histogram of Raw Weights (FP32)

![Figure 1. FP32 Weight Distributions by Layer](../lab4/util/weight_histograms.png)

*Figure 1. FP32 Weight Distributions by Layer*

### What do you observe from the distribution?

Most weight values are concentrated near zero, and fewer values appear toward either end of the range. Across the convolutional layers, the weights stay between about −0.69 and 0.47, while `dense_1` has the widest range down to −1.3241.

### Are the weight values uniformly distributed?

The weights are not uniformly distributed because there are more values near zero than in other parts of the range.

### Show & note the min-max values of both weights and biases.

#### Table 2. Minimum and Maximum Weight and Bias Values by Layer

| Layer | Weight Min | Weight Max | Bias Min | Bias Max |
| :--- | :---: | :---: | :---: | :---: |
| `conv2d` | −0.302879 | 0.234254 | −0.057268 | 0.097612 |
| `conv2d_1` | −0.486778 | 0.382551 | −0.070180 | 0.095580 |
| `conv2d_2` | −0.692378 | 0.324826 | −0.209900 | 0.152339 |
| `conv2d_3` | −0.541547 | 0.362909 | −0.295808 | 0.102229 |
| `conv2d_4` | −0.536679 | 0.362402 | −0.317999 | 0.180665 |
| `conv2d_5` | −0.510655 | 0.468192 | −0.136140 | 0.212835 |
| `dense` | −0.557585 | 0.512802 | −0.179310 | 0.182238 |
| `dense_1` | −1.324119 | 0.366575 | −0.239749 | 0.163579 |

I checked the minimum and maximum values of both weights and biases for each layer and listed them in Table 2.

---

## 3.3 Using a random 1,000 images out of the 100,000 train images, find the overall min-max value of activations for each layer

#### Table 3. Activation Min-Max Values Across 1,000 Training Images

| Layer | Activation Min | Activation Max |
| :--- | :---: | :---: |
| `conv2d` | 0.0 | 1.709803 |
| `conv2d_1` | 0.0 | 3.952060 |
| `max_pooling2d` | 0.0 | 3.952060 |
| `conv2d_2` | 0.0 | 2.921465 |
| `conv2d_3` | 0.0 | 4.107682 |
| `max_pooling2d_1` | 0.0 | 4.107682 |
| `conv2d_4` | 0.0 | 5.769876 |
| `conv2d_5` | 0.0 | 8.912045 |
| `max_pooling2d_2` | 0.0 | 8.912045 |
| `flatten` | 0.0 | 8.912045 |
| `dense` | 0.0 | 21.451197 |
| `dense_1` | 5.01e-18 | 0.999929 |

I randomly selected 1,000 training images and normalized their pixel values to the range [0, 1]. I passed them through the FP32 model and recorded the overall minimum and maximum activation values for each layer, as shown in Table 3. Because the hidden layers use ReLU, their minimum activation is 0.0, while the maximum increases from 1.71 in `conv2d` to 21.45 in `dense`, and `dense_1` stays between 0 and 1 after softmax.

---

## 5.3 Output Channel Visualization Across 32-bit, 8-bit, 4-bit, and 2-bit

![Figure 2. Comparison of conv2d Channel 0 Output on image_0 Across FP32, INT8, INT4, and INT2](../lab4/util/conv1_ch0_quantization_comparison.png)

*Figure 2. Comparison of conv2d Channel 0 Output on image_0 Across FP32, INT8, INT4, and INT2*

Figure 2 shows the same output channel (`conv2d`, channel 0) on the same validation image (`image_0`) across all four implementations. The INT8 output looks almost identical to FP32, keeping the same edges, shapes, and brightness levels. The INT4 output still keeps the main shape and bright regions, but the smooth shading looks blockier because it only has 16 levels. In INT2, most small values collapse near zero, so almost all fine detail disappears and only a few flat regions remain.

---

## 6. A Thorough Evaluation

### 6.1 Summary Comparison Table (Storage, Memory, Latency, and Accuracy)

#### Table 4. Comparison of FP32, INT8, INT4, and INT2 Implementations (Measured on Lab Linux PC)

| Implementation | On-Disk Storage (Apparent / Packed) | Min Inference Memory (In-Code / Packed) | Avg Latency (Lab Linux) | Accuracy (1,000 Val: Top-1 / Top-10) |
| :--- | :---: | :---: | :---: | :---: |
| **FP32** | 3,080.86 KB | 3,943.07 KB | 145.37 ms | 23.2% / 60.7% |
| **INT8** | 773.27 KB (772.74 KB `.bin`) | 988.29 KB | 120.08 ms | 24.2% / 60.9% |
| **INT4** | 773.27 KB (388.05 KB packed) | 988.29 KB (495.82 KB packed) | 121.57 ms | 5.1% / 24.3% |
| **INT2** | 773.28 KB (195.70 KB packed) | 988.29 KB (249.59 KB packed) | 119.08 ms | 0.7% / 5.2% |

### 6.2 On-Disk Storage Comparison

In my C++ framework, each quantized model stores 769,376 weights and 840 INT32 biases (4 bytes each), plus a small `quant_params.txt` file (~533 bytes). Using the formula `Weights × (bits / 8) + 840 × 4`:

- FP32: `770,216 × 4 = 3,080,864 bytes (3,080.86 KB)`
- INT8: `769,376 × 1 + 840 × 4 = 772,736 bytes (772.74 KB) + quant_params.txt = 773,269 bytes`
- INT4 (bit-packed): `769,376 × 0.5 + 840 × 4 = 388,048 bytes (388.05 KB)`
- INT2 (bit-packed): `769,376 × 0.25 + 840 × 4 = 195,704 bytes (195.70 KB)`

On the lab Linux filesystem (`du -sb`), the actual directory sizes are `3,080,882 bytes` for FP32, `773,288 bytes` for INT8, `773,290 bytes` for INT4, and `773,300 bytes` for INT2. FP32 and INT8 match my formula within a few bytes of directory metadata. INT4 and INT2 have the same apparent size as INT8 on disk because my C++ implementation stores each quantized weight as an unpacked 1-byte `int8_t` rather than bit-packing multiple weights into one byte. (In `du -sh`, the lab filesystem reports `3.1M`, `821K`, `561K`, and `73K` because filesystem compression shrinks the many zero values in the INT4 and INT2 files.)

### 6.3 Minimum Memory Required for End-to-End Inference

I assumed that all model parameters stay loaded in memory and that intermediate activations reuse two ping-pong buffers (one for the current layer input and one for the current layer output). The largest pair of consecutive tensors in the network is `conv2d` output (`60 × 60 × 32 = 115,200` values) and `conv2d_1` output (`56 × 56 × 32 = 100,352` values), which totals `215,552` activation values:

- FP32: `3,080,864 + (215,552 × 4) = 3,943,072 bytes (3,943.07 KB)`
- INT8: `772,736 + (215,552 × 1) = 988,288 bytes (988.29 KB)`
- INT4: `988.29 KB` in unpacked `int8_t` code (or `388,048 + 107,776 = 495.82 KB` if bit-packed)
- INT2: `988.29 KB` in unpacked `int8_t` code (or `195,704 + 53,888 = 249.59 KB` if bit-packed)

Using ping-pong buffers avoids storing all 12 layers' outputs at once, and if weights were also streamed one layer at a time, the memory requirement would be even smaller.

### 6.4 Inference Latency Analysis

On the lab Linux machine across `image_0`, `image_1`, and `image_2`, the measured inference times are: FP32 = `146.54`, `144.88`, and `144.68 ms` (avg `145.37 ms`); INT8 = `119.90`, `118.95`, and `121.38 ms` (avg `120.08 ms`); INT4 = `121.32`, `122.32`, and `121.09 ms` (avg `121.57 ms`); and INT2 = `119.56`, `119.20`, and `118.49 ms` (avg `119.08 ms`).

Inference time is almost the same for every image, with only about 1–2 ms of variation. This is expected because the CNN executes the exact same fixed number of MAC operations for every `64 × 64 × 3` input image regardless of pixel values; the small difference comes from OS scheduling and cache warmup.

INT2 (`119.08 ms`) and INT8 (`120.08 ms`) are essentially tied as the fastest implementations, running about 17–18% faster than FP32 (`145.37 ms`). The quantized implementations are faster than FP32 because reading 1-byte `int8_t` weights and activations uses 4× less memory bandwidth and fits better in CPU cache than 4-byte floats. However, INT8, INT4, and INT2 all run at nearly the same speed (`~119–122 ms`) because x86 CPUs do not have native 4-bit or 2-bit integer types, so all three use `int8_t` storage and `int32_t` accumulation in the same C++ loops.

### 6.5 Top-1 and Top-10 Accuracy Across 1,000 Validation Images

Running inference across all 1,000 validation images gave: FP32 = `23.2%` Top-1 (`232/1000`) and `60.7%` Top-10 (`607/1000`); INT8 = `24.2%` Top-1 (`242/1000`) and `60.9%` Top-10 (`609/1000`); INT4 = `5.1%` Top-1 (`51/1000`) and `24.3%` Top-10 (`243/1000`); and INT2 = `0.7%` Top-1 (`7/1000`) and `5.2%` Top-10 (`52/1000`).

INT8 matches FP32 accuracy (and is slightly higher by 1.0% on Top-1 for this subset due to small rounding noise) because 256 signed levels capture the weight and activation ranges well. INT4 stays well above random guessing for 200 classes (`0.5%` Top-1, `5.0%` Top-10), but drops significantly because only 16 levels introduce rounding error that accumulates across 8 layers. INT2 drops to random chance because with only 4 signed levels (−2 to 1), most weights near zero round to zero, causing the final logits to collapse (all three sample images predicted class 0 with `0.005 = 1/200` confidence).

### 6.6 Converting FP32 Dequantization Division to an int32 Non-Float Operation

Yes. Following Jacob et al. (2018), instead of dividing the `int32` accumulator by a floating-point scale (or multiplying by a real scalar `M = S_next / (S_i × S_w)`), we can rewrite the real constant `M` as a fixed-point pair `M = 2^(−n) × M0`, where `M0` is scaled into `[0.5, 1)` and stored as a 31-bit signed integer (`int32`) and `n` is a non-negative integer shift. In integer-only hardware, each `int32` accumulated value is multiplied by `M0` (using a 64-bit intermediate product) and right-shifted by `(31 + n)` bits with rounding, completely removing floating-point division.
