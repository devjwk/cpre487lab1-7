#include <algorithm>
#include <cmath>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <sstream>
#include <string>
#include <vector>

#include "Lab7Accel.h"
#include "Model.h"
#include "layers/Convolutional.h"
#include "layers/Dense.h"
#include "layers/Flatten.h"
#include "layers/MaxPooling.h"
#include "layers/Softmax.h"

using namespace ML;

struct QP { fp32 si, sw; i32 zi; };

static std::map<std::string, QP> loadQ(const std::string& p) {
    std::ifstream f(p);
    if (!f.is_open()) {
        throw std::runtime_error("Cannot open " + p);
    }
    std::map<std::string, QP> m;
    std::string line;
    std::getline(f, line);
    while (std::getline(f, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty()) continue;
        std::stringstream ss(line);
        std::string n, a, b, c, d;
        std::getline(ss, n, ','); std::getline(ss, a, ',');
        std::getline(ss, b, ','); std::getline(ss, c, ','); std::getline(ss, d, ',');
        m[n] = {std::stof(a), std::stof(b), std::stoi(d)};
    }
    return m;
}

// 1. Escape-byte zero-run RLE:
//    - val != zp -> 1 byte (val)
//    - run of zp (1..255) -> 2 bytes (zp, run_len)
static size_t rleEscapeBytes(const std::vector<i8>& data, size_t len, i8 zp) {
    size_t bytes = 0;
    size_t i = 0;
    while (i < len) {
        if (data[i] == zp) {
            size_t run = 0;
            while (i < len && data[i] == zp && run < 255) {
                ++i;
                ++run;
            }
            bytes += 2;
        } else {
            bytes += 1;
            ++i;
        }
    }
    return bytes;
}

// 2. Eyeriss-style k-bit Zero-Run RLC (EPDNN Ch. 8 / Chen et al., ISSCC '16):
//    Each symbol packs (k-bit zero_run_count [0 .. 2^k - 1], 8-bit data value).
//    If zero run reaches maxRun = (1 << k) - 1, emit (maxRun, zp) and continue.
static size_t rlcKbitBytes(const std::vector<i8>& data, size_t len, i8 zp, int kBits) {
    const size_t maxRun = (static_cast<size_t>(1) << kBits) - 1;
    const size_t symBits = static_cast<size_t>(kBits) + 8;
    size_t totalBits = 0;
    size_t run = 0;
    for (size_t i = 0; i < len; ++i) {
        if (data[i] == zp) {
            ++run;
            if (run == maxRun) {
                totalBits += symBits; // emit max zero-run token
                run = 0;
            }
        } else {
            totalBits += symBits; // emit (run, nonzero_val)
            run = 0;
        }
    }
    if (run > 0) {
        totalBits += symBits; // flush trailing zeros
    }
    return (totalBits + 7) / 8;
}

// 3. SparTen-style 1-bit Bitmask: 1 bit per element + 1 byte per non-zero element
static size_t bitmaskCompressedBytes(const std::vector<i8>& data, size_t len, i8 zp) {
    size_t nonZero = 0;
    for (size_t i = 0; i < len; ++i) {
        if (data[i] != zp) ++nonZero;
    }
    size_t maskBytes = (len + 7) / 8;
    return maskBytes + nonZero;
}

