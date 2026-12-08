# Run the production desktop layout and commands using a loopback-only session.
package require Tk
set qropenTestMode 1
source [file join [file dirname [info script]] .. desktop.tcl]
proc check {condition} {
    if {![uplevel 1 [list expr $condition]]} {error $condition}
}
check {[wm state .] eq "withdrawn"}
set testRoot [file normalize [file join [file dirname [info script]] .. build gui-folders]]
set initial [file join $testRoot initial]
set alternate [file join $testRoot alternate]
file mkdir $initial $alternate
set sharedFolder $initial
set folderLabel [file nativename $initial]
set local [native start shared 127.0.0.1 $initial]
buildUi
showLink $local
update
check {[wm state .] eq "normal" && $rendered}
check {[wm resizable .] eq {0 0}}
check {[image width qrImage] == 244 && [image height qrImage] == 244}
check {[qrImage get 0 0] eq {255 255 255} && [qrImage get 243 243] eq {255 255 255}}
check {[image width windowIcon] == 512 && [winfo ismapped .panel.hero]}
check {[.panel.link cget -text] eq $local && [bind .panel.link <Button-1>] eq "openLink"}
check {[.panel.status cget -text] eq {[x] secure tunnel active}}
check {[.panel.change cget -text] eq "Change folder" && [.panel.close cget -text] eq "Close"}
rename tk_chooseDirectory originalChooseDirectory
proc tk_chooseDirectory args {return $::alternate}
.panel.change invoke
check {$sharedFolder eq $alternate && $link eq $local}
check {[.panel.folder cget -text] eq [file nativename $alternate]}
rename tk_chooseDirectory {}
rename originalChooseDirectory tk_chooseDirectory
set destroyed 0
bind . <Destroy> {if {"%W" eq "."} {set ::destroyed 1}}
.panel.close invoke
check {$destroyed && $link eq ""}
