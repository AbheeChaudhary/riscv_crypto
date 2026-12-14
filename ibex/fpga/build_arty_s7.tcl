# One-command Vivado 2025.2 build script for Arty S7-50 (XC7S50-1CSGA324C)
# Run from repo root: vivado -mode batch -source ibex/fpga/build_arty_s7.tcl

set repo_root [pwd]
set ibex_dir  "$repo_root/ibex"
set proj_dir  "$ibex_dir/fpga/vivado_proj"
set part_name "xc7s50csga324-1"

create_project -force arty_s7_ibex $proj_dir -part $part_name

# Include directories for `include "prim_assert.sv"` and `dv_fcov_macros.svh`
set inc_dirs [list \
    "$ibex_dir/rtl" \
    "$ibex_dir/vendor/lowrisc_ip/ip/prim/rtl" \
    "$ibex_dir/vendor/lowrisc_ip/ip/prim_generic/rtl" \
    "$ibex_dir/vendor/lowrisc_ip/ip/prim_xilinx/rtl" \
    "$ibex_dir/vendor/lowrisc_ip/dv/sv/dv_utils" \
]

# Helper to add files only if they exist in this Ibex revision
proc add_if_exists {f} {
    if {[file exists $f]} {
        add_files -norecurse $f
    }
}

# 1. lowRISC primitive packages & Xilinx/generic buffers/clock-gates
set prim_base "$ibex_dir/vendor/lowrisc_ip/ip"
foreach f [list \
    "$prim_base/prim/rtl/prim_pkg.sv" \
    "$prim_base/prim/rtl/prim_util_pkg.sv" \
    "$prim_base/prim/rtl/prim_ram_1p_pkg.sv" \
    "$prim_base/prim/rtl/prim_secded_pkg.sv" \
    "$prim_base/prim/rtl/prim_buf.sv" \
    "$prim_base/prim/rtl/prim_clock_gating.sv" \
    "$prim_base/prim_generic/rtl/prim_generic_buf.sv" \
    "$prim_base/prim_generic/rtl/prim_generic_clock_gating.sv" \
    "$prim_base/prim_xilinx/rtl/prim_xilinx_buf.sv" \
    "$prim_base/prim_xilinx/rtl/prim_xilinx_clock_gating.sv" \
] {
    add_if_exists $f
}

# 2. Ibex RTL (exclude simulation-only tracer files)
set ibex_rtl_files [list \
    "$ibex_dir/rtl/ibex_pkg.sv" \
    "$ibex_dir/rtl/ibex_alu.sv" \
    "$ibex_dir/rtl/ibex_branch_predict.sv" \
    "$ibex_dir/rtl/ibex_compressed_decoder.sv" \
    "$ibex_dir/rtl/ibex_controller.sv" \
    "$ibex_dir/rtl/ibex_core.sv" \
    "$ibex_dir/rtl/ibex_counter.sv" \
    "$ibex_dir/rtl/ibex_crypto_engine.sv" \
    "$ibex_dir/rtl/ibex_cs_registers.sv" \
    "$ibex_dir/rtl/ibex_csr.sv" \
    "$ibex_dir/rtl/ibex_decoder.sv" \
    "$ibex_dir/rtl/ibex_dummy_instr.sv" \
    "$ibex_dir/rtl/ibex_ex_block.sv" \
    "$ibex_dir/rtl/ibex_fetch_fifo.sv" \
    "$ibex_dir/rtl/ibex_icache.sv" \
    "$ibex_dir/rtl/ibex_id_stage.sv" \
    "$ibex_dir/rtl/ibex_if_stage.sv" \
    "$ibex_dir/rtl/ibex_load_store_unit.sv" \
    "$ibex_dir/rtl/ibex_lockstep.sv" \
    "$ibex_dir/rtl/ibex_multdiv_fast.sv" \
    "$ibex_dir/rtl/ibex_multdiv_slow.sv" \
    "$ibex_dir/rtl/ibex_pmp.sv" \
    "$ibex_dir/rtl/ibex_prefetch_buffer.sv" \
    "$ibex_dir/rtl/ibex_register_file_ff.sv" \
    "$ibex_dir/rtl/ibex_register_file_fpga.sv" \
    "$ibex_dir/rtl/ibex_wb_stage.sv" \
    "$ibex_dir/rtl/ibex_top.sv" \
]
foreach f $ibex_rtl_files { add_if_exists $f }

# 3. Arty S7-50 FPGA wrapper, I2C LM75 reader, and XDC constraints
add_files -norecurse "$ibex_dir/fpga/i2c_lm75_reader.sv"
add_files -norecurse "$ibex_dir/fpga/arty_s7_top.sv"
add_files -fileset constrs_1 -norecurse "$ibex_dir/fpga/arty_s7_50.xdc"

# Configure SystemVerilog include dirs, Xilinx primitive implementation, and top module
set_property include_dirs $inc_dirs [current_fileset]
set_property verilog_define {SYNTHESIS PRIM_DEFAULT_IMPL=prim_pkg::ImplXilinx} [current_fileset]
set_property top arty_s7_top [current_fileset]
update_compile_order -fileset sources_1

# 4. Run Synthesis, Implementation, and Bitstream Generation
launch_runs synth_1 -jobs 4
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} {
    error "Synthesis failed. Check $proj_dir/arty_s7_ibex.runs/synth_1/runme.log"
}

launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
if {[get_property PROGRESS [get_runs impl_1]] != "100%"} {
    error "Implementation/Bitstream failed. Check $proj_dir/arty_s7_ibex.runs/impl_1/runme.log"
}

# Copy bitstream and export PPA reports for your paper
file copy -force "$proj_dir/arty_s7_ibex.runs/impl_1/arty_s7_top.bit" "$ibex_dir/fpga/arty_s7_top.bit"
open_run impl_1
report_utilization -file "$ibex_dir/fpga/utilization_report.txt"
report_timing_summary -file "$ibex_dir/fpga/timing_report.txt"

puts "SUCCESS: Bitstream generated at $ibex_dir/fpga/arty_s7_top.bit"
