# Play Grizzle: updates the Grizzle addon and client patch from GitHub, then starts WoW.
# Lives in the WoW folder (next to Wow.exe). Run it through play-grizzle.cmd.
# It opens a window with the realm choice (Veilmoor or Veilmoor Test), the patch notes, whether the server is up and a
# Play button. The realm decides the branch it downloads (main or test), since the client patch only matches its own
# server, and the choice is remembered through the realm pinned in WTF/Config.wtf. -Branch test preselects Veilmoor
# Test (the old play-grizzle-test.cmd passes it).
# If the update fails (no internet, GitHub down), it says so and you can play with what you have, as long as that's the
# chosen realm's addon and client patch (otherwise it offers Retry). It downloads only when the realm's branch has a
# new commit, and not while WoW is running (WoW locks the client patch). If the window can't open, it carries on in
# the console as the launcher did before (-Console forces that).
# It updates itself: when the download has a newer play-grizzle.ps1, it replaces this file and runs
# the new one (-NoSelfUpdate stops that from repeating).

param([string]$Branch = "", [switch]$NoSelfUpdate, [switch]$Console, [switch]$Hidden)

$Repo   = "gracks/grizzle-addon"   # GitHub owner/repo holding the addon
$Realms = @{ main = "Veilmoor"; test = "Veilmoor Test" }   # the names in the realm list
$OldRealms = @{ main = "Grizzle"; test = "Grizzle Test" }  # their names before Oct 30 2026
$Ports  = @{ main = 8086; test = 8087 }                   # each realm's world server, for the online check

$ErrorActionPreference = "Stop"
$WowDir = $PSScriptRoot
$AddOns = Join-Path $WowDir "Interface\AddOns"
$Addon  = Join-Path $AddOns "grizzle"
$Config = Join-Path $WowDir "WTF\Config.wtf"
$PatchName = "patch-G.MPQ"
$Installed = Join-Path $WowDir "WTF\grizzle-installed.txt"   # what the addon and client patch came from (Get-Installed)
$TmpRoot = Join-Path ([IO.Path]::GetTempPath()) ("grizzle-" + [Guid]::NewGuid())
$Rerun  = $false

# No -Branch: the realm the last launch pinned
if (-not $Branch) {
    $Text = if (Test-Path $Config) { Get-Content -Raw $Config } else { "" }
    $Branch = if ($Text -match '(?m)^SET realmName "(Veilmoor|Grizzle) Test"') { "test" } else { "main" }
}
if ($Branch -ne "test") { $Branch = "main" }

function Get-Url($B) { "https://github.com/$Repo/archive/refs/heads/$B.zip" }

# What the installed addon and client patch came from: @{ Branch; Sha; When } (the addon repo's commit and when it was
# published, ISO time; "" if unknown), "partial" if an install broke off, or $null if no launcher recorded it (installed
# before Oct 31 2026)
function Get-Installed {
    if (-not (Test-Path $Installed)) { return $null }
    $W = @("$(Get-Content -Raw $Installed)".Trim() -split '\s+')
    if ($W[0] -notin "main", "test") { return "partial" }
    @{ Branch = $W[0]; Sha = $(if ($W.Count -gt 1) { $W[1] } else { "" }); When = $(if ($W.Count -gt 2) { $W[2] } else { "" }) }
}

# When the installed files were published, in local time ("Oct 31, 8:41 PM"), or "" if unknown
function Get-FilesDate {
    $I = Get-Installed
    if (-not ($I -is [hashtable] -and $I.When)) { return "" }
    try { ([DateTimeOffset]::Parse($I.When, [Globalization.CultureInfo]::InvariantCulture)).LocalDateTime.ToString("MMM d, h:mm tt") }
    catch { "" }
}

# "Up to date. Last update: Oct 31, 8:41 PM.", so a player can tell which files they have
function Get-UpToDate {
    $D = Get-FilesDate
    "Up to date." + $(if ($D) { " Last update: $D." } else { "" })
}

# Whether the installed files can play realm $B: they're its own, or from before the launcher recorded that
function Test-FilesFor($B) {
    $I = Get-Installed
    ($null -eq $I) -or ($I -is [hashtable] -and $I.Branch -eq $B)
}

# WoW keeps patch-G.MPQ locked while it runs, so an update then would get the addon in but not the patch
function Test-WowRunning {
    $Exe = Join-Path $WowDir "Wow.exe"
    try { [bool](Get-Process -Name Wow -ErrorAction SilentlyContinue | Where-Object { -not $_.Path -or $_.Path -eq $Exe }) }
    catch { $false }   # can't tell: update as before
}

# Installs a downloaded addon zip: the addon, the client patch, and the patch notes and banner the window shows (kept in
# the addon folder; WoW only loads what grizzle.toc lists), and records them as branch $B, commit $Sha published at
# $When. Returns $true if the zip's launcher replaced this script.
function Install-Download($Zip, $B, $Sha, $When) {
    $Out = Join-Path (Split-Path $Zip) "unzipped"
    Expand-Archive -Path $Zip -DestinationPath $Out
    $Src = Get-ChildItem -Path $Out -Directory -Recurse -Filter "grizzle" |
        Where-Object { Test-Path (Join-Path $_.FullName "grizzle.toc") } | Select-Object -First 1
    if (-not $Src) { throw "the download has no addon folder" }
    $Root = $Src.Parent.FullName
    New-Item -ItemType Directory -Force -Path (Split-Path $Installed) | Out-Null
    Set-Content -Encoding ASCII -Path $Installed -Value "partial"
    New-Item -ItemType Directory -Force -Path $AddOns | Out-Null
    if (Test-Path $Addon) { Remove-Item -Recurse -Force $Addon }
    Copy-Item -Recurse -Path $Src.FullName -Destination $Addon
    Remove-Item -Force -Path (Join-Path $WowDir "WTF\grizzle-notes-*.txt") -ErrorAction SilentlyContinue   # the old "new since" copies
    $P = Join-Path $Root "PATCHNOTES.md"
    if (Test-Path $P) { Copy-Item -Force -Path $P -Destination $Addon }
    Get-ChildItem -Path (Join-Path $Root "launcher") -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^(banner.*\.(jpg|png)|title\.png)$' } | Copy-Item -Force -Destination $Addon
    # Client patch: WoW loads it on top of its own files. Deleting it puts the client back to stock.
    $Patch = Join-Path $Root "client-patch\$PatchName"
    if (Test-Path $Patch) { Copy-Item -Force -Path $Patch -Destination (Join-Path $WowDir "Data\$PatchName") }
    Set-Content -Encoding ASCII -Path $Installed -Value "$B $Sha $When"
    # Launcher: replace this script with the downloaded one if it differs and has no syntax errors.
    $New = Join-Path $Root "launcher\play-grizzle.ps1"
    if (-not $NoSelfUpdate -and (Test-Path $New) -and
        (Get-FileHash $New).Hash -ne (Get-FileHash $PSCommandPath).Hash) {
        $Errors = $null
        [Management.Automation.Language.Parser]::ParseFile($New, [ref]$null, [ref]$Errors) | Out-Null
        if (-not $Errors) {
            Copy-Item -Force -Path $New -Destination $PSCommandPath
            return $true
        }
    }
    return $false
}

