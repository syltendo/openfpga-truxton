# Detailed timing diagnostics for CI artifacts. The stock STA summary
# only reports worst slack per clock; timing closure needs the actual
# launch/latch endpoints to tell clock-enable multicycle paths from
# genuinely critical single-cycle logic.
project_open pocket -revision pocket
create_timing_netlist -model slow
read_sdc
update_timing_netlist

report_clocks -file output_files/timing_clocks.txt
report_clock_transfers -file output_files/timing_clock_transfers.txt
report_unconstrained_paths -file output_files/timing_unconstrained.txt
report_timing -setup -npaths 100 -detail full_path \
    -file output_files/timing_setup_paths.txt
report_timing -hold -npaths 20 -detail full_path \
    -file output_files/timing_hold_paths.txt

delete_timing_netlist
project_close
