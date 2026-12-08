# Run with the headless driver under a display. No external tunnel or LAN needed.
package require Tk
source [file join [file dirname [info script]] .. desktop.tcl]
proc check {condition} {if {![uplevel 1 [list expr $condition]]} {error "$condition (status: $::status)"}}
update
check {!$active && $link eq ""}
check {[winfo ismapped .panel.send] && [winfo ismapped .panel.receive]}
check {[image width brandMark] >= 32 && [winfo ismapped .panel.header.icon]}
check {[string match "Send to phone*" [.panel.send cget -text]]}
check {[string match "Receive from phone*" [.panel.receive cget -text]]}
check {[winfo ismapped .panel.choices] && ![winfo ismapped .panel.address]}
set originalAddresses $addresses
# Test selection and layout even on a runner with no private adapter.
set addresses [list 127.0.0.1]
readyUi
.panel.lan invoke
update
check {$network eq "LAN" && [winfo ismapped .panel.address] && [winfo ismapped .panel.addresslabel]}
check {[dict get [grid info .panel.address] -row] > [dict get [grid info .panel.addresslabel] -row]}
check {[string match "*not encrypted*" $networkNote]}
set addresses $originalAddresses
# Exercise the GUI's session state on loopback using the same native handler.
set network LAN
set address 127.0.0.1
begin send [list [info script]]
update
check {$active && [string match http://127.0.0.1:* $link]}
check {[image width qrImage] >= 100 && [winfo ismapped .panel.qr]}
check {[image width qrImage] % [image width qrSource] == 0}
check {![winfo ismapped .panel.send] && ![winfo ismapped .panel.choices]}
check {[winfo ismapped .panel.stop] && $directionNote eq "Computer to phone"}
.panel.copy invoke
check {[clipboard get] eq $link && [.panel.copy cget -text] eq "Link copied"}
.panel.stop invoke
update
check {!$active && $link eq "" && ![winfo ismapped .panel.qr]}
check {[.panel.copy cget -text] eq "Copy link" && [winfo ismapped .panel.send]}
set network LAN
set address 127.0.0.1
begin receive [file dirname [info script]]
update
check {$active && [winfo ismapped .panel.open] && $directionNote eq "Phone to computer"}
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
