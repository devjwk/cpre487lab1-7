<div align="center">

<!-- SHARP-CORNERED SLIDE-STYLE BADGE HEADER -->
<p>
  <img src="https://img.shields.io/badge/CPRE_4870-HARDWARE_DESIGN_FOR_ML-B91C1C?style=flat-square&logoColor=white" alt="CPRE 4870"/>
  <img src="https://img.shields.io/badge/PLATFORM-ZEDBOARD_ZYNQ--7020-1E293B?style=flat-square" alt="ZedBoard"/>
  <img src="https://img.shields.io/badge/TEAM_06-JONGWOO_KIM-475569?style=flat-square" alt="Team 06"/>
</p>

# Hardware Design for Machine Learning (CPRE 4870)
### ARM FP32(`2,176 ms`)에서 희소 75 MHz FPGA 가속기(`334 ms`)까지의 전체 여정

<p>
  <img src="https://img.shields.io/badge/전체_가속-Lab_2_대비_6.5x-B91C1C?style=flat-square" alt="6.5x Speedup"/>
  <img src="https://img.shields.io/badge/FPGA_가속-Lab_7_대비_2.81x-991B1B?style=flat-square" alt="2.81x FPGA"/>
  <img src="https://img.shields.io/badge/에너지_절감--53.0%25_(0.57_J)-1E293B?style=flat-square" alt="-53% Energy"/>
  <img src="https://img.shields.io/badge/클럭_안정성-75_MHz_(+0.378_ns)-334155?style=flat-square" alt="75 MHz"/>
  <img src="https://img.shields.io/badge/정확도-100%25_무손실-7F1D1D?style=flat-square" alt="Lossless"/>
</p>

<p>
  <strong>언어 선택:</strong>
  &nbsp;<a href="README.md">🇺🇸 English (README.md)</a>
  &nbsp;|&nbsp;
  <strong>🇰🇷 한국어 (README_KR.md)</strong>
  &nbsp;|&nbsp;
  <a href="term_project/docs/CPRE4870_Term_Project_Slides_KR.pdf">📄 전체 슬라이드 PDF (KR)</a>
  &nbsp;|&nbsp;
  <a href="term_project/docs/CPRE4870_Term_Project_Slides_EN.pdf">📄 Full Slide Deck PDF (EN)</a>
</p>

</div>

---

> [!IMPORTANT]
> **한 줄 요약** — Lab 1–7과 Term Project(`v0 → v1 → v2 → v3`)를 통해 실제 Digilent ZedBoard(Zynq-7020) 위에서 CNN 추론 시스템을 바닥부터 설계하여, 정확도 손실 없이 **추론 시간 6.5× 단축**(`2,176 → 334 ms/img`)과 **에너지 53% 절감**(`1.22 → 0.57 J/img`)을 달성했습니다.

---

## 01 · 한 학기 전체 로드맵 — 앞 단계의 병목을 다음 단계가 해결하는 구조

![전체 저장소 로드맵 — Lab 1부터 Term Project v3까지](term_project/docs/slide_repo_lab1_to_term_kr.png)

```mermaid
flowchart LR
    L1["Lab 1: TF GPU<br/>Conv가 MAC 99.6%"] --> L2["Lab 2: ARM FP32<br/>2,176 ms 기준선"]
    L2 --> L3["Lab 3: VHDL MAC<br/>8비트 IP + ILA"]
    L3 --> L4["Lab 4: INT8 양자화<br/>4배 축소 · 24.2%"]
    L4 --> L5["Lab 5: AXI-FIFO<br/>29,033 ms 통신 병목!"]
    L5 --> L6["Lab 6: 타일링/SIMD<br/>데이터 재사용 원리"]
    L6 --> L7["Lab 7 (v0): FPGA<br/>CDMA+4PE = 719 ms"]
    L7 --> TP["Term Project (v1-v3)<br/>스킵+75M = 334 ms"]

    style L1 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L2 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L3 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L4 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L5 fill:#FEF2F2,stroke:#B91C1C,color:#7F1D1D
    style L6 fill:#F8FAFC,stroke:#475569,color:#1E293B
    style L7 fill:#1E293B,stroke:#1E293B,color:#FFFFFF
    style TP fill:#B91C1C,stroke:#7F1D1D,color:#FFFFFF
```