int main(int argc, char** argv) {
    const std::string dataDir = (argc > 1) ? argv[1] : "../../lab5/sw/framework/data";
    const int maxImages = (argc > 2) ? std::stoi(argv[2]) : 100;
    const std::string mp = dataDir + "/model_int8";
    auto q = loadQ(mp + "/quantization.csv");

    Model model;
    auto addC = [&](const std::string& n, dimVec inD, dimVec outD, dimVec wD, const std::string& nextN) {
        model.addLayer<ConvolutionalLayer>(
            LayerParams{sizeof(i8), inD}, LayerParams{sizeof(i8), outD},
            LayerParams{sizeof(i8), wD, Path(mp + "/" + n + "_weights.bin")},
            LayerParams{sizeof(i32), {outD[2]}, Path(mp + "/" + n + "_biases.bin")},
            q[n].si, q[n].sw, q[n].zi, q[nextN].si, q[nextN].zi, 8
        );
    };
    addC("conv1", {64,64,3},  {60,60,32}, {5,5,3,32},  "conv2");
    addC("conv2", {60,60,32}, {56,56,32}, {5,5,32,32}, "conv3");
    model.addLayer<MaxPoolingLayer>(LayerParams{sizeof(i8), {56,56,32}}, LayerParams{sizeof(i8), {28,28,32}}, true);
    addC("conv3", {28,28,32}, {26,26,64}, {3,3,32,64}, "conv4");
    addC("conv4", {26,26,64}, {24,24,64}, {3,3,64,64}, "conv5");
    model.addLayer<MaxPoolingLayer>(LayerParams{sizeof(i8), {24,24,64}}, LayerParams{sizeof(i8), {12,12,64}}, true);
    addC("conv5", {12,12,64}, {10,10,64}, {3,3,64,64}, "conv6");
    addC("conv6", {10,10,64}, {8,8,128},  {3,3,64,128},"dense1");
    model.allocLayers();

    const char* layerNames[6] = {"conv1", "conv2", "conv3", "conv4", "conv5", "conv6"};
    const i8 layerZi[6] = {
        static_cast<i8>(q["conv1"].zi), static_cast<i8>(q["conv2"].zi),
        static_cast<i8>(q["conv3"].zi), static_cast<i8>(q["conv4"].zi),
        static_cast<i8>(q["conv5"].zi), static_cast<i8>(q["conv6"].zi)
    };

    std::vector<PackedConvLayer> hwConv;
    hwConv.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[0]), {q["conv1"].si, q["conv1"].sw, q["conv2"].si, q["conv1"].zi, q["conv2"].zi}, false, true));
    hwConv.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[1]), {q["conv2"].si, q["conv2"].sw, q["conv3"].si, q["conv2"].zi, q["conv3"].zi}, true,  true));
    hwConv.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[3]), {q["conv3"].si, q["conv3"].sw, q["conv4"].si, q["conv3"].zi, q["conv4"].zi}, false, true));
    hwConv.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[4]), {q["conv4"].si, q["conv4"].sw, q["conv5"].si, q["conv4"].zi, q["conv5"].zi}, true,  true));
    hwConv.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[6]), {q["conv5"].si, q["conv5"].sw, q["conv6"].si, q["conv5"].zi, q["conv6"].zi}, false, true));
    hwConv.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[7]), {q["conv6"].si, q["conv6"].sw, q["dense1"].si, q["conv6"].zi, q["dense1"].zi}, true,  true));

    // Weight sparsity (static)
    double weightSparsity[6] = {};
    for (int li = 0; li < 6; ++li) {
        size_t totalW = 0, zeroW = 0;
        for (ui32 m = 0; m < hwConv[li].M; ++m) {
            for (ui32 k = 0; k < hwConv[li].filterBytesRaw; ++k) {
                ++totalW;
                if (hwConv[li].filters[m][k] == 0) ++zeroW;
            }
        }
        weightSparsity[li] = 100.0 * static_cast<double>(zeroW) / static_cast<double>(totalW);
    }

    // Collect image paths (validation set if present, else image_0..2)
    std::vector<std::string> imgPaths;
    std::ifstream lf(dataDir + "/validation/labels.csv");
    if (lf.is_open()) {
        std::string line;
        std::getline(lf, line);
        while (std::getline(lf, line) && static_cast<int>(imgPaths.size()) < maxImages) {
            if (!line.empty() && line.back() == '\r') line.pop_back();
            if (line.empty()) continue;
            auto pos = line.find(',');
            imgPaths.push_back(dataDir + "/validation/" + line.substr(0, pos));
        }
    } else {
        for (int i = 0; i < 3; ++i)
            imgPaths.push_back(dataDir + "/image_" + std::to_string(i) + ".bin");
    }

    const int kList[6] = {2, 3, 4, 5, 6, 8};
    double sumInSparsity[6] = {};
    double sumRleEscRatio[6] = {};
    double sumBmRatio[6] = {};
    double sumRlcRatio[6][6] = {};
    size_t maxRleEscBytes[6] = {};
    size_t maxBmBytes[6] = {};
    size_t maxRlcBytes[6][6] = {};
    uint64_t layerMacs[6] = {};
    size_t rawInBytes[6] = {};

    for (int li = 0; li < 6; ++li) {
        const auto& L = hwConv[li];
        rawInBytes[li] = static_cast<size_t>(L.FC) * L.IH * L.IW;
        layerMacs[li] = static_cast<uint64_t>(L.OH) * L.OW * L.M * L.FC * L.FH * L.FW;
    }

    for (const auto& ip : imgPaths) {
        std::ifstream imf(ip, std::ios::binary);
        std::vector<fp32> fpImg(64 * 64 * 3);
        imf.read(reinterpret_cast<char*>(fpImg.data()), fpImg.size() * sizeof(fp32));

        std::vector<i8> curIn(3 * 64 * 64);
        for (int h = 0; h < 64; ++h)
            for (int w = 0; w < 64; ++w)
                for (int c = 0; c < 3; ++c) {
                    i32 qv = static_cast<i32>(std::lround(fpImg[(h * 64 + w) * 3 + c] * q["conv1"].si)) + q["conv1"].zi;
                    curIn[(c * 64 + h) * 64 + w] = static_cast<i8>(std::max(-128, std::min(127, qv)));
                }

        for (int li = 0; li < 6; ++li) {
            const size_t n = rawInBytes[li];
            size_t zeros = 0;
            for (size_t i = 0; i < n; ++i) {
                if (curIn[i] == layerZi[li]) ++zeros;
            }
            sumInSparsity[li] += 100.0 * static_cast<double>(zeros) / static_cast<double>(n);

            const size_t escB = rleEscapeBytes(curIn, n, layerZi[li]);
            const size_t bmB  = bitmaskCompressedBytes(curIn, n, layerZi[li]);
            sumRleEscRatio[li] += static_cast<double>(n) / static_cast<double>(escB);
            sumBmRatio[li]     += static_cast<double>(n) / static_cast<double>(bmB);
            if (escB > maxRleEscBytes[li]) maxRleEscBytes[li] = escB;
            if (bmB  > maxBmBytes[li])     maxBmBytes[li]     = bmB;

            for (int ki = 0; ki < 6; ++ki) {
                const size_t rlcB = rlcKbitBytes(curIn, n, layerZi[li], kList[ki]);
                sumRlcRatio[li][ki] += static_cast<double>(n) / static_cast<double>(rlcB);
                if (rlcB > maxRlcBytes[li][ki]) maxRlcBytes[li][ki] = rlcB;
            }

            std::vector<PackedConvLayer> single = {hwConv[li]};
            std::vector<i8> nextIn;
            runConvPipelineHW(single, curIn, nextIn);
            curIn.swap(nextIn);
        }
    }

    const double N = static_cast<double>(imgPaths.size());
    std::ofstream csv("sparsity_profile.csv");
    csv << "layer,raw_input_bytes,macs,input_zero_sparsity_pct,weight_zero_sparsity_pct,"
        << "rle_esc_ratio,bitmask_ratio,rlc2_ratio,rlc3_ratio,rlc4_ratio,rlc5_ratio,rlc6_ratio,rlc8_ratio,"
        << "max_rle_esc_bytes,max_bitmask_bytes,max_rlc2_bytes,max_rlc3_bytes,max_rlc4_bytes,max_rlc5_bytes,max_rlc6_bytes,max_rlc8_bytes\n";

    std::cout << "\n=================================================================================================================\n";
    std::cout << "  ITERATION 1: SPARSITY & COMPRESSION DSE (" << imgPaths.size() << " Images | Eyeriss k-bit RLC vs Escape-RLE vs Bitmask)\n";
    std::cout << "=================================================================================================================\n";
    std::cout << std::left << std::setw(7) << "Layer"
              << std::right << std::setw(9) << "Raw(KB)"
              << std::setw(10) << "Zero(%)"
              << std::setw(9) << "RLC2(x)"
              << std::setw(9) << "RLC3(x)"
              << std::setw(9) << "RLC4(x)"
              << std::setw(9) << "RLC5(x)"
              << std::setw(9) << "RLC6(x)"
              << std::setw(9) << "RLC8(x)"
              << std::setw(10) << "EscRLE"
              << std::setw(10) << "Bitmask"
              << std::setw(13) << "MaxBM(KB)" << "\n";

    uint64_t totalMacs = 0;
    double weightedSkipMacs = 0.0;
    for (int li = 0; li < 6; ++li) {
        const double actSp = sumInSparsity[li] / N;
        const double escR  = sumRleEscRatio[li] / N;
        const double bmR   = sumBmRatio[li] / N;
        totalMacs += layerMacs[li];
        weightedSkipMacs += static_cast<double>(layerMacs[li]) * (actSp / 100.0);

        std::cout << std::fixed << std::setprecision(2)
                  << std::left << std::setw(7) << layerNames[li]
                  << std::right << std::setw(9) << (rawInBytes[li] / 1024.0)
                  << std::setw(10) << actSp;
        for (int ki = 0; ki < 6; ++ki) {
            std::cout << std::setw(9) << (sumRlcRatio[li][ki] / N);
        }
        std::cout << std::setw(10) << escR
                  << std::setw(10) << bmR
                  << std::setw(13) << (maxBmBytes[li] / 1024.0) << "\n";

        csv << layerNames[li] << "," << rawInBytes[li] << "," << layerMacs[li] << ","
            << actSp << "," << weightSparsity[li] << "," << escR << "," << bmR;
        for (int ki = 0; ki < 6; ++ki) csv << "," << (sumRlcRatio[li][ki] / N);
        csv << "," << maxRleEscBytes[li] << "," << maxBmBytes[li];
        for (int ki = 0; ki < 6; ++ki) csv << "," << maxRlcBytes[li][ki];
        csv << "\n";
    }
    const double overallSkipPct = 100.0 * weightedSkipMacs / static_cast<double>(totalMacs);
    std::cout << "-----------------------------------------------------------------------------------------------------------------\n";
    std::cout << "  MAC-Weighted Activation Zero-Skipping Potential : " << overallSkipPct << "% of all Conv MACs!\n";
    std::cout << "  Ideal Zero-Skipping Speedup (compute cycles)    : " << (100.0 / (100.0 - overallSkipPct)) << "x\n";
    std::cout << "  Worst-Case Peak Activation Size (Conv2 112.5 KB): "
              << "RLC4=" << (maxRlcBytes[1][2] / 1024.0) << " KB, "
              << "RLC5=" << (maxRlcBytes[1][3] / 1024.0) << " KB, "
              << "EscRLE=" << (maxRleEscBytes[1] / 1024.0) << " KB, "
              << "Bitmask=" << (maxBmBytes[1] / 1024.0) << " KB\n";
    std::cout << "  Saved CSV -> sparsity_profile.csv\n";
    return 0;
}
