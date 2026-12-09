#pragma once

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <iostream>
#include <vector>

#include "Model.h"
#include "Types.h"
#include "Utils.h"
#include "layers/Convolutional.h"
#include "MLP.h"

namespace ML {

// [Iter3.5 v2] Added: Per-layer latency & HW zero-skipping telemetry for Dense vs Sparse ablation
struct LayerTelemetry {
    double ms = 0.0;
    uint64_t skippedMacs = 0;
    uint64_t totalMacs = 0;
};

struct PackedConvLayer {
    ui32 IW = 0, IH = 0, FC = 0;
    ui32 FH = 0, FW = 0, M = 0;
    ui32 OW = 0, OH = 0;
    bool maxPool = false;
    bool relu = true;
    // [Iter5 v4] Added: Per-layer 64 KB compressed BRAM write/read flags (Conv1 write, Conv2 read)
    bool compressOut = false;
    bool compressIn = false;

    i32 inputEndDiffFw = 0;
    i32 inputEndDiffFh = 0;
    i32 inputEndDiffFc = 0;
    i32 inputEndDiffOw = 0;
    ui32 outputElementsPerChannel = 0;

    ui32 qScale = 0;
    i8 qZero = 0;
    // [Iter2 v1] Added: Input zero-point (zi) & raw bias for lossless HW (in_q - zi)*w_q zero-skipping
    i8 inZero = 0;

    ui32 filterBytesRaw = 0;
    ui32 filterBytesAligned = 0; // Rounded up to 4-byte multiple for 32-bit AXI CDMA

