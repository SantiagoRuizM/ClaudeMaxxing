# Musica (lib\music.ps1) in the ClaudeMaxxing window: the switch, what sounds (pause, next song), the music of each
# Ambiente and, overriding it, of each open session. Needs lib\hub.ps1 and lib\music.ps1.
# Keep this file ASCII.

# What the section draws; the folders are read only while it is open.
function Get-HubMusicView {
    @{ Settings = (Get-MusicSettings); Root = (Get-MusicRoot); Choices = (Get-MusicChoices); Now = (Get-MusicNow); Error = $script:Music.Error }
}

function Switch-HubMusic {
    if ($script:Hub.Preview) { return }
    Set-MusicEnabled (-not (Get-MusicSettings).enabled)
    Update-HubNow
}

function Invoke-HubMusicControl([scriptblock]$Action) {
    if ($script:Hub.Preview) { return }
    try { & $Action } catch { Set-HubMessage $_.Exception.Message -Failed }
    Update-HubNow
}

function Step-HubMusicVolume([int]$Level, [int]$Delta) {
    if ($script:Hub.Preview) { return }
    Set-MusicVolumeLevel $Level $Delta
    Update-HubNow
}

function Get-HubMusicCurrent([string]$Kind, [string]$Id) {
    $c = $script:Hub.Cache
    if ($Kind -eq 'agents') { return [string]$c.Music.Settings.agents[$Id] }
    $env = @($c.Harness.Envs | Where-Object { $_.Id -eq $Id })[0]
    if ($env) { Get-MusicEnvChoice $c.Music.Settings $env $c.Music.Root } else { '' }
}

# One step through "none" (an Ambiente) or "its Ambiente" (a session), the folder picked by hand and the Music folders.
function Step-HubMusic([string]$Kind, [string]$Id, [int]$Delta) {
    if ($script:Hub.Preview) { return }
    $c = $script:Hub.Cache
    $current = Get-HubMusicCurrent $Kind $Id
    $options = @('') + @(if ($current -and @($c.Music.Choices) -notcontains $current) { $current }) + @($c.Music.Choices)
    $i = [Math]::Max(0, [Math]::Min($options.Count - 1, [Array]::IndexOf($options, $current) + $Delta))
    Set-MusicChoice $Kind $Id $options[$i] @($c.CodeSessions | ForEach-Object { $_.Key })
    Update-HubNow
}

# The folder button: any folder with songs, inside the Music folder or not.
function Select-HubMusicFolder([string]$Kind, [string]$Id) {
    if ($script:Hub.Preview) { return }
    $c = $script:Hub.Cache
    $current = Get-HubMusicCurrent $Kind $Id
    $picker = New-Object System.Windows.Forms.FolderBrowserDialog
    $picker.Description = Tx 'Carpeta con la m\u00fasica que sonar\u00e1 (con sus subcarpetas)'
    $picker.SelectedPath = $(if ($current) { Get-MusicFolder $current $c.Music.Root } else { $c.Music.Root })
    try {
        if ($picker.ShowDialog($script:HubDialog) -ne 'OK' -or -not $picker.SelectedPath) { return }
        if (-not (Get-MusicTracks $picker.SelectedPath).Count) { Set-HubMessage ((L 'No hay canciones en ') + (Split-Path -Leaf $picker.SelectedPath)) -Failed; return }
        Set-MusicChoice $Kind $Id (ConvertTo-MusicChoice $picker.SelectedPath $c.Music.Root) @($c.CodeSessions | ForEach-Object { $_.Key })
    } finally { $picker.Dispose() }
    Update-HubNow
}

# A row: the "< folder >" picker and, at its right, the button that picks any folder.
function Draw-HubMusicRow($G, $Map, $Hover, [string]$Id, [System.Drawing.Rectangle]$Row, [string]$Label, [string]$Value, [string]$Kind, [string]$Key, [bool]$Enabled) {
    $P = $script:Palette
    $arg = "{0} '{1}'" -f $Kind, $Key.Replace("'", "''")
    $btn = New-Rect ($Row.Right - (Px 32)) ($Row.Y + (Px 3)) (Px 28) ($Row.Height - (Px 6))
    Draw-HubPicker $G $Map $Hover $Id (New-Rect $Row.X $Row.Y ($Row.Width - (Px 30)) $Row.Height) $Label $Value "Step-HubMusic $arg" $Enabled 150
    if (-not $Enabled) { return }
    $bid = "$Id-folder"
    Fill-Round $G $btn (Px 7) $(if ($Hover -eq $bid) { $P.SurfaceHover } else { $P.Back })
    Draw-Text $G (Tx '\ued25') $script:HubFonts.Icon $(if ($Hover -eq $bid) { $P.Accent } else { $P.Muted }) $btn.X $btn.Y $btn.Width $btn.Height 'Center'
    Add-Hit $Map $bid $btn ([scriptblock]::Create("Select-HubMusicFolder $arg")) (Tx 'Elegir carpeta\u2026')
}