### 단계별 구현 내용 및 핵심 학습 포인트

| 단계 | 폴더 | 직면한 문제(병목) | 무엇을 구현했나 | 핵심적으로 배운 개념 | 실제 측정 결과 |
| :--- | :---: | :--- | :--- | :--- | :--- |
| **Lab 1** | *(사전분석)* | CNN에서 어디가 가장 느린가? | TensorFlow GPU 레이어별 MAC 프로파일링 | 최적화 전 병목 측정: `Conv1–6`이 연산 대부분 | `Conv1–6` = 전체 MAC **99.6%** (`56.8 ms`) |
| **Lab 2** | [`lab2/`](lab2/) | 임베디드 CPU 기준선 필요 | ARM Cortex-A9용 C++ FP32 추론 프레임워크 | 임베디드 메모리 배치와 출력 수치 검증 | ZedBoard **2,176 ms/img** |
| **Lab 3** | [`lab3/`](lab3/) | FPGA 전용 연산기 필요 | VHDL 8비트 `staged_mac` / `piped_mac` IP | 파이프라이닝, AXI-Stream 핸드셰이크, ILA 디버깅 | 테스트 **7/7 PASS** · 보드 ILA 검증 |
| **Lab 4** | [`lab4/`](lab4/) | FP32 모델 용량이 너무 큼 | 1,000장 기반 INT8 / INT4 / INT2 양자화 분석 | 비트 폭 vs. 정확도 트레이드오프 (`Q = round(x/S) + Z`) | FP32 `23.2%` → **INT8 `24.2%`** (4배 축소) |
| **Lab 5** | [`lab5/`](lab5/) | FIFO로 MAC만 보내면 빨라질까? | ARM INT8 vs. AXI-FIFO 하드웨어 오프로드 | **I/O 병목 교훈**: 1워드씩 CPU-FPGA 전송 시 역효과 | SW **1,372 ms** vs. FIFO **29,033 ms** |
| **Lab 6** | [`lab6/`](lab6/) | 메모리 재사용을 어떻게 높일까? | 루프 타일링, 캐시 블로킹, 16스레드 SIMD | 메모리 계층 구조와 데이터 지역성(Locality) | ARM **2,122 ms** \| Linux 16T **3.46 ms** (`29.1×`) |
| **Lab 7 (`v0`)** | [`lab7/`](lab7/) | 통신 병목 없이 FPGA에 데이터를 공급하려면? | **AXI CDMA + 온칩 BRAM + 4-PE OS FPGA** | Output-Stationary 1→4 브로드캐스트 + 버스트 DMA | **719.0 ms** (`FPGA 655 ms`, `1.22 J`, `23.8%`) |
| **Term (`v1–v3`)** | [`term_project/`](term_project/) | **전체 MAC의 70.1%가 0 곱셈!** | **비트마스크 0-스킵 + 75 MHz + 압축 코덱 RTL** | 희소성 공동설계, 타이밍 클로저, 무손실 압축 하드웨어 | **333.7 ms** (`FPGA 233 ms`, **`0.57 J`**) |

---

## 02 · Term Project 4단계 시각화 스토리 (`v0 → v1 → v2 → v3`)

모든 Iteration은 **프로파일링 → 사전 모델링 → VHDL 구현 → 실제 ZedBoard 측정 → 다음 병목 발견**의 공학 사이클로 진행되었습니다.