# One launcher, one realm: the client patch only matches the server it came with, so pin the realm the client logs
# in to and tell the addon, which warns if the realm list is used to go elsewhere (doc/grizzle/launcher.md)
function Set-Realm($B) {
    $Realm = $Realms[$B]
    New-Item -ItemType Directory -Force -Path (Split-Path $Config) | Out-Null
    $Lines = @()
    if (Test-Path $Config) { $Lines = @(Get-Content $Config | Where-Object { $_ -notmatch '^SET realmName ' }) }
    Set-Content -Encoding ASCII -Path $Config -Value ($Lines + "SET realmName ""$Realm""")
    if (Test-Path $Addon) {
        Set-Content -Encoding ASCII -Path (Join-Path $Addon "launcher.lua") -Value "GrizzleLauncherRealm = ""$Realm"";"
    }
    # The client keeps each character's macros, bindings and saved variables under WTF\Account\<account>\<realm>, so
    # carry them over from the realm's old name (a failed move only warns: it must never stop WoW from starting)
    $Old = $OldRealms[$B]
    Get-ChildItem -Directory -Path (Join-Path $WowDir "WTF\Account") -ErrorAction SilentlyContinue | ForEach-Object {
        $From = Join-Path $_.FullName $Old
        if ((Test-Path $From) -and -not (Test-Path (Join-Path $_.FullName $Realm))) {
            try { Rename-Item -Path $From -NewName $Realm }
            catch { Write-Warning "Couldn't rename $From to $($Realm): $($_.Exception.Message)" }
        }
    }
}

# Returns $false if Wow.exe isn't there.
function Start-Wow {
    $Exe = Join-Path $WowDir "Wow.exe"
    if (-not (Test-Path $Exe)) { return $false }
    # Item cache: the server changes item stats, and the client shows its cached copy until this is gone.
    # WoW rebuilds it as you play.
    Remove-Item -Recurse -Force (Join-Path $WowDir "Cache\WDB") -ErrorAction SilentlyContinue
    Start-Process -FilePath $Exe -WorkingDirectory $WowDir
    return $true
}

