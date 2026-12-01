# CprE 4870/5870 – Lab 6 Report (Team 06 – Jongwoo Kim)

## 3.1 Tiling and Memory Access Optimization

### 3.1.1 ZedBoard (Zynq-7020 Dual-Core ARM Cortex-A9) Cache Sizes
- **L1 Instruction Cache**: 32 KB per core (4-way set-associative, 32-byte cache line)
- **L1 Data Cache**: 32 KB per core (4-way set-associative, 32-byte cache line)
- **L2 Unified Cache**: 512 KB shared (8-way set-associative, 32-byte cache line)
- **External Memory**: 512 MB DDR3

### 3.1.2 Identify and Reorder Memory Accesses
- Bottleneck layer: **Conv2** (`60×60×32` input, `5×5×32×32` weights, `56×56×32` output, `80.28M MACs`).
- Reordered loop order from `(p, q, m, r, s, c)` to `(p, q, r, s, c, m)` so output channel `m` is innermost (unit-stride weight and output access, register-reused input).
- **ZedBoard (10-iter avg)**: `2,270.400 ms` → `2,197.700 ms` (**`1.033×`**).
- **Lab Linux PC (100-iter avg)**: `144.701 ms` → `26.981 ms` (**`5.36×`**).
- Figure 1: `lab6/lab6_memory_access_patterns.png`.

### 3.1.3 Cache Tiling (Block Sizes 2, 4, 8, 16, 32)
Verified against golden output on ZedBoard (Cosine Similarity `100%`, max error `8.57e-8`):

| Implementation / Block Size | ZedBoard (ms) | ZedBoard Speedup | Lab Linux (ms) | Lab Linux Speedup |
| :--- | :---: | :---: | :---: | :---: |
| Naive `(p,q,m,r,s,c)` | 2,270.400 | 1.000× | 144.701 | 1.00× |
| Reordered (`m` inner) | 2,197.700 | 1.033× | 26.981 | 5.36× |
| Tiled — Block Size 2 | 4,578.000 | 0.496× | 235.512 | 0.61× |
| Tiled — Block Size 4 | 2,890.100 | 0.786× | 83.190 | 1.74× |
| Tiled — Block Size 8 | 2,406.200 | 0.944× | 52.573 | 2.75× |
| Tiled — Block Size 16 | 2,176.900 | 1.043× | 32.644 | 4.43× |
| **Tiled — Block Size 32 (Best Tile)** | **2,121.500** | **1.070×** | **27.385** | **5.28×** |

- Figure 2: `lab6/lab6_tiling_latency.png` (dual-panel ZedBoard vs. Lab Linux PC).
- Optimal tile size: **Block Size 32** on both platforms (`2,121.500 ms` / `1.070×` on ZedBoard, beating un-tiled reordered `2,197.700 ms` due to the smaller 32 KB L1D cache; `27.385 ms` / `5.28×` on Lab Linux PC).

## 3.2 Multi-threading (Lab Linux Computer Only)
- Implemented using C++ `std::thread` partitioning output rows `p` across threads.
- 100-iter avg (Lab Linux PC): `1T: 26.097 ms`, `2T: 14.234 ms`, **`4T: 8.211 ms (17.62×)`**, `8T: 9.737 ms`, `16T: 11.831 ms`, `32T: 12.128 ms`, `64T: 15.455 ms`.
- Optimal thread count: **4 threads** (matches 4 physical CPU cores; beyond 4 threads, per-layer `std::thread` creation/join overhead and context switching degrade latency).
- Figure 3: `lab6/lab6_threading_latency.png`.

## 3.3 SIMD Optimization and Assembly Analysis (Lab Linux PC, `-O3`, 100-Iter Avg)

| Configuration / Flag | `computeSIMD` (ms) | Speedup vs. No SIMD | 4 Threads (ms) | Key Assembly Instructions |
| :--- | :---: | :---: | :---: | :--- |
| No SIMD (`-fno-tree-vectorize`) | 51.114 | 1.00× | 15.545 | `mulss`, `addss` (scalar) |
| SSE2 (`-msse2`) | 25.214 | 2.03× | 8.558 | `mulps`, `addps` (128-bit `xmm`) |
| **AVX (`-mavx`)** | **20.774** | **2.46×** | **7.263** | `vmulps`, `vaddps` (256-bit `ymm`) |
| Native (`-march=native`) | 20.663 | 2.47× | 7.292 | `vfmadd213ps` (256-bit FMA `ymm`) |

## 3.4 Need for Speed (Combined Best Implementation vs. TensorFlow)
- **Best Latency (100-image avg)**: **`7.263 ms/img`** (`-mavx` + 4 threads, **`20.06×`** speedup over `145.681 ms` naive baseline; `7.292 ms/img` / `19.69×` with `-march=native` + 4 threads).
- **Best Throughput**: **`137.68 inferences/second`** (`137.14 img/s` with `-march=native`).