### Iteration 0 & 1 — 숨겨진 낭비 발견 & 1,000장 희소성·압축 탐색 (DSE)

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter0_story_kr.png" alt="Iter 0 Story KR" width="100%"/>
      <p><strong>Iter 0 — 출발점 (Lab 7 v0):</strong> Lab 7은 1억 3,102만 MAC을 무조건 다 계산(<code>655 ms</code>). ReLU 때문에 활성화 값의 <strong>70.1%가 0</strong>이라 연산 대부분이 헛돌고 있었습니다.</p>
    </td>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter1_dse_kr.png" alt="Iter 1 DSE KR" width="100%"/>
      <p><strong>Iter 1 — 1,000장 전수 분석:</strong> 최악 이미지 기준 Conv2 버퍼를 <code>64 KB</code> 이하로 안전하게 줄이는 방식은 <code>1-bit Bitmask</code>(<code>55.7 KB</code>)뿐이며, <code>O(1)</code> 즉시 스킵까지 동시에 지원합니다.</p>
    </td>
  </tr>
</table>

### Iteration 2 (`v1`) — 0사이클 프리페치 0-스킵 하드웨어 & ZedBoard 실측

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter2_design_kr.png" alt="Iter 2 Design KR" width="100%"/>
      <p><strong>하드웨어 설계 (v1):</strong> 듀얼 뱅크 <code>bitmask_bram.vhd</code>(8 BRAM36) + <code>index_gen.vhd</code> 0사이클 선읽기 + 무손실 <code>(in_q - zi) * w_q</code> MAC 추가 — <strong>외부 포트·BD 변경 0건</strong>.</p>
    </td>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter2_results_kr.png" alt="Iter 2 Results KR" width="100%"/>
      <p><strong>ZedBoard 실측 (v1 @ 50 MHz):</strong> 0 연산 <strong>68.8%</strong> 스킵 → FPGA 시간 41% 단축(<code>655 → 387 ms</code>), 에너지 30% 절감(<code>1.22 → 0.85 J</code>), 3/3 정확도 100% 일치. <em>새 병목 발견:</em> WNS <code>+0.002 ns</code> 한계!</p>
    </td>
  </tr>
</table>

### Iteration 3 (`v2`) & Iteration 4 (`v3`) — 타이밍 다이어트(`75 MHz`) & 무손실 압축 코덱 RTL

<table>
  <tr>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter3_timing_kr.png" alt="Iter 3 Timing KR" width="100%"/>
      <p><strong>Iter 3 (v2 @ 75 MHz):</strong> 주소 직렬 계산을 병렬 <code>r_row_base</code> + 평탄화 5비트 인코더로 분리(<code>~6.1 ns</code> 단축). <strong>75 MHz(<code>+0.378 ns</code> WNS)</strong> 깔끔 통과 → <strong>전체 333.7 ms / FPGA 233.3 ms(2.81×) / 0.57 J(-53%)</strong>.</p>
    </td>
    <td width="50%" valign="top">
      <img src="term_project/docs/slide_iter4_compression_kr.png" alt="Iter 4 Codec RTL KR" width="100%"/>
      <p><strong>Iter 4 (v3 압축 코덱 RTL):</strong> Eyeriss <code>k=4</code> RLC vs. <code>1-bit Bitmask</code> 코덱 100 MHz OOC 실측 합성. Bitmask는 고작 <strong>43 LUT(0.08%)</strong>, <strong>274 MHz</strong>로 동작하며 <strong>Conv2 BRAM 2× 절감</strong>을 입증.</p>
    </td>
  </tr>
</table>

---

## 03 · 버전별 최종 실측 요약 (`v0 → v1 → v2 → v3`)