# Shows or hides this console window ($null: only compiles the helper, so a later call is instant)
function Set-ConsoleShown($Show) {
    try {
        Add-Type -Name Console -Namespace GrizzleLauncher -MemberDefinition @'
[DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
[DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
'@ -ErrorAction SilentlyContinue
        if ($null -eq $Show) { return }
        [GrizzleLauncher.Console]::ShowWindow([GrizzleLauncher.Console]::GetConsoleWindow(), $(if ($Show) { 5 } else { 0 })) | Out-Null
    } catch { }
}

# The launcher as it was before the window: update, pin the realm, start WoW.
function Invoke-Console {
    Set-ConsoleShown $true
    try {
        Write-Host "Updating for $($Realms[$Branch])..."
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        New-Item -ItemType Directory -Force -Path $TmpRoot | Out-Null
        $Zip = Join-Path $TmpRoot "addon.zip"
        Invoke-WebRequest -UseBasicParsing -Uri (Get-Url $Branch) -OutFile $Zip
        $script:Rerun = Install-Download $Zip $Branch "" ""
        Write-Host "The addon and client patch are up to date."
    }
    catch {
        Write-Warning "Couldn't update the addon or client patch: $($_.Exception.Message)"
        Write-Warning "Starting WoW with what you already have."
        Start-Sleep -Seconds 3
    }
    finally {
        if (Test-Path $TmpRoot) { Remove-Item -Recurse -Force $TmpRoot -ErrorAction SilentlyContinue }
    }
    if ($Rerun) {
        Write-Host "Launcher updated."
        & $PSCommandPath -Branch $Branch -NoSelfUpdate -Console:$Console
        exit
    }
    try { Set-Realm $Branch } catch { Write-Warning "Couldn't set the realm to $($Realms[$Branch]): $($_.Exception.Message)" }
    if (-not (Start-Wow)) {
        Write-Warning "Wow.exe isn't next to this script. Put the launcher in your WoW folder."
        Read-Host "Press Enter to close"
        exit 1
    }
    exit
}

if ($Console) { Invoke-Console }

# The window needs no console, but hiding the one the .cmd opened fails under Windows Terminal (Windows 11's default),
# which owns that window. So start again in a classic console (conhost) that opens hidden, and let this one close.
# Invoke-Console shows the hidden one if the window can't open. If conhost won't start, carry on here.
if (-not $Hidden) {
    try {
        $Args_ = @("powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", """$PSCommandPath""",
            "-Branch", $Branch, "-Hidden")
        if ($NoSelfUpdate) { $Args_ += "-NoSelfUpdate" }
        Start-Process -FilePath "conhost.exe" -ArgumentList $Args_ -WindowStyle Hidden -WorkingDirectory $WowDir
        exit
    } catch { }
}

# ---- The window ----

# Patch notes: PATCHNOTES.md from the last download. The dropdown above them picks a version ("# v1.2 ..." headings),
# newest first, and the window opens on the newest.

# A version heading as the dropdown shows it: "# v1.7 (12/22/2026)" is "v1.7 - Dec 22", with the year if it isn't this
# year's, and "# v1.8 (in progress)" is "v1.8 - in progress"
function Get-VersionLabel([string]$Line) {
    if ($Line -notmatch '^# (v\S+)\s*(?:\((.+)\))?') { return $Line }
    $V = $Matches[1]
    $When = $Matches[2]
    if (-not $When) { return $V }
    try {
        $Us = [Globalization.CultureInfo]::InvariantCulture
        $D = [datetime]::ParseExact($When, "MM/dd/yyyy", $Us)
        $When = $D.ToString($(if ($D.Year -eq (Get-Date).Year) { "MMM d" } else { "MMM d, yyyy" }), $Us)
    } catch { }   # not a date: as written
    "$V - $When"
}

# Reads the notes into $NoteLines and fills the dropdown with each version. Selecting the first at the end shows it
# (the dropdown's change event draws the notes).
function Read-Notes {
    $script:NoteLines = @()
    $Path = Join-Path $Addon "PATCHNOTES.md"
    if (Test-Path $Path) {
        $script:NoteLines = @(Get-Content -Encoding UTF8 $Path | ForEach-Object { @{ Text = $_ } })
    }
    # $ViewKeys: the line index of each dropdown item's version heading
    $script:ViewKeys = @()
    $Pick.Items.Clear()
    for ($I = 0; $I -lt $NoteLines.Count; $I++) {
        if ($NoteLines[$I].Text -match '^# (v\S+)') {
            [void]$Pick.Items.Add((Get-VersionLabel $NoteLines[$I].Text))
            $script:ViewKeys += $I
        }
    }
    if ($Pick.Items.Count) { $Pick.SelectedIndex = 0 } else { Show-Notes }
}

# A version's notes, from below its heading (line index; the heading is in the label above) to the next version
function Add-Version($Rtf, [int]$Start) {
    for ($I = $Start + 1; $I -lt $NoteLines.Count; $I++) {
        $T = $NoteLines[$I].Text
        if ($T -match '^# v') { break }
        if ($T.Trim() -and $T -notmatch '^# =+\s*$') { [void]$Rtf.Append((Format-NoteLine $T)) }
    }
}

# RTF text: escapes, and characters past ASCII as \u codes
function ConvertTo-Rtf([string]$Text) {
    $Text = $Text -replace '([\\{}])', '\$1'
    [regex]::Replace($Text, '[^\x00-\x7F]', { param($M) $C = [int][char]$M.Value; "\u$(if ($C -gt 32767) { $C - 65536 } else { $C })?" })
}

# One line of the notes as RTF: headings, bullets, **bold**. \sl264 is 1.1 line spacing.
function Format-NoteLine([string]$Line) {
    if ($Line -match '^(#+) (.*)') {
        $Size = @{ 1 = 30; 2 = 26 }[$Matches[1].Length]; if (-not $Size) { $Size = 23 }
        return "\pard\sb280\sa40\f1\fs$Size\b\cf2 " + (ConvertTo-Rtf $Matches[2]) + "\b0\par`n"
    }
    $Indent = ""
    $Tab = 360
    $Space = "\sa60"
    # A bullet that's only a bold title ("- **Priest**") heads the nested ones under it: space above it, less between them
    if ($Line -match '^- \*\*[^*]+\*\*\s*$') { $Space = "\sb120\sa20" }
    if ($Line -match '^(\s*)- (.*)') {
        $Line = $Matches[2]
        $Mark = 8226
        # A nested bullet ("  - ...") sits further in, with a hollow mark
        if ($Matches[1]) { $Tab = 720; $Mark = 9702; $Space = "\sa30" }
        $Indent = "\li$Tab\fi-220 \u$Mark`?\tab"
    }
    $Body = (ConvertTo-Rtf $Line) -replace '\*\*(.+?)\*\*', '\b $1\b0 '
    "\pard$Space\sl264\slmult1\tx$Tab\f0\fs22\cf1$Indent " + $Body + "\par`n"
}

# View: the index of a version's heading line in $NoteLines ($null when there are no versions). Built as one RTF
# string: appending to the box piece by piece took seconds for the whole file.
function Show-Notes($View = $null) {
    $Rtf = New-Object Text.StringBuilder
    [void]$Rtf.Append('{\rtf1\ansi\deff0{\fonttbl{\f0 Segoe UI;}{\f1 Georgia;}}')
    [void]$Rtf.Append("{\colortbl;\red$($Ink.R)\green$($Ink.G)\blue$($Ink.B);\red$($Gold.R)\green$($Gold.G)\blue$($Gold.B);\red$($Dim.R)\green$($Dim.G)\blue$($Dim.B);}`n")
    $Head.Text = if ($null -eq $View) { "Patch notes" } else { $NoteLines[$View].Text -replace '^# ', '' }
    if ($null -eq $View) {
        [void]$Rtf.Append("\pard\f0\fs22\cf3 No patch notes yet. They come with the next update.\par")
    }
    else {
        Add-Version $Rtf $View
    }
    [void]$Rtf.Append('}')
    $Notes.Rtf = $Rtf.ToString()
    # New text keeps the old scroll offset, so after scrolling down a shorter view showed only its last lines: start
    # every view at the top
    $Notes.SelectionStart = 0
    $Notes.SelectionLength = 0
    $Notes.ScrollToCaret()
}

# From bytes, not the file: an image loaded from a file keeps it locked, and the next update replaces it
function Read-Image($P) {
    try { [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, [IO.File]::ReadAllBytes($P)))) } catch { $null }
}

# The banner's pictures: every banner*.jpg or .png from the addon repo's launcher folder, in name order. With more than
# one, the banner shows each for 10 seconds (BannerTimer), fading from one to the next (Set-BannerIndex). title.png, the
# realm's name, goes on top of them.
function Show-Banner {
    $Old = @($script:BannerImages) + @($script:TitleImage)
    $New = @()
    $Files = Get-ChildItem -Path $Addon -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match '^banner.*\.(jpg|png)$' } | Sort-Object Name
    foreach ($F in $Files) {
        $I = Read-Image $F.FullName
        if ($I) { $New += $I }
    }
    $script:BannerImages = $New
    $script:BannerIndex = 0
    $script:BannerFrom = -1
    $T = Join-Path $Addon "title.png"
    $script:TitleImage = if (Test-Path $T) { Read-Image $T } else { $null }
    foreach ($I in $Old) { if ($I) { $I.Dispose() } }
    $Banner.Invalidate()
}

# Shows picture $I, fading in over the one before it for a second (FadeTimer repaints until it's done)
function Set-BannerIndex($I) {
    $script:BannerFrom = $script:BannerIndex
    $script:BannerIndex = $I
    $script:FadeClock = [Diagnostics.Stopwatch]::StartNew()
    $FadeTimer.Start()
    $Banner.Invalidate()
}

# Draws $Img over a $W x $H area, scaled to cover it and centered, at opacity $A (0 to 1)
function Draw-Cover($G, $Img, $W, $H, $A) {
    $Scale = [Math]::Max($W / $Img.Width, $H / $Img.Height)
    $DW = [int][Math]::Ceiling($Img.Width * $Scale)
    $DH = [int][Math]::Ceiling($Img.Height * $Scale)
    $Rect = New-Object Drawing.Rectangle([int](($W - $DW) / 2), [int](($H - $DH) / 2), $DW, $DH)
    if ($A -ge 1) {
        $G.DrawImage($Img, $Rect)
        return
    }
    $Matrix = New-Object Drawing.Imaging.ColorMatrix
    $Matrix.Matrix33 = [single]$A
    $Attr = New-Object Drawing.Imaging.ImageAttributes
    $Attr.SetColorMatrix($Matrix)
    $G.DrawImage($Img, $Rect, 0, 0, $Img.Width, $Img.Height, [Drawing.GraphicsUnit]::Pixel, $Attr)
    $Attr.Dispose()
}

