# Match the Python edition's desktop window; keep the transfer backend native.
wm title . QrOpen
wm resizable . 0 0
wm withdraw .

set link {}
set channel {}
set timer {}
set startupJob {}
set candidate {}
set registered 0
set sharedFolder {}
set folderLabel {}
set rendered 0

proc defaultFolder {} {
    set home [file normalize ~]
    set desktop [file join $home Desktop]
    if {[file isdirectory $desktop]} {return $desktop}
    return $home
}
proc changeFolder {} {
    set chosen [tk_chooseDirectory -mustexist 1 -initialdir $::sharedFolder]
    if {$chosen eq ""} return
    if {[catch {native folder $chosen} reason]} {
        tk_messageBox -type ok -icon error -title QrOpen -message $reason
        return
    }
    set ::sharedFolder $chosen
    set ::folderLabel [file nativename $chosen]
}
proc openLink {} {
    if {$::link eq ""} return
    if {$::tcl_platform(platform) eq "windows"} {
        set browser [file join $::env(SystemRoot) explorer.exe]
    } else {
        set browser xdg-open
    }
    catch {exec $browser $::link &}
}
proc stopSharing {} {
    global channel timer startupJob link
    if {$startupJob ne ""} {after cancel $startupJob; set startupJob {}}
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
    set link {}
}
proc closeApp {} {
    stopSharing
    destroy .
}
proc startupError {reason} {
    # A modal message runs its own event loop; detach the tunnel callback first.
    stopSharing
    tk_messageBox -type ok -icon error -title QrOpen -message $reason
    destroy .
}
proc qr244 {url} {
    # The native QR PPM already has the original four-module quiet zone.
    # Snap to nearest whole modules and match the original 244-pixel image.
    set source [native qr $url]
    if {![regexp {^P6\n([0-9]+) ([0-9]+)\n255\n} $source header width height] || $width != $height} {
        error "Could not generate the QR code."
    }
    binary scan $source @[string length $header]c* pixels
    set coords {}
    for {set i 0} {$i < 244} {incr i} {
        lappend coords [expr {((2 * $i + 1) * $width) / 488}]
    }
    set lines {}
    for {set row 0} {$row < $height} {incr row} {
        set rgb {}
        foreach col $coords {
            set level [lindex $pixels [expr {3 * ($row * $width + $col)}]]
            if {$level == 0} {append rgb \x00\x00\x00} else {append rgb \xff\xff\xff}
        }
        lappend lines $rgb
    }
    set result "P6\n244 244\n255\n"
    foreach row $coords {append result [lindex $lines $row]}
    return [binary format a* $result]
}
proc showLink {publicUrl} {
    global link timer rendered
    if {$timer ne ""} {after cancel $timer; set timer {}}
    set link $publicUrl
    qrImage configure -data [qr244 $link] -format ppm
    set rendered 1
    .panel.scan configure -text "Scan with your phone"
    .panel.link configure -cursor hand2 -takefocus 1
    .panel.status configure -text {[x] secure tunnel active}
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
            if {[catch {showLink "$candidate$::sessionPath"} reason]} {startupError $reason; return}
        }
    }
    if {[eof $channel]} {
        startupError "The Cloudflare tunnel disconnected. Open QrOpen again to make a new link."
    }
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
    if {$exe eq ""} {error "Install cloudflared to start a Cloudflare Quick Tunnel."}
    regexp {^(http://[^/]+)(/.*)$} $local -> origin ::sessionPath
    set ::channel [open [list | $exe tunnel {*}$tunnelOptions --url $origin 2>@1] r]
    fconfigure $::channel -blocking 0 -buffering line
    fileevent $::channel readable tunnelOutput
    set ::timer [after 30000 {startupError "Cloudflare Quick Tunnel could not start. Check your internet connection and cloudflared configuration."}]
}
proc buildUi {} {
    set canvas "#fdfcfc"
    set ink "#201d1d"
    set muted "#646262"
    set hairline "#dedada"
    set mono Consolas
    . configure -background $canvas

    ttk::style theme use clam
    ttk::style configure Main.TFrame -background $canvas
    ttk::style configure Hero.TFrame -background $ink
    ttk::style configure Rule.TSeparator -background $hairline
    ttk::style configure Title.TLabel -background $canvas -foreground $ink -font [list $mono 24 bold]
    ttk::style configure Body.TLabel -background $canvas -foreground "#424245" -font [list $mono 10]
    ttk::style configure Meta.TLabel -background $canvas -foreground $muted -font [list $mono 9]
    ttk::style configure Link.TLabel -background $canvas -foreground $ink -font [list $mono 9 underline]
    ttk::style configure Primary.TButton -background $ink -foreground $canvas -borderwidth 0 -padding {18 9} -font [list $mono 10 bold]
    ttk::style map Primary.TButton -background {pressed #0f0000 active #302c2c}
    ttk::style configure Secondary.TButton -background $canvas -foreground $ink -bordercolor "#646262" -borderwidth 1 -padding {18 8} -font [list $mono 10]
    ttk::style map Secondary.TButton -background {pressed #f1eeee active #f8f7f7}

    image create photo windowIcon -data [native logo] -format png
    wm iconphoto . -default windowIcon
    image create photo qrImage -width 244 -height 244
    qrImage put $canvas -to 0 0 244 244

    ttk::frame .panel -padding {28 24} -style Main.TFrame
    grid .panel
    grid columnconfigure .panel {0 1} -weight 1 -uniform actions
    ttk::label .panel.title -text QROPEN -style Title.TLabel -anchor center
    grid .panel.title -row 0 -column 0 -columnspan 2 -sticky ew
    ttk::label .panel.subtitle -text {[ INTERNET FILE TRANSFER ]} -style Meta.TLabel -anchor center
    grid .panel.subtitle -row 1 -column 0 -columnspan 2 -sticky ew -pady {0 18}

    ttk::frame .panel.hero -padding 22 -style Hero.TFrame
    grid .panel.hero -row 2 -column 0 -columnspan 2
    ttk::label .panel.hero.qr -image qrImage -background $canvas
    grid .panel.hero.qr

    ttk::label .panel.scan -text "Connecting..." -style Body.TLabel -anchor center
    grid .panel.scan -row 3 -column 0 -columnspan 2 -sticky ew -pady {18 4}
    ttk::label .panel.link -textvariable link -style Link.TLabel -anchor center -justify center -wraplength 300 -takefocus 0
    grid .panel.link -row 4 -column 0 -columnspan 2 -sticky ew
    bind .panel.link <Button-1> openLink
    bind .panel.link <Return> openLink

    ttk::separator .panel.rule -style Rule.TSeparator
    grid .panel.rule -row 5 -column 0 -columnspan 2 -sticky ew -pady 18
    ttk::label .panel.folderHeading -text {[+] SHARED FOLDER} -style Meta.TLabel -anchor center
    grid .panel.folderHeading -row 6 -column 0 -columnspan 2 -sticky ew
    ttk::label .panel.folder -textvariable folderLabel -width 40 -style Body.TLabel -anchor center
    grid .panel.folder -row 7 -column 0 -columnspan 2 -sticky ew -pady {4 16}
    ttk::button .panel.change -text "Change folder" -command changeFolder -style Primary.TButton -state disabled
    grid .panel.change -row 8 -column 0 -sticky ew -padx {0 4}
    ttk::button .panel.close -text Close -command closeApp -style Secondary.TButton
    grid .panel.close -row 8 -column 1 -sticky ew -padx {4 0}
    ttk::label .panel.status -text {[ ] starting secure tunnel} -style Meta.TLabel -anchor center
    grid .panel.status -row 9 -column 0 -columnspan 2 -sticky ew -pady {18 0}
    wm protocol . WM_DELETE_WINDOW closeApp
}
proc startSharing {} {
    set ::startupJob {}
    if {[catch {
        set ::sharedFolder [defaultFolder]
        set ::folderLabel [file nativename $::sharedFolder]
        set local [native start shared 127.0.0.1 $::sharedFolder]
        .panel.change state !disabled
        startTunnel $local
    } reason]} {startupError $reason}
}
proc queueSharing {} {
    bind .panel.hero <Map> {}
    # Let the visible window paint before touching the default folder,
    # starting the server or spawning cloudflared.
    set ::startupJob [after 50 startSharing]
}
proc openApp {} {
    buildUi
    bind .panel.hero <Map> queueSharing
    tk::PlaceWindow . center
}
# Tests source the same component, then supply an isolated local session.
if {![info exists ::qropenTestMode]} {openApp}
