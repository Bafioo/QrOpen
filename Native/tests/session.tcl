if {[catch {
    set selection $::env(QROPEN_SELECTION)
    if {$::env(QROPEN_MODE) eq "send"} {set selection [list $selection]}
    set url [native start $::env(QROPEN_MODE) 127.0.0.1 $selection]
    if {[string range [native qr $url] 0 1] ne "P6"} {error "Invalid QR"}
    puts $url
    flush stdout
    gets stdin
    native stop
} reason]} {error $reason}
