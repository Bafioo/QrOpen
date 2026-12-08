wm title . QrOpen
set network Internet
set addresses [lsort -unique [native interfaces]]
set address [lindex $addresses 0]
set status ""
set networkNote {}
set directionNote {}
set dragHint {Choose files individually. Nothing is shared until you start a session.}
set readyRows {connection choices networknote direction send receive draghint}
set activeRows {session desc qr scan copy stop}
set copyTimer {}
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
        grid .panel.addresslabel .panel.address
        set ::networkNote "Use only on a trusted network. Both devices must be on the same Wi-Fi; the link is not encrypted."
    } else {
        grid remove .panel.addresslabel .panel.address
        set ::networkNote "Use a temporary HTTPS link when your devices are on different networks."
    }
}
proc readyUi {} {
    foreach w $::activeRows {grid remove .panel.$w}
    grid remove .panel.open
    foreach w $::readyRows {grid .panel.$w}
    foreach w {internet lan address send receive} {.panel.$w state !disabled}
    if {![llength $::addresses]} {
        .panel.lan state disabled
        set ::network Internet
    }
    networkUi
}
proc activeUi {mode} {
    foreach w $::readyRows {grid remove .panel.$w}
    grid remove .panel.addresslabel .panel.address
    foreach w {internet lan address} {.panel.$w state disabled}
    foreach w $::activeRows {grid .panel.$w}
    .panel.copy state disabled
    if {$mode eq "receive"} {grid .panel.open}
    focus .panel.stop
}
proc copyLink {} {
    if {$::link eq ""} return
    if {[catch {clipboard clear; clipboard append -- $::link}]} {
        set ::status "Could not copy the link. You can still scan the QR code."
        return
    }
    .panel.copy configure -text "Link copied"
    if {$::copyTimer ne ""} {after cancel $::copyTimer}
    set ::copyTimer [after 2000 {.panel.copy configure -text "Copy link"; set ::copyTimer {}}]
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
    global link timer status
    qrSource configure -data [native qr $url] -format ppm
    qrImage blank
    set zoom [expr {max(4, min(5, round(3 * [tk scaling])))}]
    qrImage copy qrSource -zoom $zoom $zoom
    if {$timer ne ""} {after cancel $timer; set timer {}}
    set link $url
    .panel.copy state !disabled
    set status ""
    set ::scan "Scan the QR code with your phone’s camera."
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
    set tunnelOptions {}
    if {$windows} {
        # The installer places the verified helper alongside the app, not in the
        # current working directory or a globally writable search path.
        set bundled [file join [file dirname [info nameofexecutable]] $filename]
        if {[file isfile $bundled] && [file executable $bundled]} {
            set exe $bundled
            set tunnelOptions {--no-autoupdate}
        }
    }
    if {$exe eq ""} {
        set searchPath {}
        catch {set searchPath $::env(PATH)}
        foreach dir [split $searchPath $sep] {
            if {[file pathtype $dir] ne "absolute" || [file normalize $dir] eq [pwd]} continue
            set path [file join $dir $filename]
            if {[file isfile $path] && [file executable $path]} {set exe $path; break}
        }
    }
    if {$exe eq ""} {error "Install cloudflared for Internet mode, or choose Trusted Wi-Fi."}
    regexp {^(http://[^/]+)(/.*)$} $local -> origin ::sessionPath
    set ::channel [open [list | $exe tunnel {*}$tunnelOptions --url $origin 2>@1] r]
    fconfigure $::channel -blocking 0 -buffering line
    fileevent $::channel readable tunnelOutput
    set ::timer [after 30000 {stopSession "Tunnel timed out. Check your connection and retry."}]
}
proc begin {mode selection} {
    global network address active status descriptor
    if {$active} return
    set host [expr {$network eq "LAN" ? $address : "127.0.0.1"}]
    if {$mode eq "send"} {
        set total [llength $selection]
        set descriptor "$total [expr {$total == 1 ? {file} : {files}}] selected for your phone"
        set ::directionNote "Computer to phone"
    } else {
        set descriptor "Saving to: $selection"
        set ::directionNote "Phone to computer"
    }
    if {[catch {
        set local [native start $mode $host $selection]
        set active 1
        if {$mode eq "receive"} {set ::inbox $selection}
        set ::scan "Preparing the QR code…"
        set status ""
        activeUi $mode
        if {$network eq "Internet"} {startTunnel $local} else {showLink $local}
    } reason]} {stopSession $reason}
}
proc stopSession {{message "Session ended. The old link no longer works."}} {
    global channel link status active timer candidate registered lastEvent inbox copyTimer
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
    set wasActive $active
    native stop
    set active 0
    set candidate {}; set registered 0; set link {}; set lastEvent {}; set inbox {}
    if {$copyTimer ne ""} {after cancel $copyTimer; set copyTimer {}}
    qrImage blank
    .panel.copy configure -text "Copy link"
    .panel.copy state disabled
    readyUi
    if {$wasActive} {focus .panel.send}
    set status $message
}
proc poll {} {
    if {$::active && $::link ne ""} {
        set latest [native status]
        if {$latest ne "" && $latest ne $::lastEvent} {
            set ::lastEvent $latest
            set ::status $latest
        }
    }
    after 500 poll
}
proc wrapUi {width} {
    set limit [expr {max(220, $width - 72)}]
    foreach w {networknote draghint desc scan status} {.panel.$w configure -wraplength $limit}
}
proc openInbox {} {
    if {$::inbox eq ""} return
    if {$::tcl_platform(platform) eq "windows"} {
        set failed [catch {exec [file join $::env(SystemRoot) System32 explorer.exe] [file nativename $::inbox] &}]
    } else {
        set failed [catch {exec xdg-open $::inbox &}]
    }
    if {$failed} {set ::status "Could not open the receiving folder."}
}

set canvas "#fdfcfc"
set ink "#201d1d"
set muted "#646262"
set rule "#dedada"
set wash "#f1eeee"
set mono [font actual TkFixedFont -family]
if {"Consolas" in [font families]} {set mono Consolas}
ttk::style theme use clam
. configure -background $canvas
ttk::style configure Qr.TFrame -background $canvas
ttk::style configure QrHero.TFrame -background $ink
ttk::style configure Qr.TSeparator -background $rule
ttk::style configure QrTitle.TLabel -background $canvas -foreground $ink -font [list $mono 23 bold]
ttk::style configure QrSection.TLabel -background $canvas -foreground $ink -font [list $mono 11 bold]
ttk::style configure QrMeta.TLabel -background $canvas -foreground $muted -font [list $mono 9]
ttk::style configure QrBody.TLabel -background $canvas -foreground $ink -font TkDefaultFont
ttk::style configure Qr.TRadiobutton -background $canvas -foreground $ink -padding {5 4}
ttk::style map Qr.TRadiobutton -background [list active $wash] -foreground [list disabled $muted]
ttk::style configure QrPrimary.TButton -background $ink -foreground $canvas -bordercolor $ink -focuscolor "#a1bdd5" -padding {12 9} -font [list $mono 10 bold]
ttk::style map QrPrimary.TButton -background [list disabled $wash pressed "#100d0d" active "#393434"] -foreground [list disabled $muted]
ttk::style configure QrSecondary.TButton -background $canvas -foreground $ink -bordercolor "#777272" -focuscolor "#346381" -padding {12 9} -font [list $mono 10]
ttk::style map QrSecondary.TButton -background [list disabled $wash pressed $wash active "#f8f7f7"] -foreground [list disabled $muted]

image create photo brandSource -data [native logo] -format png
image create photo brandMark
image create photo brandIcon
brandMark copy brandSource -subsample 12 12
brandIcon copy brandSource -subsample 16 16
image delete brandSource
wm iconphoto . -default brandIcon
wm minsize . 435 360

ttk::frame .panel -padding {28 20} -style Qr.TFrame
pack .panel -fill both -expand 1
grid columnconfigure .panel {0 1} -weight 1 -uniform qrActions
ttk::frame .panel.header -style Qr.TFrame
ttk::label .panel.header.icon -image brandMark -style QrBody.TLabel
ttk::label .panel.header.title -text QROPEN -style QrTitle.TLabel
ttk::label .panel.header.subtitle -text {[ PHONE FILE TRANSFER ]} -style QrMeta.TLabel
grid .panel.header.icon -row 0 -column 0 -rowspan 2 -padx {0 12}
grid .panel.header.title -row 0 -column 1 -sticky w
grid .panel.header.subtitle -row 1 -column 1 -sticky w
grid .panel.header -row 0 -column 0 -columnspan 2
ttk::separator .panel.rule -style Qr.TSeparator
grid .panel.rule -row 1 -column 0 -columnspan 2 -sticky ew -pady 13

ttk::label .panel.connection -text {1. Choose a connection} -style QrSection.TLabel
grid .panel.connection -row 2 -column 0 -columnspan 2 -sticky w
ttk::frame .panel.choices -style Qr.TFrame
grid .panel.choices -row 3 -column 0 -columnspan 2 -sticky w -pady {2 0}
# Place the radios inside a shared row, independent of the two action columns.
ttk::radiobutton .panel.internet -text Internet -variable network -value Internet -command networkUi -style Qr.TRadiobutton
ttk::radiobutton .panel.lan -text "Trusted Wi-Fi" -variable network -value LAN -command networkUi -style Qr.TRadiobutton
pack .panel.internet .panel.lan -in .panel.choices -side left -padx {0 15}
ttk::label .panel.networknote -textvariable networkNote -style QrBody.TLabel
grid .panel.networknote -row 4 -column 0 -columnspan 2 -sticky w -pady {0 8}
ttk::label .panel.addresslabel -text "Private network address" -style QrMeta.TLabel
grid .panel.addresslabel -row 5 -column 0 -columnspan 2 -sticky w
ttk::combobox .panel.address -state readonly -values $addresses -textvariable address
grid .panel.address -row 6 -column 0 -columnspan 2 -sticky ew -pady {3 6}
ttk::label .panel.direction -text {2. Choose a direction} -style QrSection.TLabel
grid .panel.direction -row 7 -column 0 -columnspan 2 -sticky w -pady {8 6}
ttk::button .panel.send -text "Send to phone…" -style QrPrimary.TButton -command selectFiles
ttk::button .panel.receive -text "Receive from phone…" -style QrSecondary.TButton -command selectFolder
grid .panel.send -row 8 -column 0 -sticky ew -padx {0 4}
grid .panel.receive -row 8 -column 1 -sticky ew -padx {4 0}
ttk::label .panel.draghint -textvariable dragHint -style QrMeta.TLabel
grid .panel.draghint -row 9 -column 0 -columnspan 2 -sticky w -pady {8 0}

ttk::label .panel.session -textvariable directionNote -style QrSection.TLabel -anchor center
grid .panel.session -row 2 -column 0 -columnspan 2 -sticky ew
ttk::label .panel.desc -textvariable descriptor -style QrBody.TLabel -anchor center -justify center
grid .panel.desc -row 3 -column 0 -columnspan 2 -sticky ew -pady {3 7}
image create photo qrSource
image create photo qrImage
ttk::frame .panel.qr -padding 12 -style QrHero.TFrame
ttk::label .panel.qr.image -image qrImage -background #ffffff
pack .panel.qr.image
grid .panel.qr -row 4 -column 0 -columnspan 2
ttk::label .panel.scan -textvariable scan -style QrBody.TLabel -anchor center -justify center
grid .panel.scan -row 5 -column 0 -columnspan 2 -sticky ew -pady {8 8}
ttk::button .panel.copy -text "Copy link" -command copyLink -style QrPrimary.TButton
ttk::button .panel.stop -text "End session" -command stopSession -style QrSecondary.TButton
grid .panel.copy -row 7 -column 0 -sticky ew -padx {0 4}
grid .panel.stop -row 7 -column 1 -sticky ew -padx {4 0}
ttk::button .panel.open -text "Open receiving folder" -command openInbox -style QrSecondary.TButton
grid .panel.open -row 8 -column 0 -columnspan 2 -sticky ew -pady {8 0}
ttk::label .panel.status -textvariable status -style QrBody.TLabel
grid .panel.status -row 10 -column 0 -columnspan 2 -sticky w -pady {10 0}
bind .panel <Configure> {wrapUi %w}
wrapUi 485
stopSession ""
focus .panel.send
if {$::tcl_platform(platform) eq "windows"} {
    update idletasks
    if {![catch {native drop [wm frame .]}]} {
        set dragHint "Tip: drop files here to send them to your phone."
    }
} elseif {![catch {package require tkdnd}]} {
    tkdnd::drop_target register . DND_Files
    bind . <<Drop:DND_Files>> {begin send %D}
    set dragHint "Tip: drop files here to send them to your phone."
}
wm protocol . WM_DELETE_WINDOW {stopSession; destroy .}
poll