    // filters[m] holds [FC][FH][FW] int8 weights for output channel m
    std::vector<std::vector<i8>> filters;
    // effBias[m] = bias_q[m] - zi * sum(w_q) [v0 dense]; rawBias[m] = bias_q[m] [v1 zero-skip]
    std::vector<i32> effBias;
    std::vector<i32> rawBias;
};

struct Lab7QuantInfo {
    fp32 si, sw, so;
    i32 zi, zo;
};

inline PackedConvLayer packConvLayer(
    const ConvolutionalLayer& layer,
    const Lab7QuantInfo& q,
    bool enableMaxPool,
    bool enableRelu = true,
    bool compressOut = false,
    bool compressIn = false
) {
    PackedConvLayer p;
    const dimVec& inDims = layer.getInputParams().dims;     // {IH, IW, FC}
    const dimVec& outDims = layer.getOutputParams().dims;   // {OH, OW, M}
    const dimVec& wDims = layer.getWeightParams().dims;     // {FH, FW, FC, M}

    p.IH = static_cast<ui32>(inDims[0]);
    p.IW = static_cast<ui32>(inDims[1]);
    p.FC = static_cast<ui32>(inDims[2]);
    p.FH = static_cast<ui32>(wDims[0]);
    p.FW = static_cast<ui32>(wDims[1]);
    p.OH = static_cast<ui32>(outDims[0]);
    p.OW = static_cast<ui32>(outDims[1]);
    p.M  = static_cast<ui32>(outDims[2]);
    p.maxPool = enableMaxPool;
    p.relu = enableRelu;
    p.compressOut = compressOut;
    p.compressIn  = compressIn;

    const i32 IW = static_cast<i32>(p.IW);
    const i32 IH = static_cast<i32>(p.IH);
    const i32 FC = static_cast<i32>(p.FC);
    const i32 FH = static_cast<i32>(p.FH);
    const i32 FW = static_cast<i32>(p.FW);

    // [Iter5 v4] Align compressed channel stride to 32-pixel mask word boundary (3600 -> 3616)
    const i32 inChanStride = compressIn ? ((IW * IH + 31) & ~31) : (IW * IH);
    p.inputEndDiffFw = 1 - FW + IW;
    p.inputEndDiffFh = p.inputEndDiffFw - (IW * FH) + inChanStride;
    p.inputEndDiffFc = p.inputEndDiffFh - (inChanStride * FC) + 1;
    p.inputEndDiffOw = p.inputEndDiffFc + (FW - 1);
    const ui32 rawOutElems = p.maxPool ? ((p.OW * p.OH) / 4U) : (p.OW * p.OH);
    p.outputElementsPerChannel = compressOut ? ((rawOutElems + 31U) & ~31U) : rawOutElems;

    const double realScale = static_cast<double>(q.so) /
                             (static_cast<double>(q.si) * static_cast<double>(q.sw));
    p.qScale = static_cast<ui32>(std::llround(realScale * 4294967296.0));
    p.qZero = static_cast<i8>(q.zo);
    p.inZero = static_cast<i8>(q.zi);

    p.filterBytesRaw = p.FC * p.FH * p.FW;
    p.filterBytesAligned = (p.filterBytesRaw + 3U) & ~3U;

    const LayerData& wData = layer.getWeightData();
    const LayerData& bData = layer.getBiasData();

    p.filters.resize(p.M);
    p.effBias.resize(p.M);
    p.rawBias.resize(p.M);

    for (ui32 m = 0; m < p.M; ++m) {
        p.filters[m].assign(p.filterBytesAligned, 0);
        i32 wSum = 0;
        for (ui32 c = 0; c < p.FC; ++c) {
            for (ui32 fh = 0; fh < p.FH; ++fh) {
                for (ui32 fw = 0; fw < p.FW; ++fw) {
                    const size srcIdx = ((fh * p.FW + fw) * p.FC + c) * p.M + m;
                    const size dstIdx = (c * p.FH + fh) * p.FW + fw;
                    const i8 wVal = wData.get<i8>(srcIdx);
                    p.filters[m][dstIdx] = wVal;
                    wSum += static_cast<i32>(wVal);
                }
            }
        }
        p.rawBias[m] = bData.get<i32>(m);
        p.effBias[m] = p.rawBias[m] - (q.zi * wSum);
    }

    return p;
}

inline void quantizeInputHwcToChw(
    const LayerData& fp32Img,
    std::vector<i8>& outChw,
    fp32 si,
    i32 zi
) {
    const dimVec& dims = fp32Img.getParams().dims; // {64, 64, 3}
    const ui32 H = static_cast<ui32>(dims[0]);
    const ui32 W = static_cast<ui32>(dims[1]);
    const ui32 C = static_cast<ui32>(dims[2]);
    const ui32 total = C * H * W;
    const ui32 aligned = (total + 3U) & ~3U;
    outChw.assign(aligned, 0);

    for (ui32 h = 0; h < H; ++h) {
        for (ui32 w = 0; w < W; ++w) {
            for (ui32 c = 0; c < C; ++c) {
                const fp32 val = fp32Img.get<fp32>((h * W + w) * C + c);
                i32 q = static_cast<i32>(std::lround(val * si)) + zi;
                if (q < -128) q = -128;
                if (q > 127) q = 127;
                outChw[(c * H + h) * W + w] = static_cast<i8>(q);
            }
        }
    }
}

inline void transposeChwToHwc(
    const std::vector<i8>& chw,
    LayerData& hwcOut,
    ui32 H,
    ui32 W,
    ui32 C
) {
    for (ui32 h = 0; h < H; ++h) {
        for (ui32 w = 0; w < W; ++w) {
            for (ui32 c = 0; c < C; ++c) {
                hwcOut.get<i8>((h * W + w) * C + c) = chw[(c * H + h) * W + w];
            }
        }
    }
}

#ifdef ZEDBOARD
inline void runConvPipelineHW(
    const std::vector<PackedConvLayer>& layers,
    const std::vector<i8>& inputChw,
    std::vector<i8>& outputChw,
    // [Iter3 v2] Added: Optional telemetry outputs so UART print stays outside inference timers (-50 ms)
    uint64_t* outSkippedMacs = nullptr,
    uint64_t* outTotalMacs = nullptr,
    bool enableZeroSkip = true,
    LayerTelemetry* outLayerStats = nullptr
) {
    // Ensure accelerator is idle and banks are in known state (swap_act = 0, swap_flt = 0)
    Xil_Out32(MLP_CTRLA, MLP_CTRLA_CONV_IDLE);
    ui32 swapAct = 0;
    ui32 swapFlt = 0;
    Xil_Out32(MLP_CTRLB, 0);

    // DMA initial quantized image into MLP_INPUTS (Activation Bank 0)
    memcpy_dma_to_bram(MLP_INPUTS, inputChw.data(), static_cast<ui32>(inputChw.size()));

    // [Iter2 v1] Added: Accumulate hardware zero-skipping telemetry across all layers
    uint64_t totalSkippedSteps = 0;
    uint64_t totalExecutedSteps = 0;

    for (size li = 0; li < layers.size(); ++li) {
        const PackedConvLayer& L = layers[li];
        uint64_t layerSkippedSteps = 0;
        uint64_t layerExecutedSteps = 0;
        XTime tLayerStart = 0;
        if (outLayerStats != nullptr) XTime_GetTime(&tLayerStart);

        // Configure layer-wide AXI-Lite registers
        Xil_Out32(MLP_FILTER_W, L.FW);
        Xil_Out32(MLP_FILTER_H, L.FH);
        Xil_Out32(MLP_FILTER_C, L.FC);
        Xil_Out32(MLP_OUTPUT_W, L.OW);
        Xil_Out32(MLP_OUTPUT_H, L.OH);
        Xil_Out32(MLP_INPUT_END_DIFF_FW, static_cast<ui32>(L.inputEndDiffFw));
        Xil_Out32(MLP_INPUT_END_DIFF_FH, static_cast<ui32>(L.inputEndDiffFh));
        Xil_Out32(MLP_INPUT_END_DIFF_FC, static_cast<ui32>(L.inputEndDiffFc));
        Xil_Out32(MLP_INPUT_END_DIFF_OW, static_cast<ui32>(L.inputEndDiffOw));
        Xil_Out32(MLP_OUTPUT_ELEMENTS_PER_CHANNEL, L.outputElementsPerChannel);
        Xil_Out32(MLP_Q_SCALE, L.qScale);
        Xil_Out32(MLP_Q_ZERO, static_cast<ui32>(static_cast<ui8>(L.qZero)));
        // [Iter2 v1 / Iter3 v2 / Iter5 v4] Conv1 writes compressed 64 KB Bank 1; Conv2 reads compressed Bank 1
        const ui32 skipCtrl = ((enableZeroSkip && li > 0) ? MLP_SKIP_CTRL_ENABLE : 0U) |
                              (L.compressOut ? MLP_SKIP_CTRL_COMP_WR : 0U) |
                              (L.compressIn  ? MLP_SKIP_CTRL_COMP_RD : 0U) |
                              static_cast<ui32>(static_cast<ui8>(L.inZero));
        Xil_Out32(MLP_SKIP_CTRL, skipCtrl);

        const ui32 baseFlags =
            (L.maxPool ? MLP_CTRLB_MAX_POOLING : 0U) |
            (L.relu ? MLP_CTRLB_RELU : 0U);

        // Pre-load first 4 filters (m = 0..3) into the DMA-visible filter bank
        memcpy_dma_to_bram(MLP_FILTER0, L.filters[0].data(), L.filterBytesAligned);
        memcpy_dma_to_bram(MLP_FILTER1, L.filters[1].data(), L.filterBytesAligned);
        memcpy_dma_to_bram(MLP_FILTER2, L.filters[2].data(), L.filterBytesAligned);
        memcpy_dma_to_bram(MLP_FILTER3, L.filters[3].data(), L.filterBytesAligned);

        // Flip filter bank so the accelerator sees the filters we just loaded
        swapFlt ^= 1U;

        for (ui32 m = 0; m < L.M; m += 4U) {
            const ui32 ctrlB = baseFlags |
                (swapAct ? MLP_CTRLB_SWAP_ACTIVATIONS : 0U) |
                (swapFlt ? MLP_CTRLB_SWAP_FILTERS : 0U);
            Xil_Out32(MLP_CTRLB, ctrlB);
            Xil_Out32(MLP_OUTPUT_INITIAL_OFFSET, m * L.outputElementsPerChannel);
            // [Iter2 v1] Changed: Load raw bias_q[m] since conv_mac now computes (in_q - zi) * w_q
            Xil_Out32(MLP_MAC0_BIAS, static_cast<ui32>(L.rawBias[m + 0U]));
            Xil_Out32(MLP_MAC1_BIAS, static_cast<ui32>(L.rawBias[m + 1U]));
            Xil_Out32(MLP_MAC2_BIAS, static_cast<ui32>(L.rawBias[m + 2U]));
            Xil_Out32(MLP_MAC3_BIAS, static_cast<ui32>(L.rawBias[m + 3U]));

            // Launch accelerator for this 4-channel tile
            Xil_Out32(MLP_CTRLA, 0U);

            // Ping-pong overlap: while accelerator runs tile m, DMA tile m+4 into the inactive filter bank
            if (m + 4U < L.M) {
                memcpy_dma_to_bram(MLP_FILTER0, L.filters[m + 4U].data(), L.filterBytesAligned);
                memcpy_dma_to_bram(MLP_FILTER1, L.filters[m + 5U].data(), L.filterBytesAligned);
                memcpy_dma_to_bram(MLP_FILTER2, L.filters[m + 6U].data(), L.filterBytesAligned);
                memcpy_dma_to_bram(MLP_FILTER3, L.filters[m + 7U].data(), L.filterBytesAligned);
            }

            // Wait for hardware accelerator to finish tile m (conv_idle returns to 1)
            while ((Xil_In32(MLP_CTRLA) & MLP_CTRLA_CONV_IDLE) == 0U) {
            }

            // [Iter2 v1] Added: Read hardware skip & executed step counters for this 4-PE pass
            const uint64_t passSkipped  = static_cast<uint64_t>(Xil_In32(MLP_SKIPPED_STEPS));
            const uint64_t passExecuted = static_cast<uint64_t>(Xil_In32(MLP_EXECUTED_STEPS));
            layerSkippedSteps  += passSkipped;
            layerExecutedSteps += passExecuted;
            totalSkippedSteps  += passSkipped;
            totalExecutedSteps += passExecuted;

            if (m + 4U < L.M) {
                swapFlt ^= 1U;
            }
        }

        if (outLayerStats != nullptr) {
            XTime tLayerEnd = 0;
            XTime_GetTime(&tLayerEnd);
            outLayerStats[li].ms          = static_cast<double>(tLayerEnd - tLayerStart) / (static_cast<double>(COUNTS_PER_SECOND) / 1000.0);
            outLayerStats[li].skippedMacs = layerSkippedSteps * 4ULL;
            outLayerStats[li].totalMacs   = (layerSkippedSteps + layerExecutedSteps) * 4ULL;
        }

        // Swap activation banks between conv layers so output becomes next layer's input
        if (li + 1 < layers.size()) {
            swapAct ^= 1U;
            Xil_Out32(MLP_CTRLB, (swapAct ? MLP_CTRLB_SWAP_ACTIVATIONS : 0U) |
                                 (swapFlt ? MLP_CTRLB_SWAP_FILTERS : 0U));
        }
    }

    // [Iter3 v2] Changed: Return HW skip telemetry to caller instead of printing inside timed loop
    const uint64_t totalSteps = totalSkippedSteps + totalExecutedSteps;
    if (outSkippedMacs != nullptr) *outSkippedMacs = totalSkippedSteps * 4ULL;
    if (outTotalMacs != nullptr)   *outTotalMacs   = totalSteps * 4ULL;

    // Read final Conv6+MaxPool3 output (128 * 4 * 4 = 2048 bytes) from MLP_OUTPUTS
    const PackedConvLayer& lastL = layers.back();
    const ui32 outBytes = lastL.M * lastL.outputElementsPerChannel;
    const ui32 outAligned = (outBytes + 3U) & ~3U;
    outputChw.assign(outAligned, 0);
    memcpy_dma_from_bram(outputChw.data(), MLP_OUTPUTS, outAligned);
}
#else
// Bit-exact software mirror of the Lab 7 VHDL pipeline (conv_mac + dequantization + output_storage)
// Used on host x86/Mac to verify register math and accuracy before flashing ZedBoard
inline void runConvPipelineHW(
    const std::vector<PackedConvLayer>& layers,
    const std::vector<i8>& inputChw,
    std::vector<i8>& outputChw,
    uint64_t* outSkippedMacs = nullptr,
    uint64_t* outTotalMacs = nullptr,
    bool enableZeroSkip = true,
    LayerTelemetry* outLayerStats = nullptr
) {
    (void)outSkippedMacs;
    (void)outTotalMacs;
    (void)enableZeroSkip;
    (void)outLayerStats;
    std::vector<i8> curIn = inputChw;
    std::vector<i8> curOut;

    for (size li = 0; li < layers.size(); ++li) {
        const PackedConvLayer& L = layers[li];
        const ui32 outBytes = L.M * L.outputElementsPerChannel;
        curOut.assign((outBytes + 3U) & ~3U, 0);

        for (ui32 m = 0; m < L.M; m += 4U) {
            const ui32 initOffset = m * L.outputElementsPerChannel;
            for (ui32 oh = 0; oh < L.OH; ++oh) {
                for (ui32 ow = 0; ow < L.OW; ++ow) {
                    const ui32 outAddr = L.maxPool
                        ? ((oh / 2U) * (L.OW / 2U) + (ow / 2U))
                        : (oh * L.OW + ow);
                    i32 acc[4] = {
                        L.effBias[m + 0U], L.effBias[m + 1U],
                        L.effBias[m + 2U], L.effBias[m + 3U]
                    };
                    for (ui32 fc = 0; fc < L.FC; ++fc) {
                        for (ui32 fh = 0; fh < L.FH; ++fh) {
                            for (ui32 fw = 0; fw < L.FW; ++fw) {
                                const ui32 inIdx = (fc * L.IH + (fh + oh)) * L.IW + (fw + ow);
                                const ui32 fIdx = (fc * L.FH + fh) * L.FW + fw;
                                const i32 inVal = static_cast<i32>(curIn[inIdx]);
                                acc[0] += inVal * static_cast<i32>(L.filters[m + 0U][fIdx]);
                                acc[1] += inVal * static_cast<i32>(L.filters[m + 1U][fIdx]);
                                acc[2] += inVal * static_cast<i32>(L.filters[m + 2U][fIdx]);
                                acc[3] += inVal * static_cast<i32>(L.filters[m + 3U][fIdx]);
                            }
                        }
                    }

                    const bool doMax = L.maxPool && ((oh & 1U) == 1U || (ow & 1U) == 1U);
                    for (ui32 i = 0; i < 4U; ++i) {
                        const int64_t prod = static_cast<int64_t>(acc[i]) * static_cast<int64_t>(L.qScale);
                        i32 scaled = static_cast<i32>(prod >> 32);
                        i32 relued = (L.relu && scaled < 0) ? 0 : scaled;
                        i32 zeroed = relued + static_cast<i32>(L.qZero);
                        if (zeroed > 127) zeroed = 127;
                        if (zeroed < -128) zeroed = -128;
                        const i8 qVal = static_cast<i8>(zeroed);

                        const ui32 dst = initOffset + i * L.outputElementsPerChannel + outAddr;
                        if (doMax) {
                            curOut[dst] = std::max(curOut[dst], qVal);
                        } else {
                            curOut[dst] = qVal;
                        }
                    }
                }
            }
        }
        curIn.swap(curOut);
    }
    outputChw.swap(curIn);
}
#endif

} // namespace ML
