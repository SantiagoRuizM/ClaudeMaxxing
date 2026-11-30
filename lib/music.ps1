# Musica por foco: each Ambiente, and optionally each Claude Code session (agent), gets a folder of music (one of
# the Music folder's, or any folder the user picks); when a session window takes the focus, its
# music plays (the session's own, else its Ambiente's: the environment whose folder holds the session's). Focusing
# anything else leaves the music as it is. One player, the Windows Media Player engine (WMPlayer.OCX) inside the
# tray: no window, so it never steals the focus, and two songs never sound at once. A standalone wmplayer.exe (an
# Ambiente turned on with music, or one opened by hand) is other music: it is closed while this one plays.
# The volume has two levels: 1 the session focused (or none), 2 the session focused while it thinks; it drops while a
# session's voice reads its summary. It pauses during a call (Maxx Whisper open, or a meeting app on the microphone)
# and while Windows is locked; a pause from the user holds across focus changes until Seguir.
# Each folder keeps one shuffled list and where it was (song and second), shared by everything that plays it, also
# across tray restarts (music-lists.json).
# Settings per PC in ~/.claude/usage-tray/music.json: { enabled, envs: { <env id>: <folder> }, agents: { <key>: <folder> },
# volumes: [<1>, <2>] }, a folder relative to the Music folder or a full path elsewhere ("" = none for an
# environment; an agent without one follows its Ambiente).
# Needs lib\common.ps1, lib\theme.ps1 ([ClaudeTray.Native]), lib\harness.ps1, lib\hub.ps1 (Get-HubSessionKey),
# lib\whisper.ps1 (calls) and lib\traysessions.ps1 (whether a session thinks or talks). Keep this file ASCII.

$MusicFile = Join-Path $TrayHome 'music.json'
$MusicListsFile = Join-Path $TrayHome 'music-lists.json'
$MusicExtensions = '(?i)\.(mp3|m4a|wma|flac|wav|ogg|aac)$'
$MusicDefaultVolumes = @(30, 55)
# Share of the volume left while a session's voice talks.
$MusicDuck = 0.3
# Source: the key of the session whose music sounds (its icon carries the note). LastAgent: the last session window
# focused, also while the feature is off. Kick: resolve the music again on the next tick (a setting changed, or it
# was turned on). Hold: why it is paused by itself ('lock', 'call' or ''). Checked: lists read from disk whose
# folder was compared with its songs today.
$script:Music = @{ Player = $null; Settings = $null; Choice = ''; Hwnd = [long]0; Error = ''; Lists = $null; Seek = 0.0; Source = ''
    Session = $null; LastAgent = [long]0; Kick = $false; UserPaused = $false; Hold = ''; Call = $false; Ticks = 0 }

function Get-MusicRoot { [Environment]::GetFolderPath('MyMusic') }

function ConvertTo-MusicMap($Object) {
    $map = @{}
    if ($Object) { foreach ($p in $Object.PSObject.Properties) { $map[$p.Name] = [string]$p.Value } }
    $map
}

function Get-MusicSettings($Saved = (Read-JsonFile $MusicFile)) {
    $volumes = @($Saved.volumes | Where-Object { $_ -is [ValueType] -and $_ -ge 0 -and $_ -le 100 } | ForEach-Object { [int]$_ })
    @{ enabled = [bool]($Saved -and $Saved.enabled); envs = (ConvertTo-MusicMap $Saved.envs); agents = (ConvertTo-MusicMap $Saved.agents)
        # An older file with three levels keeps its first two.
        volumes = $(if ($volumes.Count -ge 2) { @($volumes[0], $volumes[1]) } else { @($MusicDefaultVolumes) }) }
}

# 2 while the focused session thinks, else 1 (also with no session focused).
function Get-MusicLevel([bool]$Focused, [bool]$Busy) { if ($Focused -and $Busy) { 2 } else { 1 } }

