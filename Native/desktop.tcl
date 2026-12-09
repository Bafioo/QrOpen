# Private desktop theme preview; keep the transfer workflow unchanged.
wm title . QR-OPEN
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
set actionText {}
set action commandNone
set tunnelReason {}
set retryPending 0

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
        tk_messageBox -type ok -icon error -title QR-OPEN -message $reason
        return
    }
    set ::sharedFolder $chosen
    set ::folderLabel [file nativename $chosen]
}
proc commandNone {} {}
proc activateLink {} {
    $::action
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
proc stopTunnel {{terminate 1}} {
    global channel timer
    if {$timer ne ""} {after cancel $timer; set timer {}}
    if {$channel ne ""} {
        fileevent $channel readable {}
        foreach p [expr {$terminate ? [pid $channel] : {}}] {
            if {$::tcl_platform(platform) eq "windows"} {
                catch {exec [file join $::env(SystemRoot) System32 taskkill.exe] /PID $p /F}
            } else {catch {exec /bin/kill -TERM $p}}
        }
        catch {close $channel}
        set channel {}
    }
}
proc stopSharing {} {
    global startupJob link
    if {$startupJob ne ""} {after cancel $startupJob; set startupJob {}}
    stopTunnel
    native stop
    set link {}
}
proc clearLink {} {
    set ::link {}
    set ::rendered 0
    set ::action commandNone
    set ::actionText {}
    qrImage put "#fdfcfc" -to 0 0 244 244
    .panel.link configure -cursor {} -takefocus 0
}
proc closeApp {} {
    stopSharing
    destroy .
}
proc startupError {reason} {
    stopSharing
    clearLink
    .panel.scan configure -text $reason
    .panel.status configure -text {[!] no active tunnel} -style Status.TLabel
    .panel.change state disabled
    set ::actionText "Retry connection"
    set ::action startSharing
    .panel.link configure -cursor hand2 -takefocus 1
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
    qrImage configure -data [qr244 $publicUrl] -format ppm
    set link $publicUrl
    set ::actionText $publicUrl
    set ::action openLink
    set rendered 1
    .panel.scan configure -text "Scan with your phone"
    .panel.link configure -cursor hand2 -takefocus 1
    .panel.status configure -text {[x] secure tunnel active} -style Status.TLabel
}
# Categorize only known messages. Never display or save raw helper output:
# it can include a live URL, system paths, IPs, or configuration details.
proc tunnelFailureKind {line} {
    if {[regexp -nocase {status 429|too many requests|rate.limit} $line]} {return limited}
    if {[regexp -nocase {certificate verify|certificate signed|x509:|tls handshake} $line]} {return tls}
    if {[regexp -nocase {lookup .*no such host|lookup .*server misbehaving|lookup .*dial udp|could not resolve|failed to resolve|dns.*fail} $line]} {return dns}
    if {[regexp -nocase {failed to dial.*\mquic\M|\mquic\M.*(timeout|no recent network activity)|registration.*(timed out|timeout)} $line]} {return quic}
    if {[regexp -nocase {7844|failed to dial to edge|connection refused|network is unreachable} $line]} {return network}
    if {[regexp -nocase {failed to request quick tunnel|quick tunnel provisioning failed} $line]} {return service}
    return {}
}
proc tunnelEnded {state} {
    global link candidate tunnelReason retryPending
    set wasReady [expr {$link ne ""}]
    stopTunnel [expr {$state eq "timeout"}]
    clearLink
    if {$tunnelReason eq "" && $state eq "timeout" && $candidate ne ""} {set tunnelReason quic}
    if {!$wasReady && !$retryPending && $tunnelReason in {quic network service {}}} {
        set retryPending 1
        set protocol [expr {$tunnelReason eq "quic" ? "http2" : "auto"}]
        .panel.scan configure -text "Reconnecting..."
        .panel.status configure -text {[ ] retrying secure tunnel} -style Status.TLabel
        set ::startupJob [after 800 [list launchTunnel $protocol]]
        return
    }
    if {$wasReady} {
        set message "Cloudflare tunnel disconnected."
    } else {
        switch -- $tunnelReason {
            dns {set message "Cloudflare DNS lookup failed."}
            tls {set message "Cloudflare TLS connection failed."}
            limited {set message "Cloudflare rate limit. Retry later."}
            quic - network {set message "Cloudflare connection blocked or unavailable."}
            service {set message "Cloudflare could not create a link."}
            default {set message "Cloudflare closed before the link was ready."}
        }
    }
    startupError $message
}
proc tunnelOutput {} {
    global channel candidate registered link tunnelReason
    if {$channel eq ""} return
    while {[gets $channel line] >= 0} {
        set kind [tunnelFailureKind $line]
        # Generic shutdown/error-summary messages must not replace a more
        # specific failure previously emitted by cloudflared.
        if {$kind ne "" && ($tunnelReason in {{} network service} || $kind in {dns tls limited})} {
            set tunnelReason $kind
        }
        if {[regexp {https://[a-z0-9-]+\.trycloudflare\.com\M} $line candidateUrl]} {
            set candidate $candidateUrl
        }
        if {[string first "Registered tunnel connection" $line] >= 0} {set registered 1}
        if {$link eq "" && $registered && $candidate ne ""} {
            if {[catch {showLink "$candidate$::sessionPath"} reason]} {startupError $reason; return}
        }
    }
    if {[eof $channel]} {tunnelEnded eof}
}
proc launchTunnel {protocol} {
    set ::startupJob {}
    set ::candidate {}
    set ::registered 0
    set ::tunnelReason {}
    if {[catch {
        set ::channel [open [list | {*}$::tunnelCommand --protocol $protocol --url $::origin 2>@1] r]
        fconfigure $::channel -blocking 0 -buffering line
        fileevent $::channel readable tunnelOutput
        set ::timer [after 30000 [list tunnelEnded timeout]]
    }]} {startupError "Could not launch cloudflared."}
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
    if {![regexp {^(http://127\.0\.0\.1:[0-9]+)(/.*)$} $local -> ::origin ::sessionPath]} {
        error "Could not prepare the local sharing link."
    }
    set ::tunnelCommand [list $exe tunnel {*}$tunnelOptions]
    set ::retryPending 0
    launchTunnel auto
}
proc monoFamily {} {
    set installed [font families]
    foreach family {{Berkeley Mono} {IBM Plex Mono} Menlo Monaco Consolas {Liberation Mono} {Courier New}} {
        if {[lsearch -nocase -exact $installed $family] >= 0} {return $family}
    }
    return Courier
}
proc buttonPlate {name fill border} {
    # Flat, four-pixel corners; the center of this nine-slice image stretches.
    image create photo $name -width 12 -height 12
    foreach {y lo hi} {0 4 8 1 2 10 2 1 11 3 1 11 4 0 12 5 0 12 6 0 12 7 0 12 8 1 11 9 1 11 10 2 10 11 4 8} {
        $name put $border -to $lo $y $hi [expr {$y + 1}]
        if {$y > 0 && $y < 11} {
            $name put $fill -to [expr {$lo + 1}] $y [expr {$hi - 1}] [expr {$y + 1}]
        }
    }
}
set qropenWordmark {
    {01110 10001 10101 10010 01101}
    {11110 10001 11110 10100 10010}
    {00000 00000 01110 00000 00000}
    {01110 10001 10001 10001 01110}
    {11110 10001 11110 10000 10000}
    {11111 10000 11110 10000 11111}
    {10001 11001 10101 10011 10001}
}
proc blockWordmark {c color} {
    # A five-row block wordmark, not a new icon or an image asset.
    set x 0
    foreach glyph $::qropenWordmark {
        set y 0
        foreach line $glyph {
            set u $x
            foreach pixel [split $line {}] {
                if {$pixel} {$c create rectangle $u $y [expr {$u + 4}] [expr {$y + 4}] -outline {} -fill $color}
                incr u 4
            }
            incr y 4
        }
        incr x 24
    }
}
proc buildUi {} {
    # Desktop adaptation of main's DESIGN.md palette and terminal hierarchy.
    set bg "#fdfcfc"
    set ink "#201d1d"
    set deep "#0f0000"
    set prompt "#302c2c"
    set body "#424245"
    set muted "#646262"
    set hairline "#e0dcdc"
    set mono [monoFamily]
    . configure -background $bg

    ttk::style theme use clam
    ttk::style configure Main.TFrame -background $bg
    ttk::style configure Kicker.TLabel -background $bg -foreground $ink -font [list $mono 9 bold]
    ttk::style configure Hint.TLabel -background $bg -foreground $muted -font [list $mono 9]
    ttk::style configure Body.TLabel -background $bg -foreground $ink -font [list $mono 13 bold]
    ttk::style configure Link.TLabel -background $bg -foreground $ink -font [list $mono 9 underline]
    ttk::style configure Folder.TLabel -background $bg -foreground $body -font [list $mono 10]
    ttk::style configure Status.TLabel -background $bg -foreground $muted -font [list $mono 9]
    ttk::style configure Rule.TSeparator -background $hairline

    buttonPlate primaryPlate $ink $ink
    buttonPlate pressedPlate $deep $deep
    buttonPlate outlinePlate $bg $muted
    buttonPlate outlinePressed "#f1eeee" $muted
    buttonPlate disabledPlate "#f1eeee" "#f1eeee"
    foreach {kind normal pressed} {Primary primaryPlate pressedPlate Secondary outlinePlate outlinePressed} {
        ttk::style element create ${kind}.plate image [list $normal disabled disabledPlate pressed $pressed] -border 5 -sticky nswe
        ttk::style layout ${kind}.TButton [list ${kind}.plate -sticky nswe -children {
            Button.focus -sticky nswe -children {
                Button.padding -sticky nswe -children {Button.label -sticky nswe}
            }
        }]
        ttk::style configure ${kind}.TButton -padding {16 9} -font [list $mono 10 bold] -focusthickness 1
        ttk::style map ${kind}.TButton -foreground {disabled #746f6f}
    }
    ttk::style configure Primary.TButton -foreground $bg -focuscolor "#a9a2a2"
    ttk::style configure Secondary.TButton -foreground $ink -focuscolor $ink

    image create photo windowIcon -data [native logo] -format png
    wm iconphoto . -default windowIcon
    image create photo qrImage -width 244 -height 244
    qrImage put $bg -to 0 0 244 244

    ttk::frame .panel -padding {24 20 24 16} -style Main.TFrame
    grid .panel -sticky nsew
    grid columnconfigure .panel {0 1} -weight 1 -uniform buttons
    canvas .panel.wordmark -width 164 -height 20 -background $bg -highlightthickness 0
    blockWordmark .panel.wordmark $ink
    grid .panel.wordmark -row 0 -column 0 -columnspan 2
    ttk::label .panel.kicker -text {[ INTERNET FILE TRANSFER ]} -style Hint.TLabel
    grid .panel.kicker -row 1 -column 0 -columnspan 2 -pady {6 0}
    ttk::separator .panel.top -style Rule.TSeparator
    grid .panel.top -row 2 -column 0 -columnspan 2 -sticky ew -pady {8 12}

    canvas .panel.hero -width 392 -height 326 -background $ink -highlightthickness 0
    grid .panel.hero -row 3 -column 0 -columnspan 2 -pady {0 14}
    .panel.hero create rectangle 12 12 380 36 -outline {} -fill $prompt
    .panel.hero create text 24 24 -anchor w -text {> qr-open share} -fill $bg -font [list $mono 9 bold]
    .panel.hero create text 370 24 -anchor e -text {[ HTTPS ]} -fill $bg -font [list $mono 9]
    .panel.hero create rectangle 66 44 326 304 -fill $bg -outline {}
    label .panel.hero.qr -image qrImage -background $bg -borderwidth 0 -highlightthickness 0
    .panel.hero create window 196 174 -window .panel.hero.qr
    .panel.hero create text 196 314 -text {PC <-> PHONE} -fill "#d3cdcd" -font [list $mono 8]

    ttk::label .panel.scan -text "Connecting..." -style Body.TLabel -anchor center -justify center -wraplength 378
    grid .panel.scan -row 4 -column 0 -columnspan 2 -sticky ew
    ttk::label .panel.hint -text "Send or receive files from the same link." -style Hint.TLabel -anchor center
    grid .panel.hint -row 5 -column 0 -columnspan 2 -sticky ew -pady {3 6}
    ttk::label .panel.link -textvariable actionText -style Link.TLabel -anchor center -justify center -wraplength 376 -takefocus 0
    grid .panel.link -row 6 -column 0 -columnspan 2 -sticky ew
    bind .panel.link <Button-1> activateLink
    bind .panel.link <Return> activateLink
    bind .panel.link <space> activateLink

    ttk::separator .panel.rule -style Rule.TSeparator
    grid .panel.rule -row 7 -column 0 -columnspan 2 -sticky ew -pady {12 10}
    ttk::label .panel.folderHeading -text {[+] SHARED FOLDER} -style Kicker.TLabel
    grid .panel.folderHeading -row 8 -column 0 -columnspan 2 -sticky w
    ttk::label .panel.folder -textvariable folderLabel -style Folder.TLabel -anchor w -wraplength 376
    grid .panel.folder -row 9 -column 0 -columnspan 2 -sticky w -pady {3 12}
    ttk::button .panel.change -text "Change folder" -command changeFolder -style Primary.TButton -state disabled
    grid .panel.change -row 10 -column 0 -sticky ew -padx {0 4}
    ttk::button .panel.close -text Close -command closeApp -style Secondary.TButton
    grid .panel.close -row 10 -column 1 -sticky ew -padx {4 0}
    ttk::label .panel.status -text {[ ] starting secure tunnel} -style Status.TLabel -anchor center
    grid .panel.status -row 11 -column 0 -columnspan 2 -sticky ew -pady {10 0}
    wm protocol . WM_DELETE_WINDOW closeApp
}
proc startSharing {} {
    set ::startupJob {}
    if {[catch {
        clearLink
        .panel.scan configure -text "Connecting..."
        .panel.status configure -text {[ ] starting secure tunnel} -style Status.TLabel
        if {$::sharedFolder eq ""} {set ::sharedFolder [defaultFolder]}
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
