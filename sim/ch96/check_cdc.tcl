project_open Apple-Lisa_ch96 -revision Apple-Lisa_ch96
create_timing_netlist
read_sdc
update_timing_netlist
set errors 0
set base "sys_top:sys_top|emu:emu"
proc check_stages {name} {
    global errors
    set from [get_registers -nowarn "$name\[0\]"]
    set to   [get_registers -nowarn "$name\[1\]"]
    if {![get_collection_size $from] || ![get_collection_size $to]} {
        puts "MISSING $name"
        incr errors
        return
    }
    foreach_in_collection reg [get_registers -nowarn "$name\[*\]"] {
        puts "CDC [get_node_info -name $reg] [get_cell_info -location [get_node_info -cell $reg]]"
    }
    set p [get_timing_paths -setup -from $from -to $to -npaths 1]
    if {![get_collection_size $p]} {
        puts "NO TIMED PATH $name"
        incr errors
    } else {
        foreach_in_collection path $p {
            puts "CDC $name setup slack [get_path_info $path -slack] ns"
            if {[get_path_info $path -slack] < 0} {incr errors}
        }
    }
}
check_stages "$base|online"
set mem "$base|lisa_memory:memory"
check_stages "$mem|req_sync"

# The two clocks are unrelated. Check the fitted propagation delays of
# the held payload and the fixed-time read return using raw paths.
proc check_delay {label from to limit} {
    global errors
    set paths [get_path -from $from -to $to -npaths 1]
    if {![get_collection_size $paths]} {
        puts "MISSING $label"
        incr errors
        return
    }
    foreach_in_collection path $paths {
        set delay [get_path_info $path -arrival_time]
        puts "CDC $label delay $delay ns (limit $limit ns)"
        if {$delay > $limit} {incr errors}
    }
}
check_delay request [get_registers "$mem|request"] [get_registers "$mem|req_sync\[0\]"] 6.0
foreach group {ps_addr ps_data mask} {
    check_delay $group [get_registers "$mem|$group\[*\]"] \
        [get_registers "$base|ch96_psram:phy|psram:*|*"] 12.0
}
check_delay reply [get_registers "$mem|reply\[*\]"] [get_registers "$mem|dout\[*\]"] 10.0
project_close
if {$errors} {qexit -error}
puts "PASS Lisa memory synchronizers and held data paths"
