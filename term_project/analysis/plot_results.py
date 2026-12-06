#!/usr/bin/env python3
"""
Reproducible plotting script for CprE 4870 Term Project Final Report figures.
Run from term_project/ directory:
    python3 analysis/plot_results.py

Generates:
  - docs/fig2_ablation_per_layer.png  (75 MHz Dense vs Sparse per-layer & speedup decomposition)
  - docs/fig3_v3_codec_tradeoff.png   (1,000-image Conv2 worst-case buffer vs v3 Vivado OOC cost)
"""
import os
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
import numpy as np

SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
DOCS_DIR = os.path.abspath(os.path.join(SCRIPT_DIR, "..", "docs"))

plt.rcParams['font.family'] = 'DejaVu Sans'
plt.rcParams['axes.unicode_minus'] = False

CRIMSON    = "#B91C1C"
DARK_RED   = "#7F1D1D"
LIGHT_RED  = "#F87171"
SLATE_DARK = "#1E293B"
SLATE_MID  = "#475569"
SLATE_LT   = "#94A3B8"
BORDER     = "#CBD5E1"


def make_fig2_ablation():
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.5, 4.8), dpi=300)
    fig.patch.set_facecolor('white')

    labels = ["v0 Dense\n(50 MHz)", "v1 Sparse\n(50 MHz)", "v2 Dense\n(75 MHz)", "v2 Sparse\n(75 MHz)"]
    fpga_ms = [655.0, 386.7, 424.0, 230.7]
    colors  = [SLATE_DARK, LIGHT_RED, SLATE_MID, CRIMSON]
    x = np.arange(len(labels))
    bars = ax1.bar(x, fpga_ms, width=0.55, color=colors, edgecolor='none')

    notes = ["1.00×", "1.69×\n(Skip only)", "1.54×\n(Clock only)", "2.84×\n(Clock × Skip)"]
    for i, (b, v, n) in enumerate(zip(bars, fpga_ms, notes)):
        ax1.text(i, v * 0.48, f"{v:.1f} ms\n{n}", ha='center', va='center',
                 fontsize=8.3, fontweight='bold', color='white')

    ax1_e = ax1.twinx()
    ex = [0, 1, 3]
    ey = [1.218, 0.851, 0.572]
    ax1_e.plot(ex, ey, color=DARK_RED, marker='o', linewidth=2.2, markersize=6.5,
               linestyle='--', label="Energy / Image (J)")
    for xi, yi in zip(ex, ey):
        ax1_e.text(xi, yi + 0.055, f"{yi:.2f} J", ha='center', va='bottom',
                   fontsize=8.3, fontweight='bold', color=DARK_RED,
                   bbox=dict(boxstyle='square,pad=0.18', facecolor='white', edgecolor='none', alpha=0.85))
    ax1_e.set_ylim(0, 1.48)
    ax1_e.set_ylabel("Energy per Image (J)", fontsize=9, fontweight='bold', color=DARK_RED)
    ax1_e.tick_params(axis='y', colors=DARK_RED, labelsize=8.5)
    ax1_e.spines['top'].set_visible(False)

    ax1.set_ylim(0, 920)
    ax1.set_xticks(x)
    ax1.set_xticklabels(labels, fontsize=8.5, fontweight='bold', color=SLATE_DARK)
    ax1.set_ylabel("FPGA Conv1–6 Latency (ms)", fontsize=9, fontweight='bold', color=SLATE_DARK)
    ax1.set_title("(a) FPGA Speedup Decomposition: Clock vs. Zero-Skipping",
                  fontsize=10, fontweight='bold', color=SLATE_DARK, pad=10)
    ax1.yaxis.grid(True, linestyle='--', alpha=0.35, color=BORDER)
    ax1.set_axisbelow(True)
    ax1.spines['top'].set_visible(False)

    layers = ["Conv1\n(Bypass)", "Conv2", "Conv3", "Conv4", "Conv5", "Conv6"]
    dense_l  = [28.0, 260.0, 40.0, 69.0, 12.0, 15.0]
    sparse_l = [28.0, 133.3, 20.7, 34.3,  6.0,  8.3]
    skips    = [0.0,  70.5,  78.4, 82.9, 74.7, 72.1]
    sp_mult  = [1.00, 1.95,  1.94, 2.01, 2.00, 1.80]

    xl = np.arange(len(layers))
    w = 0.36
    ax2.bar(xl - w/2, dense_l,  width=w, color=SLATE_MID, label="Dense @ 75 MHz (skip=0)")
    ax2.bar(xl + w/2, sparse_l, width=w, color=CRIMSON,   label="Sparse @ 75 MHz (skip=1)")

    for i, (d, s, m, sk) in enumerate(zip(dense_l, sparse_l, sp_mult, skips)):
        top_y = max(d, s) + 6
        lbl = f"{m:.2f}×\n({sk:.0f}%)" if i > 0 else "1.00×\n(0%)"
        ax2.text(i, top_y, lbl, ha='center', va='bottom', fontsize=7.8,
                 fontweight='bold', color=CRIMSON if i > 0 else SLATE_MID)

    ax2.set_ylim(0, 315)
    ax2.set_xticks(xl)
    ax2.set_xticklabels(layers, fontsize=8.5, fontweight='bold', color=SLATE_DARK)
    ax2.set_ylabel("Layer Latency on ZedBoard (ms)", fontsize=9, fontweight='bold', color=SLATE_DARK)
    ax2.set_title("(b) Per-Layer ZedBoard Latency & HW Skip Rate (75 MHz)",
                  fontsize=10, fontweight='bold', color=SLATE_DARK, pad=10)
    ax2.yaxis.grid(True, linestyle='--', alpha=0.35, color=BORDER)
    ax2.set_axisbelow(True)
    ax2.spines['top'].set_visible(False)
    ax2.spines['right'].set_visible(False)
    ax2.legend(loc='upper right', fontsize=8, frameon=True, facecolor='white', edgecolor=BORDER)

    plt.tight_layout(w_pad=2.5)
    out = os.path.join(DOCS_DIR, "fig2_ablation_per_layer.png")
    fig.savefig(out, dpi=300)
    plt.close(fig)
    print("Saved:", out)