| 버전 | 설계 변경 | 클럭 / WNS | LUT (%) | BRAM (%) | 소비전력 | ZedBoard 전체 | FPGA Conv | 이미지당 에너지 | 정확도 |
| :--- | :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| **`v0`** | Lab 7 Dense 4-PE 기준 | `50 MHz` / `+4.035 ns` | `8.04%` (`4,275`) | `48.57%` (`68`) | `1.694 W` | `719.0 ms` (`1.00×`) | `655.0 ms` | `1.218 J` | `23.8%` Top-1 |
| **`v1`** | 1-bit Bitmask + 0사이클 스킵 | `50 MHz` / `+0.002 ns` | `8.95%` (`4,764`) | `54.29%` (`76`) | `1.699 W` | `500.7 ms` (`1.44×`) | `386.7 ms` (`1.69×`) | `0.851 J` (`-30.1%`) | 3/3 일치 |
| **`v2`** | **타이밍 다이어트 + 75 MHz** | **`75 MHz`** / **`+0.378 ns`** | `9.30%` (`4,948`) | `54.29%` (`76`) | `1.714 W` | **`333.7 ms` (`2.15×`)** | **`233.3 ms` (`2.81×`)** | **`0.572 J` (`-53.0%`)** | **3/3 일치** |
| **`v3`** | RLC-4 vs. Bitmask 코덱 | `100 MHz` (`298 / 274 MHz`) | `0.07% / 0.08%` (`36 / 43`) | `0%` (`0`) | `0.103 W` | — | — | Conv2 최악: `66.4` vs. **`55.7 KB`** | **무손실** |

---

## 04 · 핵심 정리 슬라이드 4장 (펼쳐보기)

<details>
<summary><strong>핵심 요약 슬라이드 4장 보기 (전체 논리 흐름 · 예측 vs 실측 · 장단점 · 코드 변화)</strong></summary>
<br/>
<table>
  <tr>
    <td width="50%"><img src="term_project/docs/slide_summary_1_logic_kr.png" alt="요약 1 논리" width="100%"/></td>
    <td width="50%"><img src="term_project/docs/slide_summary_2_pred_vs_real_kr.png" alt="요약 2 예측 vs 실측" width="100%"/></td>
  </tr>
  <tr>
    <td width="50%"><img src="term_project/docs/slide_summary_3_pros_cons_kr.png" alt="요약 3 장단점" width="100%"/></td>
    <td width="50%"><img src="term_project/docs/slide_summary_4_code_story_kr.png" alt="요약 4 코드 변화" width="100%"/></td>
  </tr>
</table>
</details>

---

## 05 · 저장소 폴더 지도 & 바로가기

| 폴더 / 파일 | 설명 |
| :--- | :--- |
| [`term_project/README.md`](term_project/README.md) | Term Project 상세 폴더 구조 및 Vivado / Vitis / xsim 빌드·실행 명령어 |
| [`term_project/EXPERIMENT_LOG.md`](term_project/EXPERIMENT_LOG.md) | `v0 → v1 → v2 → v3` 전체 실험 기록 및 ZedBoard·Vivado 원본 로그 |
| [`term_project/hw/hdl/`](term_project/hw/hdl/) | 수정된 VHDL 가속기 RTL (`bitmask_bram.vhd`, `index_gen.vhd`, `conv_mac.vhd`, `output_storage.vhd`, `compression/`) |
| [`term_project/sw/src/`](term_project/sw/src/) | ZedBoard 베어메탈 C++ 드라이버 (`MLP.h`, `Lab7Accel.h`, `ML.cpp`) |
| [`term_project/results/`](term_project/results/) | Vivado 2020.1 Post-Impl 리포트 15개 (`v0_baseline/`, `v1_zeroskip/`, `v2_timing/`, `v3_compression/`) |
| [`lab2/`](lab2/) – [`lab7/`](lab7/) | 학기 중 단계별 Lab 소스 (ARM FP32 → VHDL MAC → INT8 양자화 → AXI-FIFO → 타일링/SIMD → 4-PE FPGA) |
| [`reports/`](reports/) | Lab 3–7 보고서 초안 및 그림 자료 |
