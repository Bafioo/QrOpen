# Run with the headless driver under a display. No external tunnel or LAN needed.
package require Tk
source [file join [file dirname [info script]] .. desktop.tcl]
proc check {condition} {if {![uplevel 1 [list expr $condition]]} {error "$condition (status: $::status)"}}
update
check {!$active && $link eq ""}
check {[winfo ismapped .panel.send] && [winfo ismapped .panel.receive]}
# Exercise the GUI's session state on loopback using the same native handler.
set network LAN
set address 127.0.0.1
begin send [list [info script]]
update
check {$active && [string match http://127.0.0.1:* $link]}
check {[image width qrImage] >= 100 && [winfo ismapped .panel.qr]}
.panel.copy invoke
check {[clipboard get] eq $link}
.panel.stop invoke
update
check {!$active && $link eq "" && ![winfo ismapped .panel.qr]}
begin receive [file dirname [info script]]
update
check {$active && [winfo ismapped .panel.open]}
stopSession
set network Internet
# A single empty directory makes the missing-tunnel check deterministic, even
# on Windows where an empty environment value deletes the variable.
set originalPath $env(PATH)
set emptyDir [file normalize [file join [file dirname [info script]] .. build empty-path]]
file mkdir $emptyDir
set env(PATH) $emptyDir
begin send [list [info script]]
set env(PATH) $originalPath
check {!$active && [string match "*cloudflared*" $status]}
destroy .
