# CprE 4870 Term Project — Lossless Activation Compression and Sparse Zero-Skipping for a Zynq-7020 CNN Accelerator

**Author**: Jongwoo Kim (Team 06)  
**Target Platform**: ZedBoard (Zynq-7020 FPGA + Dual-Core ARM Cortex-A9)  
**Final Result (`v2 @ 75 MHz`)**: **333.7 ms/img** (`3.00 img/s`, **2.15x** end-to-end speedup / **2.81x** FPGA Conv speedup over Lab 7 `v0`, **4.11x** over ARM SW INT8), **-53.0% energy/image** (`1.218 -> 0.572 J`), **lossless accuracy** (3/3 exact class match), **9.30% LUT / 54.29% BRAM / 1.82% DSP**, **`+0.378 ns` WNS (0 timing failures)**.

---

## 1. Version Progression (`v0 -> v1 -> v2 -> v3`)

| Version | Description | Clock / WNS | LUT (%) | BRAM (%) | Power | ZedBoard Total | FPGA Conv | Energy/img |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`v0`** | Lab 7 Dense 4-PE Output-Stationary Baseline | `50 MHz` / `+4.035 ns` | `8.04%` (`4,275`) | `48.57%` (`68`) | `1.694 W` | `719.0 ms` | `655.0 ms` | `1.218 J` |
| **`v1`** | 1-bit Bitmask BRAM + 0-Cycle Prefetch Zero-Skipping | `50 MHz` / `+0.002 ns` | `8.95%` (`4,764`) | `54.29%` (`76`) | `1.699 W` | `500.7 ms` | `386.7 ms` | `0.851 J` |
| **`v2`** | Timing Diet (Parallel Row-Base + Flat 5b Enc) + `75 MHz` | **`75 MHz`** / **`+0.378 ns`** | `9.30%` (`4,948`) | `54.29%` (`76`) | `1.714 W` | **`333.7 ms`** | **`233.3 ms`** | **`0.572 J`** |
| **`v3`** | Standalone Codec RTL: Eyeriss `k=4` RLC vs `1-bit Bitmask` (OOC) | `100 MHz` (`298 / 274 MHz` Fmax) | `0.07% / 0.08%` (`36 / 43`) | `0%` (`0`) | `0.103 W` | — | — | Conv2 worst: `66.4 KB` vs **`55.7 KB`** (`<64 KB`) |

---

## 2. Repository Structure (Where to Look for What Parts)

```text
term_project/
├── README.md                              # Project overview, directory map, and build/run commands
├── EXPERIMENT_LOG.md                      # Detailed versioned engineering log (v0 -> v1 -> v2 -> v3)
├── analysis/
│   ├── profile_sparsity.cpp               # 1,000-image per-layer sparsity & RLC(k=2..8)/EscRLE/Bitmask DSE
│   ├── sparsity_profile.csv               # Full profiling dataset across Conv1..Conv6
│   └── plot_results.py                    # Reproducible matplotlib script for report figures
├── hw/
│   ├── hdl/
│   │   ├── bitmask_bram.vhd               # [v1] Dual-bank ping-pong 1-bit activation bitmask BRAM (8 BRAM36)
│   │   ├── index_gen.vhd                  # [v1/v2] 0-cycle prefetch zero-skipper + parallel row-base timing diet
│   │   ├── output_storage.vhd             # [v1] Parallel 1-bit mask writeback during output storage (0 extra cycles)
│   │   ├── conv_mac.vhd                   # [v1] Lossless (in_q - zi) * w_q MAC datapath
│   │   ├── conv_config.vhd                # [v1] CSR 0x08 (zi, skip_en) + 0x50/0x54 telemetry counters
│   │   ├── conv_accelerator.vhd           # Top accelerator wiring (0 external port / BD changes)
│   │   ├── conv_accelerator_wrapper.vhd   # Verilog/VHDL IP wrapper
│   │   └── compression/                   # [v3] Standalone lossless codec RTL (OOC @ 100 MHz)
│   │       ├── rlc4_encoder.vhd / rlc4_decoder.vhd / rlc4_codec_top.vhd
│   │       └── bitmask_encoder.vhd / bitmask_decoder.vhd / bitmask_codec_top.vhd
│   ├── tb/
│   │   ├── tb_conv_accelerator.vhd        # Accelerator simulation testbench
│   │   └── tb_compression.vhd             # [v3] Self-checking lossless codec testbench (RLC k=4 & Bitmask)
│   └── vivado/
│       ├── lab6_template.tcl              # Vivado 2020.1 Zynq BD + accelerator project builder
│       └── synth_v3_compression.tcl       # [v3] Out-of-Context Vivado synthesis/impl script for RLC4 & Bitmask
├── sw/
│   ├── Makefile                           # Host x86 build rules
│   ├── src/
│   │   ├── MLP.h                          # AXI CDMA + CSR driver (MLP_SKIP_CTRL, telemetry registers)
│   │   ├── Lab7Accel.h                    # Layer execution driver (enableZeroSkip, raw bias, clean timers)
│   │   └── ML.cpp                         # 3-image SW INT8 vs HW Accelerator benchmark harness
│   ├── scripts/                           # Vitis 2020.1 create/build/flash/upload scripts for ZedBoard
│   └── zedboard/                          # Bare-metal HTTP file transfer server
├── results/
│   ├── v0_baseline/                       # Lab 7 dense 50 MHz Post-Impl Vivado reports
│   ├── v1_zeroskip/                       # v1 zero-skipping 50 MHz Post-Impl reports
│   ├── v2_timing/                         # v2 timing-optimized 75 MHz Post-Impl reports
│   ├── v3_compression/                    # v3 RLC4 & Bitmask OOC Post-Impl reports (util, timing, power)
│   └── logs/                              # Raw ZedBoard 75 MHz ablation & xsim verification logs
└── docs/                                  # Report, RTL schematic, figures, student tutorial & slide decks
```

