#pragma once

#include <cstddef>

#include "Types.h"

#if defined(ZEDBOARD) && defined(USE_LAB5_FIFO)
#include "xil_io.h"
#include "xllfifo_hw.h"
#include "xparameters.h"
#define MAC_FIFO_BASE XPAR_AXI_FIFO_MM_S_0_BASEADDR
#endif

namespace ML {

constexpr std::size_t MAC_MAX_WORDS = 256;  // 한 패킷에 보내는 최대 word 수
#ifndef MAC_BITS
constexpr int MAC_BITS = 8;                 // 기본 8비트 MAC (컴파일 플래그 -DMAC_BITS=4 또는 2 로도 변경 가능)
#endif

// word 안에서 pos 위치의 bits 비트를 부호 있는 수로 꺼냄
inline i32 macField(ui32 word, int pos, int bits) {
    const i32 signBit = 1 << (bits - 1);
    return (static_cast<i32>((word >> pos) & ((1u << bits) - 1)) ^ signBit) - signBit;
}

#if defined(ZEDBOARD) && defined(USE_LAB5_FIFO)

// 보드: FIFO로 word들을 보내고 MAC 결과 1개를 받음
inline i32 macSend(const ui32* words, std::size_t n) {
    for (std::size_t i = 0; i < n; i++) {
        Xil_Out32(MAC_FIFO_BASE + XLLF_TDFD_OFFSET, words[i]);
    }
    Xil_Out32(MAC_FIFO_BASE + XLLF_TLF_OFFSET, n * 4);  // 길이(바이트) 기록 = TLAST

    while (Xil_In32(MAC_FIFO_BASE + XLLF_RDFO_OFFSET) == 0) {}
    ui32 data = 0;
    while (true) {
        ui32 length = Xil_In32(MAC_FIFO_BASE + XLLF_RLF_OFFSET);
        for (ui32 i = 0; i < (length & 0x7FFFFFFFUL); i += 4) {
            data = Xil_In32(MAC_FIFO_BASE + XLLF_RDFD_OFFSET);
        }
        if (!(length & (1u << 31))) break;
    }
    return static_cast<i32>(data);
}

#else

// PC: 같은 계산을 소프트웨어로 수행하는 MAC 모델
inline i32 macSend(const ui32* words, std::size_t n) {
    i32 acc = 0;
    for (std::size_t i = 0; i < n; i++) {
        acc += macField(words[i], MAC_BITS, MAC_BITS) * macField(words[i], 0, MAC_BITS);
    }
    return acc;
}

#endif

// sum(weights[i] * acts[i]) 를 MAC으로 계산. 256개를 넘으면 패킷을 나눠 부분합을 더함
inline i32 macGroup(const i8* weights, const i8* acts, std::size_t n) {
    static ui32 words[MAC_MAX_WORDS];  // 보드 스택이 작아서 static
    const ui32 mask = (1u << MAC_BITS) - 1;
    i32 acc = 0;
    for (std::size_t done = 0; done < n; done += MAC_MAX_WORDS) {
        const std::size_t count = (n - done < MAC_MAX_WORDS) ? n - done : MAC_MAX_WORDS;
        for (std::size_t i = 0; i < count; i++) {
            words[i] = ((static_cast<ui32>(weights[done + i]) & mask) << MAC_BITS) |
                        (static_cast<ui32>(acts[done + i]) & mask);
        }
        acc += macSend(words, count);
    }
    return acc;
}

#ifndef ZEDBOARD
// PC software model of the Spatial Accumulation variable_mac.vhd
inline i32 macSendVariable(const ui32* words, std::size_t n) {
    i32 acc = 0;
    for (std::size_t i = 0; i < n; i++) {
        ui32 w = words[i];
        ui32 mode = (w >> 16) & 0x3u;
        if (mode == 2u) {
            acc += macField(w, 8, 8) * macField(w, 0, 8);
        } else if (mode == 1u) {
            acc += macField(w, 4, 4) * macField(w, 0, 4);
            acc += macField(w, 12, 4) * macField(w, 8, 4);
        } else {
            acc += macField(w, 2, 2) * macField(w, 0, 2);
            acc += macField(w, 6, 2) * macField(w, 4, 2);
            acc += macField(w, 10, 2) * macField(w, 8, 2);
            acc += macField(w, 14, 2) * macField(w, 12, 2);
        }
    }
    return acc;
}
#endif

// Spatial variable_mac packing:
//   8-bit (mode=10): 1 pair per 32-bit word
//   4-bit (mode=01): 2 pairs per 32-bit word (2x fewer FIFO writes)
//   2-bit (mode=00): 4 pairs per 32-bit word (4x fewer FIFO writes)
inline i32 macGroupVariable(const i8* weights, const i8* acts, std::size_t n, int bits) {
    static ui32 words[MAC_MAX_WORDS];
    const std::size_t lanes = (bits == 2) ? 4 : (bits == 4 ? 2 : 1);
    const ui32 mode = (bits == 2) ? 0u : (bits == 4 ? 1u : 2u);
    const ui32 mask = (1u << bits) - 1;
    i32 acc = 0;

    std::size_t idx = 0;
    while (idx < n) {
        std::size_t wcount = 0;
        while (idx < n && wcount < MAC_MAX_WORDS) {
            ui32 word = mode << 16;
            for (std::size_t lane = 0; lane < lanes && idx < n; ++lane, ++idx) {
                ui32 pair = ((static_cast<ui32>(weights[idx]) & mask) << bits) |
                             (static_cast<ui32>(acts[idx]) & mask);
                word |= pair << (lane * 2 * bits);
            }
            words[wcount++] = word;
        }
#ifdef ZEDBOARD
        acc += macSend(words, wcount);
#else
        acc += macSendVariable(words, wcount);
#endif
    }
    return acc;
}

}  // namespace ML