# The volume to set: the level's, lowered while a session's voice talks.
function Get-MusicVolume($Volumes, [int]$Level, [bool]$Speaking) {
    $volume = [int]$Volumes[$Level - 1]
    if ($Speaking) { [int][Math]::Round($volume * $MusicDuck) } else { $volume }
}

function Test-MusicSessionBusy($Session) {
    $busy = Test-SessionTitleBusy (Get-SessionWindowTitle ([long]$Session.hwnd))
    if ($busy) { try { if (Test-SessionTurnEnded (Get-HubSessionKey $Session.sessionId)) { $busy = $false } } catch { } }
    $busy
}

function Save-MusicSettings($Settings) {
    Write-JsonFile $MusicFile $Settings
    $script:Music.Settings = $Settings
    # The change sounds at once: the focused (or last focused) agent's music is resolved again.
    $script:Music.Kick = $true
}

# What the arrows step through: the folders right under the Music folder. Any other one comes from the folder button.
function Get-MusicChoices([string]$Root = (Get-MusicRoot)) {
    , @(Get-ChildItem -LiteralPath $Root -Directory -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.Name })
}

# A picked folder as it is saved: relative when it is inside the Music folder, else its full path.
function ConvertTo-MusicChoice([string]$Path, [string]$Root = (Get-MusicRoot)) {
    $Path = $Path.TrimEnd('\')
    $prefix = $Root.TrimEnd('\') + '\'
    if ($Path.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase)) { $Path.Substring($prefix.Length) } else { $Path }
}

function Get-MusicFolder([string]$Choice, [string]$Root = (Get-MusicRoot)) {
    if ([IO.Path]::IsPathRooted($Choice)) { $Choice } else { Join-Path $Root $Choice }
}

# "4.Lofi\Beats" as "Lofi > Beats", a folder elsewhere as its last two names; nothing as a dash.
function Format-MusicChoice([string]$Choice) {
    if (-not $Choice) { return Tx '\u2014' }
    $parts = @($Choice.TrimEnd('\') -split '\\' | Where-Object { $_ })
    if ([IO.Path]::IsPathRooted($Choice)) { $parts = @($parts | Select-Object -Last 2) }
    (@($parts | ForEach-Object { $_ -replace '^\d+\.\s*', '' }) -join (Tx ' \u203a '))
}

function Get-MusicTracks([string]$Folder) {
    , @(Get-ChildItem -LiteralPath $Folder -File -Recurse -ErrorAction SilentlyContinue | Where-Object { $_.Name -match $MusicExtensions } | ForEach-Object { $_.FullName })
}

# The environment a session belongs to: the one whose folder (or Claude Code folder) holds the session's, the
# deepest when several do.
function Find-MusicEnv($Envs, [string]$Dir) {
    $best = $null
    $len = -1
    $dir = $Dir.TrimEnd('\')
    foreach ($e in @($Envs)) {
        foreach ($f in @($e.Folders)) {
            $f = ([string]$f).TrimEnd('\')
            if ($f -and $f.Length -gt $len -and ($dir -eq $f -or $dir.StartsWith($f + '\', [StringComparison]::OrdinalIgnoreCase))) { $best = $e; $len = $f.Length }
        }
    }
    $best
}

# An environment's music: the one picked here, else its own music folder (env.json "music").
function Get-MusicEnvChoice($Settings, $Env, [string]$Root) {
    if ($Settings.envs.ContainsKey($Env.Id)) { return [string]$Settings.envs[$Env.Id] }
    if ($Env.Music) { ConvertTo-MusicChoice $Env.Music $Root } else { '' }
}

# A session's music: its own, else its Ambiente's; "" when it has none.
function Resolve-MusicChoice($Settings, [string]$Key, [string]$Dir, $Envs, [string]$Root) {
    if ($Key -and $Settings.agents.ContainsKey($Key)) { return [string]$Settings.agents[$Key] }
    $env = Find-MusicEnv $Envs $Dir
    if ($env) { Get-MusicEnvChoice $Settings $env $Root } else { '' }
}

# The folder's shuffled songs starting at the one it was on, so the list goes on from there and wraps around.
function Get-MusicResumeOrder($Tracks, [int]$Index) {
    $Tracks = @($Tracks)
    if ($Index -le 0 -or $Index -ge $Tracks.Count) { return , $Tracks }
    , @($Tracks[$Index..($Tracks.Count - 1)] + $Tracks[0..($Index - 1)])
}

# A saved list against the folder as it is now: its order without the songs that are gone, then the new ones shuffled.
function Merge-MusicTracks($Saved, $Current) {
    $now = @{}
    foreach ($t in @($Current)) { $now[$t] = $true }
    $kept = @(@($Saved) | Where-Object { $now.ContainsKey($_) })
    $known = @{}
    foreach ($t in $kept) { $known[$t] = $true }
    $new = @(@($Current) | Where-Object { -not $known.ContainsKey($_) })
    , [string[]]@($kept + @(if ($new.Count) { $new | Get-Random -Count $new.Count }))
}

# The lists of every folder played, read once from music-lists.json: { <folder>: { tracks, track, position } }.
function Get-MusicLists {
    $m = $script:Music
    if ($null -ne $m.Lists) { return $m.Lists }
    $m.Lists = @{}
    $saved = Read-JsonFile $MusicListsFile
    if ($saved) {
        foreach ($p in $saved.PSObject.Properties) {
            $tracks = [string[]]@($p.Value.tracks | Where-Object { $_ })
            if (-not $tracks.Count) { continue }
            $m.Lists[$p.Name] = @{ Tracks = $tracks; Index = [Math]::Max(0, [Array]::IndexOf($tracks, [string]$p.Value.track)); Position = [double]$p.Value.position; Checked = $false }
        }
    }
    $m.Lists
}

function Save-MusicLists {
    $lists = $script:Music.Lists
    if ($null -eq $lists) { return }
    $out = [ordered]@{}
    foreach ($k in @($lists.Keys)) {
        $l = $lists[$k]
        $out[$k] = [ordered]@{ tracks = @($l.Tracks); track = $(if ($l.Tracks.Count) { $l.Tracks[[Math]::Min($l.Index, $l.Tracks.Count - 1)] } else { '' }); position = [Math]::Round([double]$l.Position, 1) }
    }
    try { Write-JsonFile $MusicListsFile $out } catch { }
}

# Where the folder sounding was: its song and second, kept per folder, so every Ambiente or agent with that folder
# shares one list and comes back to the same spot.
function Save-MusicSpot {
    $m = $script:Music
    $list = if ($m.Choice -and $m.Lists) { $m.Lists[$m.Choice] } else { $null }
    if (-not $m.Player -or -not $list) { return }
    try {
        $i = [Array]::IndexOf($list.Tracks, [string]$m.Player.currentMedia.sourceURL)
        if ($i -ge 0) { $list.Index = $i; $list.Position = [double]$m.Player.controls.currentPosition }
    } catch { }
}

# Play unless the user paused it, or a call or the lock screen holds it.
function Test-MusicShouldPlay { -not $script:Music.UserPaused -and -not $script:Music.Hold }

# Playing, buffering, transitioning, waiting or reconnecting: already on its way.
function Update-MusicPlayState {
    $p = $script:Music.Player
    if (-not $p) { return }
    $state = $p.playState
    if (Test-MusicShouldPlay) { if (@(3, 6, 7, 9, 11) -notcontains $state) { $p.controls.play() } }
    elseif ($state -eq 3) { $p.controls.pause() }
}

function Start-MusicChoice([string]$Choice, [string]$Root = (Get-MusicRoot)) {
    $m = $script:Music
    Save-MusicSpot
    $lists = Get-MusicLists
    $list = $lists[$Choice]
    if (-not $list -or -not $list.Checked) {
        $tracks = Get-MusicTracks (Get-MusicFolder $Choice $Root)
        if (-not $tracks.Count) { $m.Error = (L 'No hay canciones en ') + (Format-MusicChoice $Choice); return }
        if ($list) {
            # Read from disk: the same order and song, with the folder's changes since then.
            $song = $list.Tracks[[Math]::Min($list.Index, $list.Tracks.Count - 1)]
            $list.Tracks = Merge-MusicTracks $list.Tracks $tracks
            $i = [Array]::IndexOf($list.Tracks, $song)
            if ($i -lt 0) { $list.Index = 0; $list.Position = 0.0 } else { $list.Index = $i }
            $list.Checked = $true
        } else {
            # Shuffled once per folder: coming back keeps the same order.
            $list = @{ Tracks = [string[]]@($tracks | Get-Random -Count $tracks.Count); Index = 0; Position = 0.0; Checked = $true }
            $lists[$Choice] = $list
        }
    }
    Stop-OtherMusicPlayers
    if (-not $m.Player) {
        $m.Player = New-Object -ComObject WMPlayer.OCX
        $m.Player.settings.autoStart = $false
        $m.Player.settings.setMode('loop', $true)
        $m.Player.settings.volume = $m.Settings.volumes[0]
    }
    $playlist = $m.Player.newPlaylist('ClaudeMaxxing', '')
    foreach ($track in (Get-MusicResumeOrder $list.Tracks $list.Index)) { [void]$playlist.appendItem($m.Player.newMedia($track)) }
    $m.Player.currentPlaylist = $playlist
    $m.Choice = $Choice
    $m.Error = ''
    # The song only accepts a position once it plays: a tick seeks then. Paused (by the user or a call), it waits.
    $m.Seek = $list.Position
    Update-MusicPlayState
    Save-MusicLists
}

# Another player sounding would be two songs at once (an Ambiente's own music, turned on after this one).
function Stop-OtherMusicPlayers {
    Get-Process -Name 'wmplayer' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
}

function Stop-Music {
    $m = $script:Music
    Save-MusicSpot
    Save-MusicLists
    if ($m.Player) {
        try { $m.Player.controls.stop(); $m.Player.close() } catch { }
        [void][Runtime.InteropServices.Marshal]::ReleaseComObject($m.Player)
        $m.Player = $null
    }
    $m.Choice = ''
    $m.Source = ''
}

# The key of the session whose music sounds, '' when none sounds.
function Get-MusicSourceKey { if ($script:Music.Player -and $script:Music.Choice) { $script:Music.Source } else { '' } }

# One of the two volume levels, 0 to 100 in steps of 5.
function Set-MusicVolumeLevel([int]$Level, [int]$Delta) {
    $s = Get-MusicSettings
    $s.volumes[$Level] = [Math]::Max(0, [Math]::Min(100, $s.volumes[$Level] + 5 * $Delta))
    Save-MusicSettings $s
}

# What sounds: the folder, the song and why it is paused ('user', 'call', 'lock' or '').
function Get-MusicNow {
    $m = $script:Music
    $p = $m.Player
    if (-not $p -or -not $m.Choice) { return $null }
    $song = ''
    try { if ($p.currentMedia) { $song = [string]$p.currentMedia.name } } catch { }
    $why = if ($m.UserPaused) { 'user' } else { [string]$m.Hold }
    @{ Choice = $m.Choice; Song = $song; Paused = [bool]$why; Why = $why; UserPaused = [bool]$m.UserPaused }
}

# The user's pause holds when the focus moves to another agent, until Seguir.
function Switch-MusicPause {
    $m = $script:Music
    if (-not $m.Player) { return }
    $m.UserPaused = -not $m.UserPaused
    Update-MusicPlayState
}

function Skip-MusicSong { if ($script:Music.Player) { $script:Music.Player.controls.next() } }

function Set-MusicEnabled([bool]$On) {
    $s = Get-MusicSettings
    $s.enabled = $On
    $script:Music.UserPaused = $false
    Save-MusicSettings $s
    if (-not $On) { Stop-Music }
}

# envs: "" = no music in that environment. agents: "" = follow its Ambiente (the key goes away); keys of sessions
# no longer open are dropped.
function Set-MusicChoice([ValidateSet('envs', 'agents')][string]$Kind, [string]$Id, [string]$Choice, [string[]]$LiveKeys = @()) {
    $s = Get-MusicSettings
    if ($Kind -eq 'agents') {
        foreach ($k in @($s.agents.Keys)) { if ($LiveKeys -notcontains $k) { $s.agents.Remove($k) } }
        if ($Choice) { $s.agents[$Id] = $Choice } else { $s.agents.Remove($Id) }
    } else { $s.envs[$Id] = $Choice }
    Save-MusicSettings $s
}

# The session (sessions.json record) whose window this is, $null for any other window.
function Find-MusicSession([long]$Hwnd) {
    if (-not $Hwnd) { return $null }
    @(Read-JsonFile $SessionsFile | Where-Object { $_ -and [long]$_.hwnd -eq $Hwnd }) | Select-Object -First 1
}

# Play a session's music unless it already sounds; whoever's music it is carries the note, also a second session
# sharing the folder.
function Invoke-MusicSession($Session) {
    $m = $script:Music
    $root = Get-MusicRoot
    $key = Get-HubSessionKey $Session.sessionId
    $choice = Resolve-MusicChoice $m.Settings $key ([string]$Session.dir) @((Get-HarnessState).Envs) $root
    if ($choice -and $choice -ne $m.Choice) { Start-MusicChoice $choice $root }
    if ($choice -and $choice -eq $m.Choice) { $m.Source = $key }
}

# A call: Maxx Whisper open, or a meeting app (Teams, Zoom, Slack, WhatsApp...: $MeetingApps of lib\whisper.ps1)
# recording from the microphone. A call in a browser tab is not seen.
function Test-MusicCall {
    if (Test-WhisperRunning) { return $true }
    try { Import-WhisperNative; return Test-MusicMeeting ([ClaudeWhisper.AudioCapture]::MicrophoneUsers()) } catch { return $false }
}

# Get-MeetingApps returns its list wrapped (, $found): wrapping it again in @() would count an empty list as one app.
function Test-MusicMeeting([string[]]$MicUsers) { (Get-MeetingApps $MicUsers).Count -gt 0 }

# The tray's 1-second tick.
function Invoke-MusicFocus {
    $m = $script:Music
    if (-not $m.Settings) { $m.Settings = Get-MusicSettings }
    $m.Ticks++
    $fg = [long][ClaudeTray.Native]::GetForegroundWindow()
    if ($fg -ne $m.Hwnd) {
        $m.Hwnd = $fg
        $m.Session = Find-MusicSession $fg
        if ($m.Session) { $m.LastAgent = $fg; $m.Kick = $true }
    }
    if (-not $m.Settings.enabled) { return }
    if ($m.Kick) {
        $m.Kick = $false
        # The agent focused, else (the window focused is this tray's, after a change in it) the last one focused.
        $target = if ($m.Session) { $m.Session } else { Find-MusicSession $m.LastAgent }
        if ($target) { Invoke-MusicSession $target }
    }
    if (-not $m.Player) { return }
    if ($m.Ticks % 3 -eq 0 -and (Test-MusicShouldPlay)) { Stop-OtherMusicPlayers }
    if ($m.Ticks % 5 -eq 1) { $m.Call = Test-MusicCall }
    $m.Hold = if (Get-Process -Name 'LogonUI' -ErrorAction SilentlyContinue) { 'lock' } elseif ($m.Call) { 'call' } else { '' }
    Update-MusicPlayState
    if ($m.Seek -gt 1 -and $m.Player.playState -eq 3) { $m.Player.controls.currentPosition = $m.Seek; $m.Seek = 0 }
    $busy = $m.Session -and (Test-MusicSessionBusy $m.Session)
    $speaking = [bool]@(Get-SpeakingVoiceKeys).Count
    $volume = Get-MusicVolume $m.Settings.volumes (Get-MusicLevel ([bool]$m.Session) $busy) $speaking
    if ($m.Player.settings.volume -ne $volume) { $m.Player.settings.volume = $volume }
    if ($m.Ticks % 30 -eq 0) { Save-MusicSpot; Save-MusicLists }
}