---

## 3. How to Compile and Run (ISU Lab Linux PC)

### A. Iteration 1 — 1,000-Image Sparsity & Compression DSE
```bash
cd ~/cpre487/term_project/analysis
g++ -std=c++17 -O3 -I../sw/src profile_sparsity.cpp \
    ../sw/src/Model.cpp ../sw/src/Utils.cpp \
    ../sw/src/layers/Convolutional.cpp ../sw/src/layers/Layer.cpp \
    -o profile_sparsity
./profile_sparsity ../../lab5/sw/framework/data 1000
```

### B. Iteration 2 & 3 (`v1` / `v2`) — Full Zynq Accelerator Build (Vivado 2020.1)
```bash
cd ~/cpre487/term_project/hw/vivado
/remote/Xilinx/2020.1/Vivado/2020.1/bin/vivado &
# In Vivado Tcl Console:
#   1. source lab6_template.tcl
#   2. For v2 (75 MHz): Open Block Design -> ZYNQ7 Processing System -> Clock Configuration
#      -> PL Fabric Clocks -> FCLK_CLK0 = 75 MHz -> Validate & Save
#   3. set_property top conv_accelerator_bd_wrapper [current_fileset]
#   4. Generate Bitstream -> File -> Export -> Export Hardware (Include Bitstream) -> term_project_v2.xsa
```

### C. Software Build & ZedBoard Execution (Vitis 2020.1)
```bash
cd ~/cpre487/term_project/sw
./scripts/create_vitis -xsa_path ../results/v2_timing/term_project_v2.xsa  # exported from Vivado Step B above
./scripts/build_vitis
./scripts/flash_vitis
# After Ethernet HTTP file server starts on ZedBoard (if SD card data is not yet loaded):
./scripts/upload_data
```

### D. Iteration 4 (`v3`) — Compression Codec Simulation & OOC Synthesis
```bash
# 1. Self-checking VHDL simulation (RLC k=4 & 1-bit Bitmask)
cd ~/cpre487/term_project/hw && mkdir -p sim_v3 && cd sim_v3
/remote/Xilinx/2020.1/Vivado/2020.1/bin/xvhdl \
    ../hdl/compression/rlc4_encoder.vhd ../hdl/compression/rlc4_decoder.vhd ../hdl/compression/rlc4_codec_top.vhd \
    ../hdl/compression/bitmask_encoder.vhd ../hdl/compression/bitmask_decoder.vhd ../hdl/compression/bitmask_codec_top.vhd \
    ../tb/tb_compression.vhd
/remote/Xilinx/2020.1/Vivado/2020.1/bin/xelab tb_compression -s tb_v3
/remote/Xilinx/2020.1/Vivado/2020.1/bin/xsim tb_v3 -R

# 2. Out-of-Context Synthesis & Implementation @ 100 MHz
cd ~/cpre487/term_project/hw/vivado
/remote/Xilinx/2020.1/Vivado/2020.1/bin/vivado -mode batch -source synth_v3_compression.tcl
```
