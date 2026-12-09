#include <algorithm>
#include <cmath>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <map>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

#include "Config.h"
#include "Lab7Accel.h"
#include "MLP.h"
#include "Model.h"
#include "Types.h"
#include "Utils.h"
#include "layers/Convolutional.h"
#include "layers/Dense.h"
#include "layers/Flatten.h"
#include "layers/Layer.h"
#include "layers/MaxPooling.h"
#include "layers/Softmax.h"

#ifdef ZEDBOARD
#include <ff.h>
#include <file_transfer/file_transfer.h>
#endif

namespace ML {

struct QuantParams {
    fp32 si;
    fp32 sw;
    i32 zi;
};

static std::string readTextFile(const Path& path) {
#ifdef ZEDBOARD
    FIL file;
    if (f_open(&file, path.c_str(), FA_READ) != FR_OK) {
        throw std::runtime_error("Failed to open text file on SD: " + std::string(path.c_str()));
    }
    const FSIZE_t sz = f_size(&file);
    std::string content(static_cast<std::size_t>(sz), '\0');
    UINT bytesRead = 0;
    if (f_read(&file, &content[0], static_cast<UINT>(sz), &bytesRead) != FR_OK) {
        f_close(&file);
        throw std::runtime_error("Failed to read text file on SD: " + std::string(path.c_str()));
    }
    f_close(&file);
    content.resize(bytesRead);
    return content;
#else
    std::ifstream file(path.c_str());
    if (!file.is_open()) {
        throw std::runtime_error("Failed to open quantization.csv: " + std::string(path.c_str()));
    }
    std::ostringstream oss;
    oss << file.rdbuf();
    return oss.str();
#endif
}

static std::map<std::string, QuantParams> loadQuantizationParams(const Path& csvPath) {
    std::istringstream file(readTextFile(csvPath));
    std::map<std::string, QuantParams> params;
    std::string line;
    std::getline(file, line); // header: layer,Si,Sw,Sb,zi
    while (std::getline(file, line)) {
        if (!line.empty() && line.back() == '\r') line.pop_back();
        if (line.empty()) continue;
        std::stringstream ss(line);
        std::string name, siStr, swStr, sbStr, ziStr;
        std::getline(ss, name, ',');
        std::getline(ss, siStr, ',');
        std::getline(ss, swStr, ',');
        std::getline(ss, sbStr, ',');
        std::getline(ss, ziStr, ',');
        params[name] = QuantParams{
            std::stof(siStr),
            std::stof(swStr),
            std::stoi(ziStr)
        };
    }
    return params;
}

static Model buildQuantizedModel(const Path& modelPath, const std::map<std::string, QuantParams>& q) {
    Model model;
    const auto& qC1 = q.at("conv1");
    const auto& qC2 = q.at("conv2");
    const auto& qC3 = q.at("conv3");
    const auto& qC4 = q.at("conv4");
    const auto& qC5 = q.at("conv5");
    const auto& qC6 = q.at("conv6");
    const auto& qD1 = q.at("dense1");
    const auto& qD2 = q.at("dense2");

    // Layer 0: Conv1
    model.addLayer<ConvolutionalLayer>(
        LayerParams{sizeof(i8), {64, 64, 3}},
        LayerParams{sizeof(i8), {60, 60, 32}},
        LayerParams{sizeof(i8), {5, 5, 3, 32}, modelPath / "conv1_weights.bin"},
        LayerParams{sizeof(i32), {32}, modelPath / "conv1_biases.bin"},
        qC1.si, qC1.sw, qC1.zi, qC2.si, qC2.zi, 8
    );
    // Layer 1: Conv2
    model.addLayer<ConvolutionalLayer>(
        LayerParams{sizeof(i8), {60, 60, 32}},
        LayerParams{sizeof(i8), {56, 56, 32}},
        LayerParams{sizeof(i8), {5, 5, 32, 32}, modelPath / "conv2_weights.bin"},
        LayerParams{sizeof(i32), {32}, modelPath / "conv2_biases.bin"},
        qC2.si, qC2.sw, qC2.zi, qC3.si, qC3.zi, 8
    );
    // Layer 2: MaxPool1
    model.addLayer<MaxPoolingLayer>(
        LayerParams{sizeof(i8), {56, 56, 32}},
        LayerParams{sizeof(i8), {28, 28, 32}},
        true
    );
    // Layer 3: Conv3
    model.addLayer<ConvolutionalLayer>(
        LayerParams{sizeof(i8), {28, 28, 32}},
        LayerParams{sizeof(i8), {26, 26, 64}},
        LayerParams{sizeof(i8), {3, 3, 32, 64}, modelPath / "conv3_weights.bin"},
        LayerParams{sizeof(i32), {64}, modelPath / "conv3_biases.bin"},
        qC3.si, qC3.sw, qC3.zi, qC4.si, qC4.zi, 8
    );
    // Layer 4: Conv4
    model.addLayer<ConvolutionalLayer>(
        LayerParams{sizeof(i8), {26, 26, 64}},
        LayerParams{sizeof(i8), {24, 24, 64}},
        LayerParams{sizeof(i8), {3, 3, 64, 64}, modelPath / "conv4_weights.bin"},
        LayerParams{sizeof(i32), {64}, modelPath / "conv4_biases.bin"},
        qC4.si, qC4.sw, qC4.zi, qC5.si, qC5.zi, 8
    );
    // Layer 5: MaxPool2
    model.addLayer<MaxPoolingLayer>(
        LayerParams{sizeof(i8), {24, 24, 64}},
        LayerParams{sizeof(i8), {12, 12, 64}},
        true
    );
    // Layer 6: Conv5
    model.addLayer<ConvolutionalLayer>(
        LayerParams{sizeof(i8), {12, 12, 64}},
        LayerParams{sizeof(i8), {10, 10, 64}},
        LayerParams{sizeof(i8), {3, 3, 64, 64}, modelPath / "conv5_weights.bin"},
        LayerParams{sizeof(i32), {64}, modelPath / "conv5_biases.bin"},
        qC5.si, qC5.sw, qC5.zi, qC6.si, qC6.zi, 8
    );
    // Layer 7: Conv6
    model.addLayer<ConvolutionalLayer>(
        LayerParams{sizeof(i8), {10, 10, 64}},
        LayerParams{sizeof(i8), {8, 8, 128}},
        LayerParams{sizeof(i8), {3, 3, 64, 128}, modelPath / "conv6_weights.bin"},
        LayerParams{sizeof(i32), {128}, modelPath / "conv6_biases.bin"},
        qC6.si, qC6.sw, qC6.zi, qD1.si, qD1.zi, 8
    );
    // Layer 8: MaxPool3
    model.addLayer<MaxPoolingLayer>(
        LayerParams{sizeof(i8), {8, 8, 128}},
        LayerParams{sizeof(i8), {4, 4, 128}},
        true
    );
    // Layer 9: Flatten
    model.addLayer<FlattenLayer>(
        LayerParams{sizeof(i8), {4, 4, 128}},
        LayerParams{sizeof(i8), {2048}}
    );
    // Layer 10: Dense1 (int8 -> int8, ReLU)
    model.addLayer<DenseLayer>(
        LayerParams{sizeof(i8), {2048}},
        LayerParams{sizeof(i8), {256}},
        LayerParams{sizeof(i8), {2048, 256}, modelPath / "dense1_weights.bin"},
        LayerParams{sizeof(i32), {256}, modelPath / "dense1_biases.bin"},
        true, qD1.si, qD1.sw, qD1.zi, qD2.si, qD2.zi, 8
    );
    // Layer 11: Dense2 (int8 -> fp32, no ReLU)
    model.addLayer<DenseLayer>(
        LayerParams{sizeof(i8), {256}},
        LayerParams{sizeof(fp32), {200}},
        LayerParams{sizeof(i8), {256, 200}, modelPath / "dense2_weights.bin"},
        LayerParams{sizeof(i32), {200}, modelPath / "dense2_biases.bin"},
        false, qD2.si, qD2.sw, qD2.zi, 1.0f, 0, 8
    );
    // Layer 12: Softmax
    model.addLayer<SoftmaxLayer>(
        LayerParams{sizeof(fp32), {200}},
        LayerParams{sizeof(fp32), {200}}
    );

    return model;
}

static size argmaxFp32(const LayerData& data) {
    size bestIdx = 0;
    fp32 bestVal = data.get<fp32>(0);
    const size n = data.getParams().flat_count();
    for (size i = 1; i < n; ++i) {
        const fp32 v = data.get<fp32>(i);
        if (v > bestVal) {
            bestVal = v;
            bestIdx = i;
        }
    }
    return bestIdx;
}

static void quantizeInputHwc(const LayerData& fp32Img, LayerData& int8Img, fp32 si, i32 zi) {
    const size n = fp32Img.getParams().flat_count();
    for (size i = 0; i < n; ++i) {
        i32 q = static_cast<i32>(std::lround(fp32Img.get<fp32>(i) * si)) + zi;
        if (q < -128) q = -128;
        if (q > 127) q = 127;
        int8Img.get<i8>(i) = static_cast<i8>(q);
    }
}

void runTests() {
    Path basePath("data");
    Path modelPath = basePath / "model_int8";
    auto qParams = loadQuantizationParams(modelPath / "quantization.csv");

#ifdef ZEDBOARD
    std::cout << "\n======================================================\n";
    std::cout << "  TERM PROJECT (v2 75 MHz) STEP 1: AXI CDMA + BRAM TEST\n";
    std::cout << "======================================================\n";
    runMemoryTest();
#endif

    Model model = buildQuantizedModel(modelPath, qParams);
    model.allocLayers();

    // Pre-pack Conv1..Conv6 weights and folded biases for the Lab 7 HW accelerator
    const auto& qC1 = qParams.at("conv1");
    const auto& qC2 = qParams.at("conv2");
    const auto& qC3 = qParams.at("conv3");
    const auto& qC4 = qParams.at("conv4");
    const auto& qC5 = qParams.at("conv5");
    const auto& qC6 = qParams.at("conv6");
    const auto& qD1 = qParams.at("dense1");

    std::vector<PackedConvLayer> hwConvLayers;
    // [Iter5 v4] Conv1 writes compressed 64 KB Bank 1; Conv2 reads compressed 64 KB Bank 1
    hwConvLayers.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[0]),
        {qC1.si, qC1.sw, qC2.si, qC1.zi, qC2.zi}, false, true, true,  false));
    hwConvLayers.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[1]),
        {qC2.si, qC2.sw, qC3.si, qC2.zi, qC3.zi}, true,  true, false, true)); // Fused MaxPool1 + Compressed Input
    hwConvLayers.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[3]),
        {qC3.si, qC3.sw, qC4.si, qC3.zi, qC4.zi}, false, true));
    hwConvLayers.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[4]),
        {qC4.si, qC4.sw, qC5.si, qC4.zi, qC5.zi}, true,  true)); // Fused MaxPool2
    hwConvLayers.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[6]),
        {qC5.si, qC5.sw, qC6.si, qC5.zi, qC6.zi}, false, true));
    hwConvLayers.push_back(packConvLayer(static_cast<const ConvolutionalLayer&>(model[7]),
        {qC6.si, qC6.sw, qD1.si, qC6.zi, qD1.zi}, true,  true)); // Fused MaxPool3

    std::cout << "\n======================================================\n";
    std::cout << "  TERM PROJECT (v2 75 MHz) STEP 2: SW vs HW INFERENCE\n";
    std::cout << "======================================================\n";

    LayerData conv6PoolHwc(LayerParams{sizeof(i8), {4, 4, 128}});
    conv6PoolHwc.allocData();

    double totalSwMs = 0.0;
    double totalDenseConvMs = 0.0;
    double totalHwConvMs = 0.0;
    double totalHwTailMs = 0.0;
    double totalHwAllMs = 0.0;

    // [Iter3.5 v2] Added: Accumulate per-layer Dense vs Sparse telemetry across 3 images
    LayerTelemetry sumDenseLayer[6];
    LayerTelemetry sumSparseLayer[6];
    uint64_t totalByteMismatches = 0;
    uint64_t totalBytesChecked = 0;

    for (int imgIdx = 0; imgIdx < 3; ++imgIdx) {
        std::string imgName = "image_" + std::to_string(imgIdx) + ".bin";
        LayerData fp32Img(LayerParams{sizeof(fp32), {64, 64, 3}}, basePath / imgName.c_str());
        fp32Img.loadData();

        // 1) Software INT8 baseline
        LayerData int8ImgHwc(LayerParams{sizeof(i8), {64, 64, 3}});
        int8ImgHwc.allocData();
        quantizeInputHwc(fp32Img, int8ImgHwc, qC1.si, qC1.zi);

        Timer swTimer("SW_INT8");
        swTimer.start();
        const LayerData& swOutRef = model.inference(int8ImgHwc, Layer::InfType::NAIVE);
        swTimer.stop();
        std::vector<fp32> swProbs(200);
        for (size i = 0; i < 200; ++i) swProbs[i] = swOutRef.get<fp32>(i);
        const size swClass = argmaxFp32(swOutRef);

        // 2) Hardware Dense Mode @ 75 MHz (skip_enable = 0) — isolates pure clock vs sparsity gain
        std::vector<i8> inputChw;
        std::vector<i8> denseOutputChw;
        LayerTelemetry denseLayerStats[6];
        quantizeInputHwcToChw(fp32Img, inputChw, qC1.si, qC1.zi);

        Timer denseConvTimer("HW_DENSE_CONV");
        denseConvTimer.start();
        runConvPipelineHW(hwConvLayers, inputChw, denseOutputChw, nullptr, nullptr, false, denseLayerStats);
        denseConvTimer.stop();

        // 3) Hardware Sparse Zero-Skip Mode @ 75 MHz (skip_enable = 1)
        std::vector<i8> outputChw;
        LayerTelemetry sparseLayerStats[6];

        Timer totalTimer("HW_TOTAL");
        Timer convTimer("HW_CONV");
        Timer tailTimer("HW_TAIL");

        uint64_t skippedMacs = 0;
        uint64_t totalMacs = 0;

        totalTimer.start();
        quantizeInputHwcToChw(fp32Img, inputChw, qC1.si, qC1.zi);

        convTimer.start();
        runConvPipelineHW(hwConvLayers, inputChw, outputChw, &skippedMacs, &totalMacs, true, sparseLayerStats);
        convTimer.stop();

        tailTimer.start();
        transposeChwToHwc(outputChw, conv6PoolHwc, 4, 4, 128);
        model[9].computeNaive(conv6PoolHwc);                  // Flatten
        model[10].computeNaive(model[9].getOutputData());     // Dense1
        model[11].computeNaive(model[10].getOutputData());    // Dense2
        model[12].computeNaive(model[11].getOutputData());    // Softmax
        tailTimer.stop();
        totalTimer.stop();

        // Bit-exact comparison between Dense HW and Sparse HW Conv6+Pool3 output tensors
        uint64_t imgMismatches = 0;
        const size cmpBytes = std::min(denseOutputChw.size(), outputChw.size());
        for (size bi = 0; bi < cmpBytes; ++bi) {
            if (denseOutputChw[bi] != outputChw[bi]) ++imgMismatches;
        }
        totalByteMismatches += imgMismatches;
        totalBytesChecked += cmpBytes;

        for (int li = 0; li < 6; ++li) {
            sumDenseLayer[li].ms          += denseLayerStats[li].ms;
            sumDenseLayer[li].skippedMacs += denseLayerStats[li].skippedMacs;
            sumDenseLayer[li].totalMacs   += denseLayerStats[li].totalMacs;
            sumSparseLayer[li].ms          += sparseLayerStats[li].ms;
            sumSparseLayer[li].skippedMacs += sparseLayerStats[li].skippedMacs;
            sumSparseLayer[li].totalMacs   += sparseLayerStats[li].totalMacs;
        }

        // [Iter3 v2] Added: Print HW zero-skipping telemetry AFTER timers stop (no UART overhead in ms)
        if (totalMacs > 0) {
            const double skipPct = 100.0 * static_cast<double>(skippedMacs) / static_cast<double>(totalMacs);
            std::cout << "[v2 HW Zero-Skip] Skipped MACs: " << skippedMacs
                      << " / " << totalMacs << " (" << skipPct << "% skipped, "
                      << "DenseVsSparse byteMismatches=" << imgMismatches << "/" << cmpBytes << ")\n";
        }

        const LayerData& hwOut = model[12].getOutputData();
        const size hwClass = argmaxFp32(hwOut);

        fp32 maxAbsDiff = 0.0f;
        for (size i = 0; i < 200; ++i) {
            fp32 d = std::fabs(hwOut.get<fp32>(i) - swProbs[i]);
            if (d > maxAbsDiff) maxAbsDiff = d;
        }

        totalSwMs += swTimer.milliseconds;
        totalDenseConvMs += denseConvTimer.milliseconds;
        totalHwConvMs += convTimer.milliseconds;
        totalHwTailMs += tailTimer.milliseconds;
        totalHwAllMs += totalTimer.milliseconds;

        std::cout << std::fixed << std::setprecision(3);
        std::cout << "[image_" << imgIdx << "] SW=" << swTimer.milliseconds << " ms (cls " << swClass << ") | "
                  << "HW Dense75M=" << denseConvTimer.milliseconds << " ms | "
                  << "HW Sparse75M Total=" << totalTimer.milliseconds << " ms (Conv=" << convTimer.milliseconds
                  << " ms, Tail=" << tailTimer.milliseconds << " ms, cls " << hwClass
                  << ", maxProbDiff=" << maxAbsDiff << ")\n";
    }

    const double avgSw = totalSwMs / 3.0;
    const double avgDenseConv = totalDenseConvMs / 3.0;
    const double avgHwConv = totalHwConvMs / 3.0;
    const double avgHwTail = totalHwTailMs / 3.0;
    const double avgHw = totalHwAllMs / 3.0;

    std::cout << "\n========================================================================\n";
    std::cout << "  PER-LAYER ABLATION @ 75 MHz (3-IMAGE AVG): DENSE vs SPARSE ZERO-SKIP\n";
    std::cout << "========================================================================\n";
    std::cout << "  Layer | Dense75M(ms) | Sparse75M(ms) | Skip Speedup | HW Skip %\n";
    for (int li = 0; li < 6; ++li) {
        const double dMs = sumDenseLayer[li].ms / 3.0;
        const double sMs = sumSparseLayer[li].ms / 3.0;
        const double sp  = (sMs > 0.0) ? (dMs / sMs) : 1.0;
        const double sk  = (sumSparseLayer[li].totalMacs > 0)
            ? (100.0 * static_cast<double>(sumSparseLayer[li].skippedMacs) / static_cast<double>(sumSparseLayer[li].totalMacs))
            : 0.0;
        std::cout << "  Conv" << (li + 1) << " | "
                  << std::setw(12) << dMs << " | "
                  << std::setw(13) << sMs << " | "
                  << std::setw(11) << sp << "x | "
                  << std::setw(8) << sk << "%\n";
    }

    std::cout << "\n======================================================\n";
    std::cout << "  TERM PROJECT (v2 75 MHz) SUMMARY (3-IMAGE AVERAGE)\n";
    std::cout << "======================================================\n";
    std::cout << "  SW INT8 Avg Latency       : " << avgSw << " ms/img (" << (1000.0 / avgSw) << " img/s)\n";
    std::cout << "  HW Dense  @ 75 MHz (Conv) : " << avgDenseConv << " ms/img\n";
    std::cout << "  HW Sparse @ 75 MHz (Conv) : " << avgHwConv << " ms/img (Pure Skip Speedup: "
              << (avgDenseConv / avgHwConv) << "x)\n";
    std::cout << "  HW Sparse @ 75 MHz Total  : " << avgHw << " ms/img (" << (1000.0 / avgHw) << " img/s)\n";
    std::cout << "    - Dense/Tail (ARM)      : " << avgHwTail << " ms/img\n";
    std::cout << "  Speedup vs SW INT8        : " << (avgSw / avgHw) << "x\n";
    std::cout << "  Bit-Exact Dense==Sparse   : " << (totalBytesChecked - totalByteMismatches)
              << " / " << totalBytesChecked << " bytes identical (" << totalByteMismatches << " mismatches)\n";

    model.freeLayers();
    std::cout << "\n----- TERM PROJECT ML::runTests() COMPLETE -----\n";
}

} // namespace ML

#ifdef ZEDBOARD
extern "C"
int main() {
    try {
        static FATFS fatfs;
        if (f_mount(&fatfs, "/", 1) != FR_OK) {
            throw std::runtime_error("Failed to mount SD card. Is it plugged in?");
        }
        ML::runTests();
    } catch (const std::exception& e) {
        std::cerr << "\n\n----- EXCEPTION THROWN -----\n" << e.what() << '\n';
    }
    std::cout << "\n\n----- STARTING FILE TRANSFER SERVER -----\n";
    FileServer::start_file_transfer_server();
}
#else
int main() {
    ML::runTests();
}
#endif
