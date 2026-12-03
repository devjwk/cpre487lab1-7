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

// Measure RLE compressed size (1 byte count [1..127] + 1 byte value for runs of zero_point, raw byte otherwise)
// Simple hardware-friendly 1-byte zero-run RLE:
// - If val != zp: emit 1 byte (val)
// - If run of zp (length 1..255): emit 2 bytes (zp, run_len)
static size_t rleCompressedBytes(const std::vector<i8>& data, size_t len, i8 zp) {
    size_t bytes = 0;
    size_t i = 0;
    while (i < len) {
        if (data[i] == zp) {
            size_t run = 0;
            while (i < len && data[i] == zp && run < 255) {
                ++i;
                ++run;
            }
            bytes += 2; // escape(zp) + run_len
        } else {
            bytes += 1;
            ++i;
        }
    }
    return bytes;
}

// Bitmask compressed size: 1 bit per element + 1 byte per non-zero element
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

    double sumInSparsity[6] = {};
    double sumRleRatio[6] = {};
    double sumBmRatio[6] = {};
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
            sumRleRatio[li] += static_cast<double>(n) / static_cast<double>(rleCompressedBytes(curIn, n, layerZi[li]));
            sumBmRatio[li]  += static_cast<double>(n) / static_cast<double>(bitmaskCompressedBytes(curIn, n, layerZi[li]));

            std::vector<PackedConvLayer> single = {hwConv[li]};
            std::vector<i8> nextIn;
            runConvPipelineHW(single, curIn, nextIn);
            curIn.swap(nextIn);
        }
    }

    const double N = static_cast<double>(imgPaths.size());
    std::ofstream csv("sparsity_profile.csv");
    csv << "layer,raw_input_bytes,macs,input_zero_sparsity_pct,weight_zero_sparsity_pct,rle_ratio,bitmask_ratio\n";

    std::cout << "\n=========================================================================================\n";
    std::cout << "  FINAL PROJECT PHASE 1: SPARSITY & COMPRESSION PROFILE (" << imgPaths.size() << " Images)\n";
    std::cout << "=========================================================================================\n";
    std::cout << std::left << std::setw(8) << "Layer"
              << std::right << std::setw(12) << "RawIn(KB)"
              << std::setw(12) << "MACs(M)"
              << std::setw(14) << "ActZero(%)"
              << std::setw(14) << "WgtZero(%)"
              << std::setw(11) << "RLE(x)"
              << std::setw(13) << "Bitmask(x)" << "\n";

    uint64_t totalMacs = 0;
    double weightedSkipMacs = 0.0;
    for (int li = 0; li < 6; ++li) {
        const double actSp = sumInSparsity[li] / N;
        const double rleR  = sumRleRatio[li] / N;
        const double bmR   = sumBmRatio[li] / N;
        totalMacs += layerMacs[li];
        weightedSkipMacs += static_cast<double>(layerMacs[li]) * (actSp / 100.0);

        std::cout << std::fixed << std::setprecision(2)
                  << std::left << std::setw(8) << layerNames[li]
                  << std::right << std::setw(12) << (rawInBytes[li] / 1024.0)
                  << std::setw(12) << (layerMacs[li] / 1e6)
                  << std::setw(14) << actSp
                  << std::setw(14) << weightSparsity[li]
                  << std::setw(11) << rleR
                  << std::setw(13) << bmR << "\n";

        csv << layerNames[li] << "," << rawInBytes[li] << "," << layerMacs[li] << ","
            << actSp << "," << weightSparsity[li] << "," << rleR << "," << bmR << "\n";
    }
    const double overallSkipPct = 100.0 * weightedSkipMacs / static_cast<double>(totalMacs);
    std::cout << "-----------------------------------------------------------------------------------------\n";
    std::cout << "  MAC-Weighted Activation Zero-Skipping Potential : " << overallSkipPct << "% of all Conv MACs!\n";
    std::cout << "  Ideal Zero-Skipping Speedup (compute cycles)    : " << (100.0 / (100.0 - overallSkipPct)) << "x\n";
    std::cout << "  Saved CSV -> sparsity_profile.csv\n";
    return 0;
}
