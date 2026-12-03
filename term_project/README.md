# CprE 4870 Term Project — Activation Compression and Sparse Zero-Skipping for a Zynq-7020 CNN Accelerator

**Author**: Jongwoo Kim (Team 06)  
**Target Platform**: ZedBoard (Zynq-7020 FPGA + Dual-Core ARM Cortex-A9)  
**Baseline (`v0`)**: Lab 7 Custom 4-PE Output-Stationary INT8 CNN Accelerator (`719.0 ms/img @ 50 MHz`, `23.8% Top-1 / 59.3% Top-10`, `8.04% LUT`, `48.57% BRAM`, `1.694 W`)

---

## 1. Repository Structure (Where to Look for What Parts)

```text
term_project/
├── README.md                  # Project overview, directory map, and build/run instructions
├── EXPERIMENT_LOG.md          # Continuous versioned tracking log (v0 -> v1 -> v2)
├── analysis/
│   ├── profile_sparsity.cpp   # Per-layer activation/weight sparsity & RLE/Bitmask compression profiler
│   └── sparsity_profile.csv   # 1,000-image profiling dataset (Conv1..Conv6)
├── hw/
│   ├── hdl/                   # VHDL accelerator RTL (index_gen, conv_mac, dequantization, output_storage, ...)
│   ├── tb/                    # VHDL testbench & Python generator
│   └── vivado/                # Vivado 2020.1 project creation Tcl script
├── sw/
│   ├── Makefile               # Host build rules
│   ├── src/                   # C++ framework + MLP.h (AXI CDMA) + Lab7Accel.h + ML.cpp
│   ├── scripts/               # Vitis create/build/flash/upload scripts for ZedBoard
│   └── zedboard/              # Bare-metal HTTP file transfer server
├── results/
│   ├── v0_baseline/           # Lab 7 dense baseline Vivado Post-Impl reports
│   ├── v1_zeroskip/           # Hardware 1-bit Bitmask & Zero-Skipping reports + XSA
│   └── v2_compression/        # RLE & Bitmask encoder/decoder synthesis reports
└── docs/                      # Updated proposal, architecture diagrams, and report figures
```

---

## 2. How to Compile and Run (Lab Linux PC)

### A. Phase 1 — Sparsity & Compression Profiling
```bash
cd ~/cpre487/term_project/analysis
g++ -std=c++17 -O3 -I../sw/src profile_sparsity.cpp \
    ../sw/src/Model.cpp ../sw/src/Utils.cpp \
    ../sw/src/layers/Convolutional.cpp ../sw/src/layers/Layer.cpp \
    -o profile_sparsity
./profile_sparsity ../../lab5/sw/framework/data 1000
```

### B. Hardware Build (Vivado 2020.1)
```bash
cd ~/cpre487/term_project/hw/vivado
/remote/Xilinx/2020.1/Vivado/2020.1/bin/vivado &
# In Vivado Tcl Console: source lab6_template.tcl
# Set conv_accelerator_bd_wrapper as Top, then run impl_1 -> write_bitstream -> write_hw_platform
```

### C. Software Build & ZedBoard Execution (Vitis 2020.1)
```bash
cd ~/cpre487/term_project/sw
./scripts/create_vitis -xsa_path ../results/v1_zeroskip/term_project_v1.xsa
./scripts/flash_vitis
```