# Where the banner's controls are, for $N pictures in a $W x $H banner: a dot per picture along the bottom (Dots, with
# a bigger click area in Hits), and the previous/next arrows at the edges
function Get-BannerParts($W, $H, $N) {
    $Size = 10
    $Gap = 10
    $X = [int](($W - ($N * $Size + ($N - 1) * $Gap)) / 2)
    $Y = $H - $Size - 14
    $Dots = @()
    $Hits = @()
    for ($I = 0; $I -lt $N; $I++) {
        $R = New-Object Drawing.Rectangle(($X + $I * ($Size + $Gap)), $Y, $Size, $Size)
        $Dots += $R
        $Hits += New-Object Drawing.Rectangle(($R.X - 5), ($R.Y - 8), ($Size + 10), ($Size + 16))
    }
    $A = 40
    @{
        Dots = $Dots
        Hits = $Hits
        Prev = New-Object Drawing.Rectangle(12, [int](($H - $A) / 2), $A, $A)
        Next = New-Object Drawing.Rectangle(($W - $A - 12), [int](($H - $A) / 2), $A, $A)
    }
}

# Which banner control is at point $P: "prev", "next", a picture's index, or $null
function Get-BannerHit($P) {
    $N = $script:BannerImages.Count
    if ($N -lt 2) { return $null }
    $Parts = Get-BannerParts $Banner.ClientSize.Width $Banner.ClientSize.Height $N
    if ($Parts.Prev.Contains($P)) { return "prev" }
    if ($Parts.Next.Contains($P)) { return "next" }
    for ($I = 0; $I -lt $N; $I++) { if ($Parts.Hits[$I].Contains($P)) { return $I } }
    $null
}

# The realm's address comes from the player's own realmlist (no address in this public script)
function Start-ServerCheck {
    if ($script:Check) { $script:Check.Login.Close(); $script:Check.World.Close() }
    $script:Check = $null
    $Server.Text = ""
    $Host_ = $null
    $LoginPort = 3724
    $Files = @(Get-ChildItem -Path (Join-Path $WowDir "Data\*\realmlist.wtf") -ErrorAction SilentlyContinue) +
        @(Get-Item -Path (Join-Path $WowDir "Data\realmlist.wtf"), $Config -ErrorAction SilentlyContinue)
    foreach ($F in $Files) {
        if ((Get-Content -Raw $F.FullName) -match '(?im)^\s*set\s+realmlist\s+"?([^"\s:]+)(?::(\d+))?') {
            $Host_ = $Matches[1]
            if ($Matches[2]) { $LoginPort = [int]$Matches[2] }
            break
        }
    }
    if (-not $Host_) { return }
    try {
        # The login server too: with only the realm up, nobody gets in
        $Login = New-Object Net.Sockets.TcpClient
        $World = New-Object Net.Sockets.TcpClient
        $script:Check = @{ Login = $Login; World = $World; Start = Get-Date
            LoginTask = $Login.ConnectAsync($Host_, $LoginPort); WorldTask = $World.ConnectAsync($Host_, $Ports[$Branch]) }
        $Server.ForeColor = $Dim
        $Server.Text = "Checking $($Realms[$Branch])..."
    } catch { }
}

# The Play button: "busy" (updating, off), "play", or "retry" (the update didn't happen and the installed files can't
# play this realm, so pressing it updates again)
function Set-Play($Mode) {
    $script:PlayMode = $Mode
    $Play.Text = if ($Mode -eq "retry") { "Retry" } else { "Play" }
    $Play.Enabled = $Mode -ne "busy"
    $Play.BackColor = if ($Play.Enabled) { $Gold } else { $Field }
    $Play.FlatAppearance.BorderColor = if ($Play.Enabled) { $Gold } else { $Edge }
    $Busy.Visible = $Mode -eq "busy"
    # Enter then plays, unless the player is selecting text or picking from a dropdown
    if ($Play.Enabled -and -not ($Notes.SelectionLength -or $Pick.DroppedDown -or $Realm.DroppedDown)) { [void]$Play.Focus() }
}

# The update didn't happen. Playing with what's installed is fine if it's this realm's; another realm's addon and
# client patch would show spells and items wrong here, so then it's Retry instead of Play.
function Stop-Update($Why) {
    if (Test-FilesFor $Branch) {
        $D = Get-FilesDate
        $Status.Text = "$Why You can still play with what you have" + $(if ($D) { " (from $D)" } else { "" }) + "."
        Set-Play "play"
    }
    else {
        $Status.Text = "$Why $($Realms[$Branch]) needs its own files, so press Retry or pick the other realm."
        Set-Play "retry"
    }
}

function Stop-ForWow {
    $Status.Text = "WoW is still running. Close it, then press Retry to update."
    Set-Play "retry"
}

# Updating: first ask GitHub's API for the branch's latest commit and when it was published; when the installed files
# came from it, there's nothing to download. Otherwise download that commit's zip (Complete-Check). The requests and the server
# check run in the background and the timer polls them, so nothing calls back into PowerShell from another thread.
function Start-Update {
    if ($script:Download) { $script:Download.Web.CancelAsync() }   # an update for the other realm
    Set-Play "busy"
    $Status.Text = "Checking for updates to $($Realms[$Branch])..."
    $Web = New-Object Net.WebClient
    $Web.Headers["User-Agent"] = "play-grizzle"   # GitHub's API refuses requests without one
    $Web.Headers["Accept"] = "application/vnd.github+json"
    $script:Download = @{ Web = $Web; Branch = $Branch; Stage = "check"; Start = Get-Date
        Task = $Web.DownloadStringTaskAsync([Uri]"https://api.github.com/repos/$Repo/commits/$Branch") }
}

