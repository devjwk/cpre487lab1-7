# CprE 4870/5870 – Lab 6 Report (Team 06 – Jongwoo Kim)

## 3.1 Tiling and Memory Access Optimization

### 3.1.1 ZedBoard (Zynq-7020 Dual-Core ARM Cortex-A9) Cache Sizes
- **L1 Instruction Cache**: 32 KB per core (4-way set-associative, 32-byte cache line)
- **L1 Data Cache**: 32 KB per core (4-way set-associative, 32-byte cache line)
- **L2 Unified Cache**: 512 KB shared (8-way set-associative, 32-byte cache line)
- **External Memory**: 512 MB DDR3

### 3.1.2 Identify and Reorder Memory Accesses
- Bottleneck layer: **Conv2** (`60×60×32` input, `5×5×32×32` weights, `56×56×32` output, `80.28M MACs`).
- Reordered loop order from `(p, q, m, r, s, c)` to `(p, q, r, s, c, m)` so output channel `m` is innermost.
- **ZedBoard (10-iter avg)**: `2,270.400 ms` → `2,197.700 ms` (**`1.033×`**).
- **Lab Linux Workstation (i7-12700, `-O3 -march=native`, 100-iter avg)**: `100.627 ms` → `13.939 ms` (**`7.22×`**).
- Figure 1: `lab6/lab6_memory_access_patterns.png`.

### 3.1.3 Cache Tiling (Block Sizes 2, 4, 8, 16, 32)
Verified against golden output on ZedBoard (Cosine Similarity `100%`, max error `8.57e-8`) and Lab Linux PC (`1.19e-7`):

| Implementation / Block Size | ZedBoard (ms) | ZedBoard Speedup | Lab Linux i7-12700 (ms) | Lab Linux Speedup |
| :--- | :---: | :---: | :---: | :---: |
| Naive `(p,q,m,r,s,c)` | 2,270.400 | 1.000× | 100.627 | 1.00× |
| Reordered (`m` inner) | 2,197.700 | 1.033× | 13.939 | 7.22× |
| Tiled — Block Size 2 | 4,578.000 | 0.496× | 178.920 | 0.56× |
| Tiled — Block Size 4 | 2,890.100 | 0.786× | 51.228 | 1.96× |
| Tiled — Block Size 8 | 2,406.200 | 0.944× | 21.992 | 4.58× |
| Tiled — Block Size 16 | 2,176.900 | 1.043× | 18.233 | 5.52× |
| **Tiled — Block Size 32 (Best Tile)** | **2,121.500** | **1.070×** | **12.153** | **8.28×** |

- Figure 2: `lab6/lab6_tiling_latency.png` (dual-panel ZedBoard vs. Lab Linux i7-12700).
- Optimal tile size: **Block Size 32** beats un-tiled reordering on **both** platforms (`2,121.500 ms` on ZedBoard; `12.153 ms` on Lab Linux i7-12700).

## 3.2 Multi-threading (Lab Linux Workstation: Intel Core i7-12700, 12 Cores / 20 Threads, `-O3 -march=native`)
- Implemented using C++ `std::thread` partitioning output rows `p` across threads.
- 100-iter avg: `1T: 11.581 ms`, `2T: 10.720 ms`, `4T: 6.487 ms`, `8T: 4.180 ms`, **`16T: 3.456 ms (29.11×, 289.32 img/s)`**, `32T: 4.107 ms`, `64T: 5.939 ms`.
- Optimal thread count: **16 threads** (largest tested power-of-2 within the 20 hardware threads of the i7-12700 without oversubscription).
- Figure 3: `lab6/lab6_threading_latency.png`.

## 3.3 SIMD Optimization and Assembly Analysis (Lab Linux `-O3`, 100-Iter Avg)
- No SIMD (`-fno-tree-vectorize`): `51.114 ms` (`1.00×`) — `mulss / addss`
- SSE2 (`-msse2`): `25.214 ms` (`2.03×`) — `mulps / addps` (128-bit `xmm`)
- AVX (`-mavx`): `20.774 ms` (`2.46×`) — `vmulps / vaddps` (256-bit `ymm`)
- Native (`-march=native`): `20.663 ms` (`2.47×`, `11.573 ms` on i7-12700) — `vfmadd213ps` (256-bit FMA `ymm`)
- ZedBoard ARM VFPv3 (`computeSIMD`): `2,151.300 ms` (`1.055×`).

## 3.4 Need for Speed (Combined Best Implementation vs. TensorFlow)
- **Best Latency (100-image avg)**: **`3.456 ms/img`** (`-O3 -march=native` + 16 threads, **`29.11×`** speedup over `100.627 ms` naive baseline).
- **Best Throughput (100-image avg)**: **`289.32 inferences/second`** — matching TensorFlow's ~3–5 ms single-image CPU inference range.
