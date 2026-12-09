# [Iter5 v4] One-Command Batch Vivado 2020.1 Build Script for 64 KB Compressed-BRAM Accelerator @ 75 MHz
# Run from term_project/hw/vivado:
#   /remote/Xilinx/2020.1/Vivado/2020.1/bin/vivado -mode batch -source build_v4_bitstream.tcl

set script_dir [file dirname [file normalize [info script]]]
set tp_root    [file normalize "${script_dir}/../.."]
set out_dir    "${tp_root}/results/v4_compressed"
file mkdir $out_dir

# Clean old v4_proj if present
if {[file exists "${script_dir}/v4_proj"]} {
    file delete -force "${script_dir}/v4_proj"
}

# 1. Create project using updated lab6_template.tcl (64 KB Bank0/1 + 75 MHz + v4 VHDL modules)
set ::origin_dir_loc $script_dir
set ::user_project_name "v4_proj"
source "${script_dir}/lab6_template.tcl"

# 2. Generate Block Design HDL wrapper & set as top (prevents Place 30-415!)
set bd_file [get_files conv_accelerator_bd.bd]
validate_bd_design
save_bd_design
generate_target all $bd_file
make_wrapper -files $bd_file -top -import
set_property top conv_accelerator_bd_wrapper [current_fileset]
update_compile_order -fileset sources_1

# 3. Run Synthesis, Implementation, and Bitstream
launch_runs synth_1 -jobs 8
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "ERROR: synth_1 failed!"
}

launch_runs impl_1 -to_step write_bitstream -jobs 8
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "ERROR: impl_1 / write_bitstream failed!"
}

# 4. Open Implemented Design & Export Post-Impl PPA Reports
open_run impl_1
report_utilization -file "${out_dir}/v4_impl_utilization.rpt"
report_timing_summary -file "${out_dir}/v4_impl_timing.rpt"
report_power -file "${out_dir}/v4_impl_power.rpt"

# 5. Export Hardware Platform (.xsa with bitstream) for Vitis
write_hw_platform -fixed -include_bit -force -file "${out_dir}/term_project_v4.xsa"

puts "=== v4 BUILD COMPLETE! Reports & XSA saved to ${out_dir} ==="
close_project
exit
