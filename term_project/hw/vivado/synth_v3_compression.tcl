# [Iter4 v3] Out-of-Context (OOC) Vivado Synthesis & Implementation Script
# Compares Eyeriss k=4 RLC Codec vs. SparTen 1-bit Bitmask Codec on xc7z020clg484-1 @ 100 MHz
# Run in Vivado Tcl Console:
#   source term_project/hw/vivado/synth_v3_compression.tcl

set part "xc7z020clg484-1"
set script_dir [file dirname [file normalize [info script]]]
set tp_root    [file normalize "${script_dir}/../.."]
set hdl_dir    "${tp_root}/hw/hdl/compression"
set out_dir    "${tp_root}/results/v3_compression"
file mkdir $out_dir

proc run_ooc_codec {top_name files out_prefix part out_dir} {
    puts "=== Synthesizing & Implementing $top_name @ 100 MHz (OOC) ==="
    create_project -in_memory -part $part
    foreach f $files {
        read_vhdl $f
    }
    synth_design -top $top_name -part $part -mode out_of_context
    create_clock -name clk -period 10.000 [get_ports clk]
    opt_design
    place_design
    route_design
    report_utilization    -file "${out_dir}/${out_prefix}_util.rpt"
    report_timing_summary -file "${out_dir}/${out_prefix}_timing.rpt"
    report_power          -file "${out_dir}/${out_prefix}_power.rpt"
    close_project
}

run_ooc_codec "rlc4_codec_top" [list \
    "${hdl_dir}/rlc4_encoder.vhd" \
    "${hdl_dir}/rlc4_decoder.vhd" \
    "${hdl_dir}/rlc4_codec_top.vhd" \
] "rlc4" $part $out_dir

run_ooc_codec "bitmask_codec_top" [list \
    "${hdl_dir}/bitmask_encoder.vhd" \
    "${hdl_dir}/bitmask_decoder.vhd" \
    "${hdl_dir}/bitmask_codec_top.vhd" \
] "bitmask" $part $out_dir

puts "=== ITER 4 (v3) SYNTHESIS COMPLETE! Reports saved to $out_dir ==="