function Draw-HubMusicSection($G, $Map, $Hover, [int]$X0, [int]$Inner) {
    $P = $script:Palette
    $F = $script:Fonts
    $c = $script:Hub.Cache
    $v = $c.Music
    if (-not $v) { return }
    $on = [bool]$v.Settings.enabled

    $card = New-Rect $X0 (Px 72) $Inner (Px 132)
    Draw-HubCard $G $card
    $row = New-Rect ($card.X + (Px 6)) ($card.Y + (Px 6)) ($card.Width - (Px 12)) (Px 42)
    Draw-HubToggleRow $G $Map $Hover 'music-on' $row (Tx 'M\u00fasica por foco') (Tx 'Al enfocar un agente suena su m\u00fasica en Windows Media Player, una sola a la vez') $on { Switch-HubMusic }
    $ly = $card.Y + (Px 54)
    $now = $v.Now
    $bx = $card.Right - (Px 16)
    if ($now) {
        foreach ($b in @(@{ Id = 'music-next'; Label = (Tx 'Siguiente'); Action = { Invoke-HubMusicControl { Skip-MusicSong } } },
                @{ Id = 'music-pause'; Label = $(if ($now.UserPaused) { 'Seguir' } else { 'Pausar' }); Action = { Invoke-HubMusicControl { Switch-MusicPause } } })) {
            $bw = Get-PillWidth $b.Label
            $bx -= $bw
            Draw-PillButton $G $Map $Hover $b.Id (New-Rect $bx $ly $bw (Px 26)) $b.Label $b.Action
            $bx -= (Px 8)
        }
        $text = Format-HubMusicNow $now -Song
        $color = $(if ($now.Paused) { $P.Muted } else { $P.Text })
    } elseif ($v.Error) { $text = $v.Error; $color = $P.Warn }
    elseif ($on) { $text = Tx 'Enfoca la ventana de un agente que tenga m\u00fasica para que suene.'; $color = $P.Muted }
    else { $text = Tx 'Apagada: enci\u00e9ndela para que cada agente o ambiente suene con su m\u00fasica.'; $color = $P.Muted }
    Draw-Text $G $text $F.Small $color ($card.X + (Px 16)) $ly ($bx - $card.X - (Px 24)) (Px 26)
    # The two volumes: the agent focused, and focused while it thinks.
    $segW = [int](($card.Width - (Px 12)) / 2)
    $labels = @('Enfocado', 'Enfocado y pensando')
    for ($k = 0; $k -lt 2; $k++) {
        $r = New-Rect ($card.X + (Px 6) + $k * $segW) ($card.Y + (Px 92)) $segW (Px 32)
        Draw-HubPicker $G $Map $Hover "music-vol-$k" $r $labels[$k] ('{0} %' -f $v.Settings.volumes[$k]) "Step-HubMusicVolume $k" $true 92
    }

    $y = $card.Bottom + (Px 18)
    $gap = Px 16
    $colW = [int](($Inner - $gap) / 2)
    $rx = $X0 + $colW + $gap
    $rowH = Px 34
    Draw-HubCaption $G 'POR AMBIENTE' $X0 $y $colW ''
    Draw-HubCaption $G 'POR AGENTE' $rx $y $colW (Tx '\u21b3 = la de su ambiente')
    $y += Px 24

    $envs = @(if ($c.Harness) { $c.Harness.Envs })
    $left = New-Rect $X0 $y $colW ([Math]::Max(1, $envs.Count) * $rowH + (Px 12))
    Draw-HubCard $G $left
    if (-not $envs.Count) {
        Draw-Wrapped $G (Tx 'A\u00fan no tienes ambientes: cr\u00e9alos en Ambientes y aqu\u00ed les das m\u00fasica.') $F.Small $P.Muted ($left.X + (Px 14)) ($left.Y + (Px 8)) ($left.Width - (Px 28)) (Px 30)
    }
    for ($i = 0; $i -lt $envs.Count; $i++) {
        $e = $envs[$i]
        $r = New-Rect ($left.X + (Px 4)) ($left.Y + (Px 6) + $i * $rowH) ($left.Width - (Px 8)) ($rowH - (Px 2))
        Draw-HubMusicRow $G $Map $Hover "music-env-$i" $r $e.Name (Format-MusicChoice (Get-MusicEnvChoice $v.Settings $e $v.Root)) 'envs' $e.Id $true
    }

    $sessions = @($c.CodeSessions | Where-Object { $_.Live })
    $right = New-Rect $rx $y $colW ([Math]::Max(1, $sessions.Count) * $rowH + (Px 12))
    Draw-HubCard $G $right
    if (-not $sessions.Count) {
        Draw-Wrapped $G (Tx 'No hay sesiones abiertas: abre una desde el men\u00fa del Explorador.') $F.Small $P.Muted ($right.X + (Px 14)) ($right.Y + (Px 8)) ($right.Width - (Px 28)) (Px 30)
    }
    for ($i = 0; $i -lt $sessions.Count; $i++) {
        $s = $sessions[$i]
        $env = Find-MusicEnv $envs $s.Dir
        $where = if ($env) { $env.Name } elseif ($s.Dir) { Split-Path -Leaf ([string]$s.Dir).TrimEnd('\') } else { '' }
        $label = [string]$s.Name + $(if ($where) { (Tx ' \u00b7 ') + $where } else { '' })
        $own = if ($s.Key) { [string]$v.Settings.agents[$s.Key] } else { '' }
        # What would really sound: its own, its Ambiente's (with the arrow), or nothing.
        $inherited = if ($env) { Get-MusicEnvChoice $v.Settings $env $v.Root } else { '' }
        $value = if ($own) { Format-MusicChoice $own } elseif ($inherited) { (Tx '\u21b3 ') + (Format-MusicChoice $inherited) } else { Tx 'Sin m\u00fasica' }
        $r = New-Rect ($right.X + (Px 4)) ($right.Y + (Px 6) + $i * $rowH) ($right.Width - (Px 8)) ($rowH - (Px 2))
        Draw-HubMusicRow $G $Map $Hover "music-agent-$i" $r $label $value 'agents' ([string]$s.Key) ([bool]$s.Key)
    }
    Draw-Wrapped $G (Tx 'Solo cuentan las sesiones abiertas desde el men\u00fa del Explorador.') $F.Small $P.Faint ($right.X + (Px 4)) ($right.Bottom + (Px 8)) ($right.Width - (Px 8)) (Px 36)
}

# "Sonando: Brain", "En pausa: Brain" or "En pausa por una llamada: Brain", with the song if asked.
function Format-HubMusicNow($Now, [switch]$Song) {
    $prefix = switch ($Now.Why) { 'call' { 'En pausa por una llamada: ' } 'lock' { 'En pausa: ' } 'user' { 'En pausa: ' } default { 'Sonando: ' } }
    (L $prefix) + (Format-MusicChoice $Now.Choice) + $(if ($Song -and $Now.Song) { (Tx ' \u00b7 ') + $Now.Song } else { '' })
}

# The phone's Musica (lib\mobile.ps1): the switch, what sounds, pause and next; the choices are made on the PC.
function Get-MobileMusicItems {
    MSwitch 'music-on' (Tx 'M\u00fasica por foco') (Tx 'Al enfocar un agente suena su m\u00fasica') ([bool](Get-MusicSettings).enabled) { Switch-HubMusic }
    $now = Get-MusicNow
    if ($now) {
        MText (Format-HubMusicNow $now -Song)
        MButton 'music-pause' (L $(if ($now.UserPaused) { 'Seguir' } else { 'Pausar' })) { Invoke-HubMusicControl { Switch-MusicPause } }
        MButton 'music-next' (L 'Siguiente') { Invoke-HubMusicControl { Skip-MusicSong } }
    }
    MOpenOnPc 'music'
}
