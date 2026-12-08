wm title . QrOpen
set network Internet
set addresses [lsort -unique [native interfaces]]
set address [lindex $addresses 0]
set status "Choose what to share."
set link {}
set channel {}
set descriptor {}
set active 0
set inbox {}
set timer {}
set lastEvent {}
set candidate {}
set registered 0

proc networkUi {} {
    global network
    if {$network eq "LAN"} {
        grid .panel.address -row 2 -column 0 -columnspan 2 -sticky ew -pady 4
        set ::status "Trusted Wi-Fi only. The local link uses unencrypted HTTP."
    } else {
        grid remove .panel.address
        set ::status "Choose what to share."
    }
}
proc selectFiles {} {
    set files [tk_getOpenFile -multiple 1 -title "Choose files to share"]
    if {[llength $files]} { begin send $files }
}
proc selectFolder {} {
    set folder [tk_chooseDirectory -mustexist 1 -title "Receive files in…"]
    if {$folder ne ""} { begin receive $folder }
}
proc showLink {url} {
    global link timer status descriptor
    if {$timer ne ""} {after cancel $timer; set timer {}}
    set link $url
    qrSource configure -data [native qr $url] -format ppm
    qrImage blank
    qrImage copy qrSource -zoom 4 4
    .panel.copy state !disabled
    set status $descriptor
}
proc tunnelOutput {} {
    global channel candidate registered link
    if {$channel eq ""} return
    while {[gets $channel line] >= 0} {
        if {[regexp {https://[a-z0-9-]+\.trycloudflare\.com\M} $line candidateUrl]} {
            set candidate $candidateUrl
        }
        if {[string first "Registered tunnel connection" $line] >= 0} {set registered 1}
        if {$link eq "" && $registered && $candidate ne ""} {
            showLink "$candidate$::sessionPath"
        }
    }
    if {[eof $channel]} {stopSession "Tunnel disconnected. Start a new session to reconnect."}
}
proc startTunnel {local} {
    # Use an absolute executable from PATH. Never execute a copy from the working directory.
    set exe {}
    set windows [expr {$::tcl_platform(platform) eq "windows"}]
    set sep [expr {$windows ? ";" : ":"}]
    set filename [expr {$windows ? "cloudflared.exe" : "cloudflared"}]
    set searchPath {}
    catch {set searchPath $::env(PATH)}
    foreach dir [split $searchPath $sep] {
        if {[file pathtype $dir] ne "absolute" || [file normalize $dir] eq [pwd]} continue
        set path [file join $dir $filename]
        if {[file isfile $path] && [file executable $path]} {set exe $path; break}
    }
    if {$exe eq ""} {error "Install cloudflared for Internet mode, or choose Trusted Wi-Fi."}
    regexp {^(http://[^/]+)(/.*)$} $local -> origin ::sessionPath
    set ::channel [open [list | $exe tunnel --url $origin 2>@1] r]
    fconfigure $::channel -blocking 0 -buffering line
    fileevent $::channel readable tunnelOutput
    set ::timer [after 30000 {stopSession "Tunnel timed out. Check your connection and retry."}]
}
proc begin {mode selection} {
    global network address active status descriptor
    if {$active} return
    set host [expr {$network eq "LAN" ? $address : "127.0.0.1"}]
    if {$mode eq "send"} {
        set descriptor "Sharing [llength $selection] file(s) for download."
    } else {
        set descriptor "Receiving into $selection"
    }
    if {[catch {
        set local [native start $mode $host $selection]
        set active 1
        foreach w {send receive internet lan address} {.panel.$w state disabled}
        grid remove .panel.send .panel.receive
        grid .panel.qr -row 4 -column 0 -columnspan 2
        grid .panel.copy -row 5 -column 0 -sticky ew -padx 2
        grid .panel.stop -row 5 -column 1 -sticky ew -padx 2
        if {$mode eq "receive"} {
            set ::inbox $selection
            grid .panel.open -row 7 -column 0 -columnspan 2 -sticky ew
        }
        set status "Connecting…"
        if {$network eq "Internet"} {startTunnel $local} else {showLink $local}
    } reason]} {stopSession $reason}
}
proc stopSession {{message "Session ended."}} {
    global channel link status active timer candidate registered lastEvent
    if {$timer ne ""} {after cancel $timer; set timer {}}
    if {$channel ne ""} {
        fileevent $channel readable {}
        foreach p [pid $channel] {
            if {$::tcl_platform(platform) eq "windows"} {
                catch {exec [file join $::env(SystemRoot) System32 taskkill.exe] /PID $p /F}
            } else {catch {exec /bin/kill -TERM $p}}
        }
        catch {close $channel}
        set channel {}
    }
    native stop
    set active 0
    set candidate {}; set registered 0; set link {}; set lastEvent {}
    qrImage blank
    .panel.copy state disabled
    grid remove .panel.qr .panel.copy .panel.stop .panel.open
    foreach w {send receive internet lan address} {.panel.$w state !disabled}
    if {![llength $::addresses]} {.panel.lan state disabled}
    grid .panel.send -row 3 -column 0 -sticky ew -padx 2 -pady 8
    grid .panel.receive -row 3 -column 1 -sticky ew -padx 2 -pady 8
    set status $message
}
proc poll {} {
    if {$::active && $::link ne ""} {
        set latest [native status]
        if {$latest ne "" && $latest ne $::lastEvent} {
            set ::lastEvent $latest
            set ::status "$::descriptor\n$latest"
        }
    }
    after 500 poll
}
ttk::frame .panel -padding 20
pack .panel -fill both -expand 1
grid columnconfigure .panel {0 1} -weight 1 -uniform actions
ttk::label .panel.title -text QrOpen -font TkHeadingFont
grid .panel.title -row 0 -column 0 -columnspan 2 -sticky w -pady 6
ttk::radiobutton .panel.internet -text Internet -variable network -value Internet -command networkUi
ttk::radiobutton .panel.lan -text "Trusted Wi-Fi" -variable network -value LAN -command networkUi
grid .panel.internet -row 1 -column 0 -sticky w
grid .panel.lan -row 1 -column 1 -sticky w
ttk::combobox .panel.address -state readonly -values $addresses -textvariable address
ttk::button .panel.send -text "Send files…" -command selectFiles
ttk::button .panel.receive -text "Receive files…" -command selectFolder
image create photo qrSource
image create photo qrImage
ttk::label .panel.qr -image qrImage
ttk::button .panel.copy -text "Copy link" -command {clipboard clear; clipboard append $link}
ttk::button .panel.stop -text "End session" -command stopSession
ttk::button .panel.open -text "Open receiving folder" -command {
    if {$::tcl_platform(platform) eq "windows"} {
        catch {exec [file join $::env(SystemRoot) explorer.exe] [file nativename $::inbox] &}
    } else {catch {exec xdg-open $::inbox &}}
}
ttk::label .panel.status -textvariable status -wraplength 320
grid .panel.status -row 6 -column 0 -columnspan 2 -sticky w -pady 8
stopSession "Choose what to share."
if {$::tcl_platform(platform) eq "windows"} {
    update idletasks
    catch {native drop [wm frame .]}
} elseif {![catch {package require tkdnd}]} {
    tkdnd::drop_target register . DND_Files
    bind . <<Drop:DND_Files>> {begin send %D}
}
wm protocol . WM_DELETE_WINDOW {stopSession; destroy .}
poll