function Complete-Check {
    $D = $script:Download
    $script:Download = $null
    $Sha = ""
    $When = ""
    if ($D.Task.Status -eq "RanToCompletion") {
        try {
            $J = $D.Task.Result | ConvertFrom-Json
            if ("$($J.sha)" -match '^[0-9a-f]{40}$') {
                $Sha = $Matches[0]
                $When = $J.commit.committer.date   # a string in PowerShell 5, a DateTime in 7
                if ($When -is [datetime]) { $When = $When.ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ssZ") }
                $When = "$When" -replace '\s', ''
            }
        } catch { }
    }
    $I = Get-Installed
    if ($Sha -and $I -is [hashtable] -and $I.Branch -eq $D.Branch -and $I.Sha -eq $Sha) {
        $Status.Text = Get-UpToDate
        Set-Play "play"
        return
    }
    if (Test-WowRunning) { Stop-ForWow; return }
    # No commit (no answer, or the API's limit of 60 requests an hour per address): the branch's newest zip
    $Url = if ($Sha) { "https://github.com/$Repo/archive/$Sha.zip" } else { Get-Url $D.Branch }
    $Status.Text = "Updating for $($Realms[$D.Branch])..."
    $Dir = Join-Path $TmpRoot ([Guid]::NewGuid())
    New-Item -ItemType Directory -Force -Path $Dir | Out-Null
    $Web = New-Object Net.WebClient
    $Zip = Join-Path $Dir "addon.zip"
    $script:Download = @{ Web = $Web; Branch = $D.Branch; Sha = $Sha; When = $When; Stage = "zip"; Zip = $Zip; Size = 0; Seen = Get-Date
        Task = $Web.DownloadFileTaskAsync([Uri]$Url, $Zip) }
}

function Complete-Update {
    $D = $script:Download
    $script:Download = $null
    try {
        if ($D.Task.IsCanceled) { throw "GitHub stopped answering." }
        if ($D.Task.IsFaulted) { throw $D.Task.Exception.InnerException }
        if (Test-WowRunning) { Stop-ForWow; return }   # started during the download
        if (Install-Download $D.Zip $D.Branch $D.Sha $D.When) {
            $script:Rerun = $true   # the launcher changed: open the new one
            $Form.Close()
            return
        }
        $Status.Text = Get-UpToDate
        Set-Play "play"
    }
    catch {
        Stop-Update "Couldn't update: $($_.Exception.Message)"
    }
    Show-Banner
    Read-Notes
}

function Update-Timers {
    $D = $script:Download
    if ($D) {
        if ($D.Task.IsCompleted) { if ($D.Stage -eq "check") { Complete-Check } else { Complete-Update } }
        elseif ($D.Stage -eq "check") {
            if (((Get-Date) - $D.Start).TotalSeconds -gt 10) { $D.Web.CancelAsync() }   # then it downloads anyway
        }
        else {
            # The zip: give up when nothing has arrived for 30 s (on a slow line the whole zip takes longer than that)
            $F = Get-Item -Path $D.Zip -ErrorAction SilentlyContinue
            $Size = if ($F) { $F.Length } else { 0 }
            if ($Size -gt $D.Size) {
                $D.Size = $Size
                $D.Seen = Get-Date
                $Status.Text = "Updating for $($Realms[$D.Branch])... $([Math]::Round($Size / 1MB, 1)) MB"
            }
            elseif (((Get-Date) - $D.Seen).TotalSeconds -gt 30) { $D.Web.CancelAsync() }
        }
    }
    $C = $script:Check
    if (-not $C) { return }
    if (($C.LoginTask.IsCompleted -and $C.WorldTask.IsCompleted) -or ((Get-Date) - $C.Start).TotalSeconds -gt 5) {
        $WorldUp = $C.WorldTask.Status -eq "RanToCompletion"
        $LoginUp = $C.LoginTask.Status -eq "RanToCompletion"
        $Server.ForeColor = if ($WorldUp -and $LoginUp) { $Green } else { $Red }
        $Server.Text = [string][char]0x25CF + " " + $(
            if (-not $WorldUp) { "$($Realms[$Branch]) is down" }
            elseif (-not $LoginUp) { "The login server is down" }
            else { "$($Realms[$Branch]) is up" })
        $C.Login.Close()
        $C.World.Close()
        $script:Check = $null
    }
}

# The notes' text column: at most 900 px, so lines stay readable, and centered. The box itself runs to the window's
# right edge, to keep its scroll bar there.
function Set-Columns {
    $W = $Form.ClientSize.Width
    if ($W -lt 200) { return }   # minimized
    $Col = [Math]::Min(900, $W - 48)
    $Side = [int](($W - $Col) / 2)
    $Views.Padding = New-Object Windows.Forms.Padding(($Side - 4), 8, $Side, 2)   # 4: a label's own left margin
    $Page.Padding = New-Object Windows.Forms.Padding($Side, 0, 0, 0)
    $Notes.RightMargin = $Col
}

# What WinForms can't do by itself: a dropdown in the window's colors (the standard one keeps a light button whatever
# its BackColor), notes without a blinking text cursor, a dark title bar and a dark scroll bar. If it doesn't compile, the window uses the standard ones.
function Add-DarkControls {
    try {
        Add-Type -IgnoreWarnings -ReferencedAssemblies System.Windows.Forms, System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace GrizzleLauncher
{
    public static class Dark
    {
        [DllImport("dwmapi.dll")] static extern int DwmSetWindowAttribute(IntPtr hWnd, int attr, ref int value, int size);
        [DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] static extern int SetWindowTheme(IntPtr hWnd, string app, string ids);

        // Dark mode is attribute 20 (19 before Windows 10 2004); 35 is the bar's exact color, Windows 11 only.
        // Windows versions without them return an error, which changes nothing.
        public static void TitleBar(IntPtr hWnd, Color c)
        {
            int on = 1;
            if (DwmSetWindowAttribute(hWnd, 20, ref on, 4) != 0)
                DwmSetWindowAttribute(hWnd, 19, ref on, 4);
            int color = ColorTranslator.ToWin32(c);
            DwmSetWindowAttribute(hWnd, 35, ref color, 4);
        }

        public static void ScrollBar(IntPtr hWnd)
        {
            SetWindowTheme(hWnd, "DarkMode_Explorer", null);
        }
    }

    // Text can be selected and copied, but there's no text cursor. Windows shows it again on focus, clicks and
    // selecting, so it's hidden after every message (harmless when it's hidden already or another window's).
    public class NotesBox : RichTextBox
    {
        [DllImport("user32.dll")] static extern bool HideCaret(IntPtr hWnd);

        protected override void WndProc(ref Message m)
        {
            base.WndProc(ref m);
            HideCaret(m.HWnd);
        }
    }

    public class DarkCombo : ComboBox
    {
        public Color Edge = Color.Gray;
        public Color EdgeHot = Color.White;
        public Color Selected = Color.DimGray;
        bool hot;

        public DarkCombo()
        {
            DropDownStyle = ComboBoxStyle.DropDownList;
            DrawMode = DrawMode.OwnerDrawFixed;
            ItemHeight = 24;
            SetStyle(ControlStyles.UserPaint | ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer, true);
        }

        void DrawText(Graphics g, string text, Rectangle r)
        {
            TextRenderer.DrawText(g, text, Font, r, ForeColor, TextFormatFlags.Left | TextFormatFlags.VerticalCenter
                | TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine);
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            Graphics g = e.Graphics;
            g.Clear(BackColor);
            DrawText(g, GetItemText(SelectedItem), new Rectangle(6, 0, Width - 32, Height));
            using (Pen p = new Pen(hot || Focused || DroppedDown ? EdgeHot : Edge))
                g.DrawRectangle(p, 0, 0, Width - 1, Height - 1);
            g.SmoothingMode = SmoothingMode.AntiAlias;
            float x = Width - 16, y = Height / 2f;
            using (Pen p = new Pen(ForeColor, 1.6f))
                g.DrawLines(p, new PointF[] { new PointF(x - 4, y - 2), new PointF(x, y + 2), new PointF(x + 4, y - 2) });
        }

        protected override void OnDrawItem(DrawItemEventArgs e)
        {
            // The closed box is OnPaint's
            if ((e.State & DrawItemState.ComboBoxEdit) != 0) { Invalidate(); return; }
            if (e.Index < 0) return;
            using (Brush b = new SolidBrush((e.State & DrawItemState.Selected) != 0 ? Selected : BackColor))
                e.Graphics.FillRectangle(b, e.Bounds);
            DrawText(e.Graphics, GetItemText(Items[e.Index]),
                new Rectangle(e.Bounds.X + 5, e.Bounds.Y, e.Bounds.Width - 5, e.Bounds.Height));
        }

        protected override void OnMouseEnter(EventArgs e) { hot = true; Invalidate(); base.OnMouseEnter(e); }
        protected override void OnMouseLeave(EventArgs e) { hot = false; Invalidate(); base.OnMouseLeave(e); }
        protected override void OnGotFocus(EventArgs e) { Invalidate(); base.OnGotFocus(e); }
        protected override void OnLostFocus(EventArgs e) { Invalidate(); base.OnLostFocus(e); }
        protected override void OnDropDownClosed(EventArgs e) { Invalidate(); base.OnDropDownClosed(e); }
        protected override void OnSelectedIndexChanged(EventArgs e) { Invalidate(); base.OnSelectedIndexChanged(e); }
    }
}
'@
        $script:HasDark = $true
    } catch { $script:HasDark = $false }
}

# A dropdown in the window's colors, or the standard one if those didn't compile
function New-Dropdown($Width) {
    if ($HasDark) {
        $C = New-Object GrizzleLauncher.DarkCombo
        $C.BackColor = $Field
        $C.ForeColor = $Ink
        $C.Edge = $Edge
        $C.EdgeHot = $Gold
        $C.Selected = $Edge
    }
    else {
        $C = New-Object Windows.Forms.ComboBox
        $C.DropDownStyle = "DropDownList"
    }
    $C.Width = $Width
    $C
}

try {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [Windows.Forms.Application]::EnableVisualStyles()
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    New-Item -ItemType Directory -Force -Path $TmpRoot | Out-Null
    Set-ConsoleShown $null   # compiles the console helper now, so hiding the console once the window is up is instant
    Add-DarkControls

    $Back   = [Drawing.Color]::FromArgb(23, 19, 15)
    $Panel   = [Drawing.Color]::FromArgb(33, 27, 21)
    $Ink     = [Drawing.Color]::FromArgb(232, 220, 196)
    $Dim     = [Drawing.Color]::FromArgb(160, 148, 128)
    $Gold    = [Drawing.Color]::FromArgb(217, 164, 65)
    $Field   = [Drawing.Color]::FromArgb(48, 39, 29)      # dropdowns, and Play while it's off
    $Edge    = [Drawing.Color]::FromArgb(104, 82, 48)     # their borders
    $Green   = [Drawing.Color]::FromArgb(120, 190, 100)
    $Red     = [Drawing.Color]::FromArgb(215, 95, 80)
    $FontBody = New-Object Drawing.Font("Segoe UI", 10)
    $FontHead = New-Object Drawing.Font("Georgia", 20, [Drawing.FontStyle]::Bold)
    $FontPlay = New-Object Drawing.Font("Georgia", 14, [Drawing.FontStyle]::Bold)

    $Form = New-Object Windows.Forms.Form
    $Form.Text = "Veilmoor"
    # 1248 x 1040, or less on a smaller screen
    $Work = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $Form.ClientSize = New-Object Drawing.Size([Math]::Min(1248, $Work.Width - 40), [Math]::Min(1040, $Work.Height - 80))
    $Form.MinimumSize = New-Object Drawing.Size(680, 480)
    $Form.StartPosition = "CenterScreen"
    $Form.BackColor = $Back
    $Form.ForeColor = $Ink
    $Form.Font = $FontBody
    try { $Form.Icon = [Drawing.Icon]::ExtractAssociatedIcon((Join-Path $WowDir "Wow.exe")) } catch { }
    $Form.add_HandleCreated({ try { if ($HasDark) { [GrizzleLauncher.Dark]::TitleBar($Form.Handle, $Back) } } catch { } })

    # Docked controls are laid out last-added first, so the notes (Fill) go in first and the banner last.
    $Notes = if ($HasDark) { New-Object GrizzleLauncher.NotesBox } else { New-Object Windows.Forms.RichTextBox }
    $Notes.Dock = "Fill"
    $Notes.ReadOnly = $true
    $Notes.BorderStyle = "None"
    $Notes.BackColor = $Panel
    $Notes.ForeColor = $Ink
    $Notes.DetectUrls = $false
    $Notes.Font = $FontBody
    $Notes.add_HandleCreated({ try { if ($HasDark) { [GrizzleLauncher.Dark]::ScrollBar($Notes.Handle) } } catch { } })
    $Page = New-Object Windows.Forms.Panel   # its left padding places the text column (Set-Columns)
    $Page.Dock = "Fill"
    $Page.BackColor = $Panel
    $Page.Controls.Add($Notes)
    $Form.Controls.Add($Page)

    # Above the notes: the shown version's heading, and on the right the dropdown picking it (Read-Notes fills it)
    $Views = New-Object Windows.Forms.TableLayoutPanel
    $Views.Dock = "Top"
    $Views.Height = 48
    $Views.BackColor = $Panel
    $Views.ColumnCount = 2
    $Views.RowCount = 1
    [void]$Views.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle("Percent", 100)))
    [void]$Views.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle("AutoSize")))
    [void]$Views.RowStyles.Add((New-Object Windows.Forms.RowStyle("Percent", 100)))
    $Head = New-Object Windows.Forms.Label
    $Head.Dock = "Fill"
    $Head.Margin = New-Object Windows.Forms.Padding(0)
    $Head.TextAlign = "MiddleLeft"
    $Head.UseMnemonic = $false
    $Head.Font = $FontHead
    $Head.ForeColor = $Gold
    $Pick = New-Dropdown 170
    $Pick.Anchor = "None"
    $Pick.Margin = New-Object Windows.Forms.Padding(0)
    $Pick.add_SelectedIndexChanged({
        try { if ($Pick.SelectedIndex -ge 0) { Show-Notes $ViewKeys[$Pick.SelectedIndex] } }
        catch { $Status.Text = $_.Exception.Message }
    })
    $Views.Controls.Add($Head, 0, 0)
    $Views.Controls.Add($Pick, 1, 0)
    $Form.Controls.Add($Views)

    # Along the bottom: progress and status on the left; server status, realm and Play on the right
    $Bottom = New-Object Windows.Forms.TableLayoutPanel
    $Bottom.Dock = "Bottom"
    $Bottom.Height = 66
    $Bottom.Padding = New-Object Windows.Forms.Padding(24, 0, 24, 0)
    $Bottom.ColumnCount = 4
    $Bottom.RowCount = 2
    [void]$Bottom.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle("Percent", 100)))
    [void]$Bottom.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle("AutoSize")))
    [void]$Bottom.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle("AutoSize")))
    [void]$Bottom.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle("AutoSize")))
    [void]$Bottom.RowStyles.Add((New-Object Windows.Forms.RowStyle("Absolute", 18)))
    [void]$Bottom.RowStyles.Add((New-Object Windows.Forms.RowStyle("Percent", 100)))
    $Busy = New-Object Windows.Forms.ProgressBar
    $Busy.Style = "Marquee"
    $Busy.Dock = "Fill"
    $Busy.Height = 6
    $Busy.Margin = New-Object Windows.Forms.Padding(0, 10, 16, 2)
    $Status = New-Object Windows.Forms.Label
    $Status.Dock = "Fill"
    $Status.ForeColor = $Dim
    $Status.TextAlign = "TopLeft"
    $Status.Margin = New-Object Windows.Forms.Padding(0, 6, 16, 0)
    $Server = New-Object Windows.Forms.Label
    $Server.AutoSize = $true
    $Server.Anchor = "None"   # centered in its cell
    $Server.Margin = New-Object Windows.Forms.Padding(0, 6, 12, 0)   # its dot makes it taller: level with the realm's text
    $Realm = New-Dropdown 150
    $Realm.Anchor = "None"
    $Realm.Margin = New-Object Windows.Forms.Padding(0, 0, 14, 0)
    [void]$Realm.Items.AddRange(@($Realms.main, $Realms.test))
    $Realm.SelectedIndex = $(if ($Branch -eq "test") { 1 } else { 0 })
    $Play = New-Object Windows.Forms.Button
    $Play.Text = "Play"
    $Play.Font = $FontPlay
    $Play.Size = New-Object Drawing.Size(170, 46)
    $Play.Anchor = "None"
    $Play.Margin = New-Object Windows.Forms.Padding(0)
    $Play.FlatStyle = "Flat"
    $Play.FlatAppearance.BorderColor = $Edge
    $Play.FlatAppearance.MouseOverBackColor = [Drawing.Color]::FromArgb(236, 188, 92)
    $Play.FlatAppearance.MouseDownBackColor = [Drawing.Color]::FromArgb(186, 136, 48)
    $Play.BackColor = $Field   # Set-Play makes it gold when it can be pressed
    $Play.ForeColor = $Back
    $Play.Enabled = $false
    # Windows picks its own color for a disabled button's text, unreadable on this brown: write it again
    $Play.add_Paint({
        param($S, $E)
        if ($Play.Enabled) { return }
        try {
            $R = $Play.ClientRectangle
            $R.Inflate(-3, -3)
            $Fill = New-Object Drawing.SolidBrush($Field)
            $E.Graphics.FillRectangle($Fill, $R)
            $Fill.Dispose()
            [Windows.Forms.TextRenderer]::DrawText($E.Graphics, $Play.Text, $FontPlay, $R, $Dim,
                [Windows.Forms.TextFormatFlags]"HorizontalCenter, VerticalCenter")
        }
        catch { }
    })
    $Bottom.Controls.Add($Busy, 0, 0)
    $Bottom.Controls.Add($Status, 0, 1)
    $Bottom.Controls.Add($Server, 1, 0)
    $Bottom.Controls.Add($Realm, 2, 0)
    $Bottom.Controls.Add($Play, 3, 0)
    foreach ($C in $Server, $Realm, $Play) { $Bottom.SetRowSpan($C, 2) }
    $Form.Controls.Add($Bottom)
    $Form.AcceptButton = $Play

    # Banner: launcher/banner*.jpg (or .png) from the addon repo, in turn (Show-Banner), 22% of the window's height. The image is scaled to cover
    # it and centered, its overflow cut off, so any shape works (a 16:9 screenshot loses some top and bottom). The name in
    # big letters until there is one.
    $script:BannerImages = @()
    $script:BannerIndex = 0
    $script:BannerFrom = -1
    $script:FadeClock = $null
    $script:TitleImage = $null
    $Banner = New-Object Windows.Forms.PictureBox
    $Banner.Dock = "Top"
    $Banner.Height = [int]($Form.ClientSize.Height * 0.22)
    $Banner.BackColor = $Back
    $Banner.Margin = New-Object Windows.Forms.Padding(0)
    $Banner.add_Paint({
        param($S, $E)
        if ($script:BannerImages.Count) {
            $Count = $script:BannerImages.Count
            $W = $Banner.ClientSize.Width
            $H = $Banner.ClientSize.Height
            $E.Graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
            # During a fade: the picture before, with the new one over it, more opaque as the second goes by
            $A = 1
            if ($script:FadeClock -and $script:BannerFrom -ge 0) {
                $A = [Math]::Min(1, $script:FadeClock.ElapsedMilliseconds / 1000)
            }
            if ($A -lt 1) {
                # Cheaper scaling while it moves (the pictures are only shrunk a little, so it looks the same)
                $E.Graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::Bilinear
                Draw-Cover $E.Graphics $script:BannerImages[$script:BannerFrom % $Count] $W $H 1
            }
            Draw-Cover $E.Graphics $script:BannerImages[$script:BannerIndex % $Count] $W $H $A
            # The bottom fades into the panel below. The gradient starts a pixel above what's filled: GDI+ can draw its
            # first line in the end color.
            $FH = [int]($H * 0.2)
            if ($FH -gt 0) {
                $Fade = New-Object Drawing.Drawing2D.LinearGradientBrush(
                    (New-Object Drawing.Rectangle(0, ($H - $FH - 1), $W, ($FH + 1))),
                    [Drawing.Color]::FromArgb(0, $Panel), $Panel, [Drawing.Drawing2D.LinearGradientMode]::Vertical)
                $E.Graphics.FillRectangle($Fade, 0, ($H - $FH), $W, $FH)
                $Fade.Dispose()
            }
            # The name, top left (where the pictures are sky or fog), 30% of the banner's height
            $T = $script:TitleImage
            if ($T) {
                $TH = [int]($H * 0.3)
                $TW = [int]($T.Width * $TH / $T.Height)
                $E.Graphics.DrawImage($T, [int]($H * 0.08), [int]($H * 0.05), $TW, $TH)
            }
            # With more than one picture: dots showing how many and which, and arrows while the mouse is over the banner
            $N = $script:BannerImages.Count
            if ($N -gt 1) {
                $G = $E.Graphics
                $G.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::AntiAlias
                $Parts = Get-BannerParts $W $H $N
                $Shade = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(120, 0, 0, 0))
                $On = New-Object Drawing.SolidBrush($Ink)
                $Off = New-Object Drawing.SolidBrush([Drawing.Color]::FromArgb(110, $Ink))
                for ($I = 0; $I -lt $N; $I++) {
                    $R = $Parts.Dots[$I]
                    $G.FillEllipse($Shade, ($R.X - 2), ($R.Y - 2), ($R.Width + 4), ($R.Height + 4))
                    $G.FillEllipse($(if ($I -eq $script:BannerIndex % $N) { $On } else { $Off }), $R)
                }
                if ($script:BannerHover) {
                    $Pen = New-Object Drawing.Pen($Ink, 3)
                    foreach ($Side in "Prev", "Next") {
                        $R = $Parts[$Side]
                        $G.FillEllipse($Shade, $R)
                        $CX = $R.X + $R.Width / 2
                        $CY = $R.Y + $R.Height / 2
                        $D = if ($Side -eq "Prev") { 3 } else { -3 }   # the chevron's point, toward its side
                        $G.DrawLines($Pen, [Drawing.PointF[]]@(
                            (New-Object Drawing.PointF(($CX + $D + 0.0), ($CY - 8.0))),
                            (New-Object Drawing.PointF(($CX - $D - 0.0), $CY)),
                            (New-Object Drawing.PointF(($CX + $D + 0.0), ($CY + 8.0)))))
                    }
                    $Pen.Dispose()
                }
                $Shade.Dispose(); $On.Dispose(); $Off.Dispose()
            }
            return
        }
        $Flags = [Windows.Forms.TextFormatFlags]"HorizontalCenter, VerticalCenter"
        $Big = New-Object Drawing.Font("Georgia", 44, [Drawing.FontStyle]::Bold)
        [Windows.Forms.TextRenderer]::DrawText($E.Graphics, "VEILMOOR", $Big, $Banner.ClientRectangle, $Gold, $Flags)
        $Big.Dispose()
    })
    # Clicking a dot or an arrow picks the picture and starts its 10 seconds over
    $script:BannerHover = $false
    $Banner.add_MouseEnter({ $script:BannerHover = $true; $Banner.Invalidate() })
    $Banner.add_MouseLeave({ $script:BannerHover = $false; $Banner.Invalidate() })
    $Banner.add_MouseMove({
        param($S, $E)
        try {
            $Banner.Cursor = if ($null -ne (Get-BannerHit $E.Location)) { [Windows.Forms.Cursors]::Hand }
                             else { [Windows.Forms.Cursors]::Default }
        }
        catch { }
    })
    $Banner.add_MouseClick({
        param($S, $E)
        try {
            $Hit = Get-BannerHit $E.Location
            if ($null -eq $Hit) { return }
            $N = $script:BannerImages.Count
            $I = if ($Hit -is [int]) { $Hit }
                 elseif ($Hit -eq "prev") { ($script:BannerIndex + $N - 1) % $N }
                 else { ($script:BannerIndex + 1) % $N }
            if ($I -ne $script:BannerIndex) { Set-BannerIndex $I }
            $BannerTimer.Stop()
            $BannerTimer.Start()
        }
        catch { }
    })
    $Form.Controls.Add($Banner)
    $Form.add_Resize({
        try {
            $Banner.Height = [int]($Form.ClientSize.Height * 0.22)
            $Banner.Invalidate()
            Set-Columns
        }
        catch { }
    })
    Set-Columns

    $BannerTimer = New-Object Windows.Forms.Timer
    $BannerTimer.Interval = 10000
    $BannerTimer.add_Tick({
        try {
            if ($script:BannerImages.Count -gt 1) {
                Set-BannerIndex (($script:BannerIndex + 1) % $script:BannerImages.Count)
            }
        }
        catch { }
    })
    # Repaints the banner about 30 times a second while a fade is under way
    $FadeTimer = New-Object Windows.Forms.Timer
    $FadeTimer.Interval = 33
    $FadeTimer.add_Tick({
        try {
            if (-not $script:FadeClock -or $script:FadeClock.ElapsedMilliseconds -ge 1000) {
                $FadeTimer.Stop()
                $script:BannerFrom = -1
            }
            $Banner.Invalidate()
        }
        catch { $FadeTimer.Stop() }
    })

    $Timer = New-Object Windows.Forms.Timer
    $Timer.Interval = 250
    # Event handlers catch their own errors: one escaping into WinForms shows its crash dialog
    $Timer.add_Tick({ try { Update-Timers } catch { $Status.Text = $_.Exception.Message } })

    $Realm.add_SelectedIndexChanged({
        $script:Branch = if ($Realm.SelectedIndex -eq 1) { "test" } else { "main" }
        try {
            Start-Update
            Start-ServerCheck
        }
        catch { Stop-Update "Couldn't update: $($_.Exception.Message)" }
    })
    $Play.add_Click({
        if ($PlayMode -eq "retry") {
            try { Start-Update } catch { Stop-Update "Couldn't update: $($_.Exception.Message)" }
            return
        }
        try {
            Set-Realm $Branch
            if (Start-Wow) { $Form.Close() }
            else { $Status.Text = "Wow.exe isn't next to the launcher. Put it in your WoW folder." }
        }
        catch { $Status.Text = "Couldn't start WoW: $($_.Exception.Message)" }
    })
    $Form.add_Shown({
        $Timer.Start()
        $BannerTimer.Start()
        try {
            Start-Update
            Show-Banner
            Read-Notes
            Start-ServerCheck
        }
        catch { Stop-Update "Couldn't update: $($_.Exception.Message)" }
        Set-ConsoleShown $false
    })
}
catch {
    Write-Warning "Couldn't open the launcher window ($($_.Exception.Message)). Carrying on here."
    Invoke-Console
}

[void]$Form.ShowDialog()
$Timer.Stop()
if ($script:Download) { $script:Download.Web.CancelAsync() }
Remove-Item -Recurse -Force $TmpRoot -ErrorAction SilentlyContinue
if ($Rerun) {
    & $PSCommandPath -Branch $Branch -NoSelfUpdate -Hidden
}
exit