def make_fig3_codec():
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(12.5, 4.5), dpi=300)
    fig.patch.set_facecolor('white')

    codecs = ["Dense\n(Baseline)", "RLC-5\n(k=5)", "RLC-4\n(Eyeriss)", "Esc-RLE", "1-bit\nBitmask"]
    avg_kb   = [112.5, 52.8, 52.1, 44.8, 45.2]
    worst_kb = [112.5, 69.0, 66.4, 66.0, 55.7]
    x = np.arange(len(codecs))
    w = 0.36

    ax1.bar(x - w/2, avg_kb,   width=w, color=SLATE_LT, label="1,000-Image Average (KB)")
    ax1.bar(x + w/2, worst_kb, width=w,
            color=[SLATE_DARK, SLATE_MID, SLATE_MID, SLATE_MID, CRIMSON],
            label="1,000-Image Worst-Case (KB)")

    ax1.axhline(64.0, color=CRIMSON, linestyle='--', linewidth=1.8, label="64 KB Bank Limit (16 BRAM36)")
    for i, wk in enumerate(worst_kb):
        col = CRIMSON if i == 4 else SLATE_DARK
        ax1.text(i + w/2, wk + 2.2, f"{wk:.1f}", ha='center', va='bottom',
                 fontsize=8.2, fontweight='bold', color=col)

    ax1.set_ylim(0, 132)
    ax1.set_xticks(x)
    ax1.set_xticklabels(codecs, fontsize=8.5, fontweight='bold', color=SLATE_DARK)
    ax1.set_ylabel("Conv2 Buffer Size (KB)", fontsize=9, fontweight='bold', color=SLATE_DARK)
    ax1.set_title("(a) Conv2 Compressed Buffer Size vs. 64 KB BRAM Limit",
                  fontsize=10, fontweight='bold', color=SLATE_DARK, pad=10)
    ax1.yaxis.grid(True, linestyle='--', alpha=0.35, color=BORDER)
    ax1.set_axisbelow(True)
    ax1.spines['top'].set_visible(False)
    ax1.spines['right'].set_visible(False)
    ax1.legend(loc='upper right', fontsize=7.8, frameon=True, facecolor='white', edgecolor=BORDER)

    metrics = ["Slice LUTs\n(of 53,200)", "Slice FFs\n(of 106,400)"]
    rlc_vals = [36, 44]
    bm_vals  = [43, 51]
    xm = np.arange(len(metrics))

    ax2.bar(xm - 0.18, rlc_vals, width=0.34, color=SLATE_MID, label="Eyeriss k=4 RLC (298 MHz)")
    ax2.bar(xm + 0.18, bm_vals,  width=0.34, color=CRIMSON,   label="1-bit Bitmask (274 MHz)")
    for i, (r, b) in enumerate(zip(rlc_vals, bm_vals)):
        ax2.text(i - 0.18, r + 1.5, f"{r}\n({r/53200*100 if i==0 else r/106400*100:.2f}%)",
                 ha='center', va='bottom', fontsize=8.2, fontweight='bold', color=SLATE_MID)
        ax2.text(i + 0.18, b + 1.5, f"{b}\n({b/53200*100 if i==0 else b/106400*100:.2f}%)",
                 ha='center', va='bottom', fontsize=8.2, fontweight='bold', color=CRIMSON)

    ax2.text(0.5, 66, "Both codecs: 0 BRAM, 0 DSP, 0.103 W\nFmax > 270 MHz (3.6× faster than v2 75 MHz!)",
             ha='center', va='center', fontsize=8.3, fontweight='bold', color=SLATE_DARK,
             bbox=dict(boxstyle='square,pad=0.45', facecolor='#FEF2F2', edgecolor=CRIMSON, lw=1.1))

    ax2.set_ylim(0, 82)
    ax2.set_xticks(xm)
    ax2.set_xticklabels(metrics, fontsize=8.8, fontweight='bold', color=SLATE_DARK)
    ax2.set_ylabel("Vivado Post-Impl Resource Count", fontsize=9, fontweight='bold', color=SLATE_DARK)
    ax2.set_title("(b) Standalone Codec Synthesis Cost (Zynq-7020, OOC @ 100 MHz)",
                  fontsize=10, fontweight='bold', color=SLATE_DARK, pad=10)
    ax2.yaxis.grid(True, linestyle='--', alpha=0.35, color=BORDER)
    ax2.set_axisbelow(True)
    ax2.spines['top'].set_visible(False)
    ax2.spines['right'].set_visible(False)
    ax2.legend(loc='upper left', fontsize=8, frameon=True, facecolor='white', edgecolor=BORDER)

    plt.tight_layout(w_pad=2.5)
    out = os.path.join(DOCS_DIR, "fig3_v3_codec_tradeoff.png")
    fig.savefig(out, dpi=300)
    plt.close(fig)
    print("Saved:", out)


if __name__ == "__main__":
    make_fig2_ablation()
    make_fig3_codec()
