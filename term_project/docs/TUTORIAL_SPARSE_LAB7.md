# Student Guide: Adding 1-bit Bitmask Zero-Skipping to the CprE 4870 Lab 7 Accelerator

**Author**: Jongwoo Kim (Team 06)  
**Target**: CprE 4870/5870 students extending the Lab 7 Zynq-7020 CNN accelerator (`conv_accelerator`) with ReLU sparsity.

---

## Step 1 — Profile Sparsity Before Writing Any VHDL
Never guess how sparse a quantized network is. Run `analysis/profile_sparsity.cpp` on the INT8 validation dataset first:
```bash
cd term_project/analysis
g++ -std=c++17 -O3 -I../sw/src profile_sparsity.cpp \
    ../sw/src/Model.cpp ../sw/src/Utils.cpp \
    ../sw/src/layers/Convolutional.cpp ../sw/src/layers/Layer.cpp \
    -o profile_sparsity
./profile_sparsity ../../lab5/sw/framework/data 1000
```
**Key takeaways you will observe**:
- `Conv1` (raw RGB input) has only ~2.5% zeros → **always bypass** skipping/compression on `Conv1`.
- `Conv2–Conv6` (post-ReLU) have **68–82% zeros** (`70.1%` MAC-weighted average).
- Check **worst-case** compressed size across 1,000 images, not just the average! Eyeriss `RLC-4` averages `52.1 KB` on `Conv2`, but peaks at `66.4 KB` (overflowing a 64 KB bank), whereas `1-bit Bitmask` stays under `55.7 KB` in the worst case.

---

## Step 2 — Keep the Arithmetic 100% Lossless (`(in_q - zi) * w_q`)
In the default Lab 7 software (`Lab7Accel.h`), the zero-point offset `-zi * sum(w)` is pre-folded into `effBias`. **Pitfall**: if hardware skips an input equal to `zi`, the MAC no longer adds `zi * w`, which breaks `effBias`!

**Clean fix** (2 lines of RTL + 1 line of SW):
1. In `conv_mac.vhd`, compute `signed(resize(in_q, 9) - resize(zi, 9)) * w_q`.
2. In `Lab7Accel.h`, load `rawBias` (unfolded) instead of `effBias`, and pass `zi` in CSR `0x08[7:0]`.
Now every skipped `in_q == zi` contributes mathematically exact `0` → **0 byte mismatches** (`6,144/6,144` identical!).

---

## Step 3 — Use 0-Cycle Prefetch for the Bitmask BRAM
**Pitfall**: Caching a 32-bit mask word and stalling 2 cycles on misses yields only `~1.07×` speedup because `Conv2/3/4` row strides (`IW = 60, 28, 26`) cross 32-bit word boundaries on every kernel row.

**Solution**:
1. Add a dual-bank ping-pong `bitmask_bram.vhd` (`2 × 16 KB = 8 BRAM36`) synced to `swap_activations`.
2. Write the 1-bit mask (`q_out /= q_zero`) in parallel inside `output_storage.vhd`'s existing 3-state RMW FSM (0 extra cycles).
3. Drive `MASK_rd_addr <= s_next_input_addr(16 downto 5)` combinationally from `index_gen.vhd` so the next 32-bit mask word is ready on the very next clock edge (**0-cycle prefetch**).

---

## Step 4 — Close Timing Above 50 MHz (Avoid the 27-Level Adder Trap)
Adding a 5-bit zero-skip lookahead onto Lab 7's chained 5-loop address adder creates a ~19 ns path (`WNS = +0.002 ns` at 50 MHz). To close **75 MHz (`+0.378 ns` WNS)**:
1. Register `fw_max`, `fh_max`, `fc_max`, `ow_max`, `row_stride`, and `slice_stride` once while `conv_idle = '1'`.
2. Track `r_row_base` in a parallel register so row/channel wraps take a single adder.
3. Flatten the 5-bit priority encoder into a single parallel mux tree.

---

## Step 5 — Verify Bit-Exactness & Measure Cleanly (Watch Out for UART!)
- **Pitfall**: `Timer::stop()` in `Utils.h` prints to UART (~35–50 ms per print!). Never call `Timer::stop()` or `std::cout` inside an outer timed loop. Use raw `XTime_GetTime()` for per-layer timing and print everything **after** timers stop.
- Toggle `CSR 0x08[8]` (`skip_enable = 0` vs. `1`) on the same bitstream to compare **Dense vs. Sparse** directly and check byte-for-byte equality on the `Conv6+Pool3` output tensor.
