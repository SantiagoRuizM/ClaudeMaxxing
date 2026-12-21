# ClaudeTray: notification-area icon with Claude plan usage (5-hour session and weekly limits).
# Data comes from usage.json, which the Claude Code statusline writes on every response.
# Launch: powershell -NoProfile -ExecutionPolicy Bypass -STA -File tray.ps1
# -RenderTo / -RenderDialogTo <png> draw the popup / schedule dialog to an image and exit (layout check);
# -DialogTab plan renders the dialog's week tab; -UsagePath / -ExtrasPath read other snapshot files; -Theme light|dark overrides the Windows app theme.
# -RenderBridgeTo / -RenderApprovalTo <png> draw the Otros PCs window / the incoming-connection dialog with sample data.
# -RenderHubTo <png> draws the ClaudeMaxxing window with sample data; -HubSection picks the section (home, plan, plan-running, plan-error, plan-empty, envs, envs-busy, envs-error, envs-none, envs-empty, self, usage, stats, code, skills, pcs, whisper, mobile (Celular), voice, music (Musica), business (Empresa), home-business (Inicio in the business edition); stats-hours, stats-projects, stats-models open the other Estadisticas tabs; code-help, Claude Code with the Peek guide; code-ship, Claude Code scrolled down to Claude Ship; skills-mcp, Skills y MCP on its MCP tab; anthropic, Extras de Anthropic; envs-lists, Ambientes on its Skills y MCP tab; <section>-full, that section in full screen on a 1920x1080 screen).
# -RenderEggsTo <folder> writes, for each symbol, <id>\<color>.png (the terminal tab icons; install.ps1) and
# statusline.json, the symbol on as 8-bit text for the Claude Code statusline.
# -RenderSnipTo <png> draws Win+Alt+C and its boxes with a sample screen (lib\snipcapture.ps1; see the block below).
# -RenderLogoTo <folder> writes the ClaudeMaxxing jellyfish (logo.png) as 16/32/48/128 px PNGs (the Chrome extension's icons; install.ps1).
param([string]$RenderTo, [string]$UsagePath, [string]$RenderDialogTo, [string]$Theme, [string]$ExtrasPath, [string]$PreviewCloud, [string]$DialogTab,
    [string]$RenderBridgeTo, [string]$RenderApprovalTo, [string]$RenderHubTo, [string]$HubSection = 'home', [string]$RenderLogoTo,
    [string]$RenderEggsTo, [string]$RenderSnipTo)

$TrayRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $TrayRoot 'lib\common.ps1')
. (Join-Path $TrayRoot 'lib\usage.ps1')
. (Join-Path $TrayRoot 'lib\schedule.ps1')
. (Join-Path $TrayRoot 'lib\usageapi.ps1')
. (Join-Path $TrayRoot 'lib\bridge.ps1')
. (Join-Path $TrayRoot 'lib\bridgenet.ps1')
. (Join-Path $TrayRoot 'lib\whisper.ps1')
. (Join-Path $TrayRoot 'lib\autoplan.ps1')
. (Join-Path $TrayRoot 'lib\sessions.ps1')
. (Join-Path $TrayRoot 'lib\symbols.ps1')
. (Join-Path $TrayRoot 'lib\freellm.ps1')
. (Join-Path $TrayRoot 'lib\harness.ps1')
. (Join-Path $TrayRoot 'lib\music.ps1')
. (Join-Path $TrayRoot 'lib\voiceengine.ps1')
. (Join-Path $TrayRoot 'lib\maxx.ps1')
. (Join-Path $TrayRoot 'lib\forecast.ps1')
. (Join-Path $TrayRoot 'lib\business.ps1')
. (Join-Path $TrayRoot 'lib\update.ps1')
# Started by install.ps1 from a Claude Code shell, the tray would pass that shell's settings (no colors, no git
# prompts) to everything it starts, including remote sessions on this PC.
if ($env:CLAUDECODE) {
    foreach ($name in 'NO_COLOR', 'GIT_EDITOR', 'GIT_TERMINAL_PROMPT', 'GIT_ASKPASS') { Remove-Item "env:$name" -ErrorAction SilentlyContinue }
}
Clear-ClaudeSessionEnv
if ($UsagePath) { $UsageFile = $UsagePath }
if ($ExtrasPath) { $ExtrasFile = $ExtrasPath }

$Rendering = [bool]($RenderTo -or $RenderDialogTo -or $RenderBridgeTo -or $RenderApprovalTo -or $RenderHubTo -or $RenderLogoTo -or $RenderEggsTo -or $RenderSnipTo)
if (-not $Rendering) {
    $createdNew = $false
    $script:TrayMutex = New-Object System.Threading.Mutex($true, 'Local\ClaudeTray', [ref]$createdNew)
    if (-not $createdNew) { exit 0 }
}

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
. (Join-Path $TrayRoot 'lib\theme.ps1')
. (Join-Path $TrayRoot 'lib\dialog.ps1')
. (Join-Path $TrayRoot 'lib\bridgeui.ps1')
. (Join-Path $TrayRoot 'lib\whisperui.ps1')
. (Join-Path $TrayRoot 'lib\hub.ps1')
. (Join-Path $TrayRoot 'lib\hubstats.ps1')
. (Join-Path $TrayRoot 'lib\hubauto.ps1')
. (Join-Path $TrayRoot 'lib\judge.ps1')
. (Join-Path $TrayRoot 'lib\hubplan.ps1')
. (Join-Path $TrayRoot 'lib\debate.ps1')
. (Join-Path $TrayRoot 'lib\debateui.ps1')
. (Join-Path $TrayRoot 'lib\hubskills.ps1')
. (Join-Path $TrayRoot 'lib\anthropic.ps1')
. (Join-Path $TrayRoot 'lib\hubanthropic.ps1')
. (Join-Path $TrayRoot 'lib\catalog.ps1')
. (Join-Path $TrayRoot 'lib\whip.ps1')
. (Join-Path $TrayRoot 'lib\hubbusiness.ps1')
. (Join-Path $TrayRoot 'lib\traysessions.ps1')
. (Join-Path $TrayRoot 'lib\snip.ps1')
. (Join-Path $TrayRoot 'lib\snipcapture.ps1')
. (Join-Path $TrayRoot 'lib\sniprecord.ps1')
. (Join-Path $TrayRoot 'lib\mobile.ps1')
. (Join-Path $TrayRoot 'lib\mobilescreen.ps1')
. (Join-Path $TrayRoot 'lib\mobiledictate.ps1')
. (Join-Path $TrayRoot 'lib\hubmobile.ps1')
. (Join-Path $TrayRoot 'lib\hubmusic.ps1')
[System.Windows.Forms.Application]::EnableVisualStyles()
# Own taskbar identity before any window exists; otherwise the windows group under powershell.exe and show its icon.
[void][ClaudeTray.Native]::SetCurrentProcessExplicitAppUserModelID('ClaudeMaxxing.Tray')
# The sign-in task can run before Explorer has a taskbar to put the icons on, in their order.
if (-not $Rendering) {
    $taskbarWait = [Diagnostics.Stopwatch]::StartNew()
    while ([ClaudeTray.Native]::FindWindow('Shell_TrayWnd', [IntPtr]::Zero) -eq [IntPtr]::Zero -and $taskbarWait.Elapsed.TotalSeconds -lt 60) { Start-Sleep -Milliseconds 250 }
}

if (-not (Test-Path -LiteralPath $TrayHome)) { New-Item -ItemType Directory -Force -Path $TrayHome | Out-Null }
if (-not $Rendering) { [System.IO.File]::WriteAllText($TrayPidFile, [string]$PID) }

$lightTheme = if ($Theme) { $Theme -eq 'light' } else { Test-AppsLightTheme }
$script:Palette = Get-ClaudePalette $lightTheme
$P = $script:Palette
$F = $script:Fonts

# ---------------------------------------------------------------- state

$script:View = $null
# Personal or business edition and the company policy (lib\business.ps1); Otros PCs and Whisper follow it from start.
$script:Business = Get-BusinessState
# Maxx Whip: a policy that turns it off also turns off a switch left on (its plugin only reads whip.json).
if (-not $Rendering) { try { [void](Sync-WhipPolicy (Test-ModuleAllowed $script:Business 'whip')) } catch { } }
$script:Extras = [pscustomobject]@{ ExtraUsage = $null; LimitReset = $null }
$script:Plan = Get-PlanName $CredsFile
$script:FooterRight = ''
$script:PendingTasks = @()
$script:LastHidden = [datetime]::MinValue
$script:Refresh = $null
$script:RefreshError = ''
$script:RefreshErrorAt = [datetime]::MinValue
$script:LastRefreshAt = [datetime]::MinValue

function Update-UsageState {
    $script:Plan = Get-PlanName $CredsFile
    $script:View = Get-UsageView (Read-JsonFile $UsageFile) (Get-Date)
    $script:Extras = Get-ExtrasView (Read-JsonFile $ExtrasFile) (Get-Date)
    Set-PopupSize
    $tip = Format-TrayTooltip $script:View $script:Plan
    # Until Windows has placed the tray's icons they keep their first tooltip (lib\traysessions.ps1).
    if ($Rendering -or (Test-TrayIconsPlaced)) {
        $script:Notify.Text = $tip
        # Not the same text as the jellyfish icon: the bars say only the two windows.
        foreach ($bar in @($script:UsageBars)) { if ($bar) { $bar.Text = $tip -replace '^[^-]*- ', '' } }
    }
    if ($script:UsageBars -and -not $Rendering) { Update-UsageOverlay }
    Update-Footer
    if (-not $Rendering) { Invoke-UsageAlerts }
}

# A balloon when the 5-hour or weekly window crosses 80 % or 95 %, once per threshold and window; the keys
# warned of are kept in alerts.json so a restarted tray does not warn again.
$script:AlertsFile = Join-Path $TrayHome 'alerts.json'
function Invoke-UsageAlerts {
    $saved = Read-JsonFile $script:AlertsFile
    $sent = @(if ($saved -and $saved.sent) { $saved.sent })
    $alerts = @(Get-UsageAlerts $script:View $sent)
    if (-not $alerts.Count) { return }
    $script:Notify.ShowBalloonTip(10000, (Tx 'Claude: te est\u00e1s acercando al l\u00edmite'), (Format-UsageAlert $alerts (Get-Date)),
        [System.Windows.Forms.ToolTipIcon]::Warning)
    $keep = @($sent + @($alerts | ForEach-Object { $_.Keys }) | Select-Object -Unique | Select-Object -Last 40)
    try { Write-JsonFile $script:AlertsFile ([ordered]@{ sent = $keep }) } catch { }
}

# Querying Task Scheduler takes ~0.7 s, so the task list is cached and refreshed only
# at startup, after the schedule dialog closes, and every few minutes.
function Update-ScheduleState {
    $script:PendingTasks = @(Get-SessionTasks)
    Update-Footer
}

function Update-Footer {
    $rows = @(Get-ScheduleRows $script:PendingTasks (Read-JsonFile $CloudFile) (Read-JsonFile $HistoryFile) (Get-Date) 1)
    $script:FooterRight = ''
    if ($rows.Count -eq 0) { return }
    $row = $rows[0]
    if ($row.State -in 'pending', 'requested', 'creating', 'cloud-ok') {
        $script:FooterRight = (Tx 'Pr\u00f3xima: ') + (Format-DialogDateTime $row.At (Get-Date))
    } else {
        $status = switch ($row.State) { 'ok' { 'ok' } 'failed' { (Tx 'fall\u00f3') } default { 'en la nube' } }
        $script:FooterRight = (Tx '\u00daltima: ') + (Format-DialogDateTime $row.At (Get-Date)) + " $status"
    }
}

# ---------------------------------------------------------------- live refresh

function Start-UsageRefresh {
    if ($script:Refresh -or $Rendering) { return }
    $script:LastRefreshAt = Get-Date
    $script:RefreshError = ''
    $auth = Get-OAuthToken $CredsFile
    if (-not $auth) {
        $script:RefreshError = Tx 'Inicia sesi\u00f3n en Claude Code'
        $script:RefreshErrorAt = Get-Date
    } else {
        try {
            $script:Refresh = Start-UsageRequest $auth.Token
            $script:RefreshTimer.Start()
        } catch {
            $script:RefreshError = Tx 'Sin conexi\u00f3n'
            $script:RefreshErrorAt = Get-Date
        }
    }
    if ($script:Popup.Visible) { $script:Popup.Invalidate() }
}

$script:RefreshTimer = New-Object System.Windows.Forms.Timer
$script:RefreshTimer.Interval = 150
$script:RefreshTimer.Add_Tick({
    if (-not $script:Refresh -or -not $script:Refresh.Task.IsCompleted) { return }
    $script:RefreshTimer.Stop()
    $result = Complete-UsageRequest $script:Refresh
    $script:Refresh = $null
    if ($result.Ok) {
        Write-JsonFile $UsageFile $result.Snapshot
        Write-JsonFile $ExtrasFile $result.Extras
    } else {
        $script:RefreshError = $result.Error
        $script:RefreshErrorAt = Get-Date
    }
    Update-UsageState
    if ($script:Popup.Visible) { $script:Popup.Invalidate() }
})
# ---------------------------------------------------------------- popup

$PopupWidth = 360

# Layout (logical px): header, SESSION and WEEKLY blocks, optional EXTRA USAGE block and
# limit-reset card, then footer and button. Height follows what is shown.
$script:ExtraBlockHeight = 72
$script:ResetCardHeight = 60

function Get-PopupContentBottom {
    $y = 206
    if ($script:View -and $script:View.HasData) {
        if ($script:Extras.ExtraUsage) { $y += $script:ExtraBlockHeight }
        if ($script:Extras.LimitReset) { $y += $script:ResetCardHeight }
    }
    $y
}

function Set-PopupSize {
    if (-not $script:Popup) { return }
    $height = Px ((Get-PopupContentBottom) + 82)
    if ($script:Popup.ClientSize.Height -eq $height) { return }
    $script:Popup.ClientSize = New-Object System.Drawing.Size((Px $PopupWidth), $height)
    if ($script:Popup.Visible) { Move-PopupToCorner }
}

function Move-PopupToCorner {
    $screen = [System.Windows.Forms.Screen]::FromPoint([System.Windows.Forms.Cursor]::Position)
    $at = Get-PopupLocation $screen.WorkingArea $screen.Bounds $script:Popup.Width $script:Popup.Height (Px 12)
    $script:Popup.Location = New-Object System.Drawing.Point($at[0], $at[1])
}
$script:Popup = New-Object System.Windows.Forms.Form
$Popup.FormBorderStyle = 'None'
$Popup.ShowInTaskbar = $false
$Popup.TopMost = $true
$Popup.StartPosition = 'Manual'
$Popup.BackColor = $P.Back
$Popup.ClientSize = New-Object System.Drawing.Size((Px $PopupWidth), (Px 288))
Enable-DoubleBuffer $Popup
$Popup.Tag = New-HitMap
Register-HitMap $Popup
$script:PopupLogo = New-BrandMark $P.Accent (Px 20)
$script:HubButtonMark = New-BrandMark $P.AccentText (Px 22)

function Draw-Window($G, [string]$Label, $Window, [int]$Top, [string]$IdleText) {
    $left = Px 18
    $width = Px ($PopupWidth - 36)
    $pctText = if ($Window.Active) { "$($Window.Percent)%" } else { '0%' }
    $pctColor = if ($Window.Active) { $P.Text } else { $P.Faint }
    Draw-Text $G $Label $F.Caps $P.Muted $left (Px $Top) $width (Px 22)
    Draw-Text $G $pctText $F.Number $pctColor $left (Px ($Top - 3)) $width (Px 28) 'Right'

    $track = New-Rect $left (Px ($Top + 28)) $width (Px 6)
    Fill-Round $G $track (Px 3) $P.Track
    if ($Window.Active -and $Window.Percent -gt 0) {
        $fillWidth = [Math]::Max((Px 6), [int]($width * $Window.Percent / 100))
        Fill-Round $G (New-Rect $left $track.Y $fillWidth $track.Height) (Px 3) $P[(Get-UsageLevel $Window.Percent)]
    }

    $resetText = if ($Window.Active) { Format-ResetText $Window.ResetsAt (Get-Date) } else { $IdleText }
    $resetColor = if ($Window.Active) { $P.Text } else { $P.Muted }
    Draw-Text $G 'Se renueva' $F.Small $P.Muted $left (Px ($Top + 40)) $width (Px 22)
    Draw-Text $G $resetText $F.Body $resetColor $left (Px ($Top + 40)) $width (Px 22) 'Right'
}

$Popup.Add_Paint({
    param($sender, $e)
    $g = $e.Graphics
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $map = $sender.Tag
    $map.Items.Clear()
    $w = $sender.ClientSize.Width
    $h = $sender.ClientSize.Height
    $view = $script:View

    # header: jellyfish + serif title, plan pill and status dot on the right
    if ($script:PopupLogo) { $g.DrawImage($script:PopupLogo, (Px 18), (Px 19)) }
    Draw-Text $g 'Claude' $F.Title $P.Text (Px 46) (Px 13) (Px 160) (Px 32)
    $dotSize = Px 8
    $dotX = $w - (Px 18) - $dotSize
    $dotColor = if ($view -and $view.Fresh) { $P.low } else { $P.Faint }
    $g.FillEllipse((New-Object System.Drawing.SolidBrush($dotColor)), $dotX, (Px 29) - [int]($dotSize / 2), $dotSize, $dotSize)
    $dotTip = if ($view -and $view.Fresh) { 'Datos al d\u00eda: una sesi\u00f3n respondi\u00f3 hace menos de 10 min' } else { 'Sin respuestas de Claude Code en los \u00faltimos 10 min' }
    Add-Hit $map 'fresh' (New-Rect ($dotX - (Px 4)) (Px 21) ($dotSize + (Px 8)) ($dotSize + (Px 8))) $null (Tx $dotTip)
    $nextRight = $dotX - (Px 10)
    if ($script:Plan) {
        $pillW = (Measure-TextWidth $script:Plan $F.Badge) + (Px 18)
        $pill = New-Rect ($nextRight - $pillW) (Px 18) $pillW (Px 22)
        Fill-Round $g $pill (Px 11) $P.AccentTint
        Draw-Text $g $script:Plan $F.Badge $P.Accent $pill.X $pill.Y $pill.Width $pill.Height 'Center'
        $nextRight = $pill.X - (Px 6)
    }
    $refreshBox = New-Rect ($nextRight - (Px 28)) (Px 15) (Px 28) (Px 28)
    $busy = [bool]$script:Refresh
    if ($busy -or $map.Hover -eq 'refresh') { Fill-Round $g $refreshBox (Px 8) $P.SurfaceHover }
    $refreshColor = if ($busy -or $map.Hover -eq 'refresh') { $P.Accent } else { $P.Muted }
    Draw-Text $g (Tx '\u21bb') $F.Refresh $refreshColor $refreshBox.X ($refreshBox.Y - (Px 1)) $refreshBox.Width $refreshBox.Height 'Center'
    Add-Hit $map 'refresh' $refreshBox { Start-UsageRefresh } 'Actualizar el uso ahora'

    if (-not $view -or -not $view.HasData) {
        Draw-Text $g (Tx 'Sin datos de uso todav\u00eda') $F.BodyStrong $P.Text (Px 18) (Px 74) (Px ($PopupWidth - 36)) (Px 24)
        Draw-Text $g (Tx 'Env\u00eda un mensaje en Claude Code o pulsa \u21bb.') $F.Small $P.Muted (Px 18) (Px 98) (Px ($PopupWidth - 36)) (Px 22)
    } else {
        Draw-Window $g (Tx 'SESI\u00d3N (5 H)') $view.Session 62 'Sin empezar'
        Draw-Window $g 'SEMANAL' $view.Weekly 134 'Sin empezar'
        $top = 206
        $extra = $script:Extras.ExtraUsage
        if ($extra) {
            $left = Px 18
            $width = Px ($PopupWidth - 36)
            Draw-Text $g 'USO EXTRA' $F.Caps $P.Muted $left (Px $top) $width (Px 22)
            $pctText = if ($null -ne $extra.Percent) { "$($extra.Percent)%" } else { 'Activado' }
            Draw-Text $g $pctText $F.Number $P.Text $left (Px ($top - 3)) $width (Px 28) 'Right'
            $track = New-Rect $left (Px ($top + 28)) $width (Px 6)
            Fill-Round $g $track (Px 3) $P.Track
            if ($extra.Percent -gt 0) {
                $fillWidth = [Math]::Max((Px 6), [int]($width * $extra.Percent / 100))
                Fill-Round $g (New-Rect $left $track.Y $fillWidth $track.Height) (Px 3) $P.Accent
            }
            if ($extra.AmountText) { Draw-Text $g $extra.AmountText $F.Body $P.Text $left (Px ($top + 40)) $width (Px 22) 'Right' }
            Draw-Text $g (Tx 'Cr\u00e9ditos') $F.Small $P.Muted $left (Px ($top + 40)) $width (Px 22)
            $top += $script:ExtraBlockHeight
        }
        $reset = $script:Extras.LimitReset
        if ($reset) {
            $card = New-Rect (Px 18) (Px $top) (Px ($PopupWidth - 36)) (Px 50)
            Fill-Round $g $card (Px 10) $P.AccentTint
            Draw-Text $g (Tx '\u21ba') $F.Refresh $P.Accent ($card.X + (Px 10)) $card.Y (Px 22) $card.Height 'Center'
            $useW = (Measure-TextWidth 'Reclamar' $F.Button) + (Px 20)
            $useBox = New-Rect ($card.Right - (Px 10) - $useW) ($card.Y + (Px 11)) $useW (Px 28)
            $textW = $useBox.X - $card.X - (Px 46)
            Draw-Text $g $reset.Title $F.BodyStrong $P.Text ($card.X + (Px 38)) ($card.Y + (Px 6)) $textW (Px 20)
            Draw-Text $g $reset.Detail $F.Small $P.Muted ($card.X + (Px 38)) ($card.Y + (Px 25)) $textW (Px 18)
            $useColor = if ($map.Hover -eq 'use-reset') { $P.AccentHover } else { $P.Accent }
            Fill-Round $g $useBox (Px 8) $useColor
            Draw-Text $g 'Reclamar' $F.Button $P.AccentText $useBox.X $useBox.Y $useBox.Width $useBox.Height 'Center'
            Add-Hit $map 'use-reset' $useBox { Start-Process 'https://claude.ai/settings/usage' }
        }
    }

    $bottom = Get-PopupContentBottom
    $pen = New-Object System.Drawing.Pen($P.Border)
    $g.DrawLine($pen, (Px 18), (Px ($bottom - 4)), $w - (Px 18), (Px ($bottom - 4)))
    $ageColor = $P.Muted
    if ($script:Refresh) {
        $age = Tx 'Actualizando\u2026'
    } elseif ($script:RefreshError -and ((Get-Date) - $script:RefreshErrorAt).TotalSeconds -lt 30) {
        $age = $script:RefreshError; $ageColor = $P.Error
    } else {
        $age = if ($view) { Format-Age $view.AgeMinutes } else { 'Sin datos' }
    }
    # The schedule note keeps its width; the age (or an error) gets what is left, so they never overlap.
    $footW = Px ($PopupWidth - 36)
    $rightW = if ($script:FooterRight) { [Math]::Min([int]($footW * 0.6), (Measure-TextWidth $script:FooterRight $F.Small)) } else { 0 }
    Draw-Text $g $age $F.Small $ageColor (Px 18) (Px ($bottom + 2)) ($footW - $rightW - (Px 8)) (Px 24)
    Draw-Text $g $script:FooterRight $F.Small $P.Muted ((Px 18) + $footW - $rightW) (Px ($bottom + 2)) $rightW (Px 24) 'Right'

    $button = New-Rect (Px 18) (Px ($bottom + 32)) (Px ($PopupWidth - 36)) (Px 36)
    $buttonColor = if ($map.Hover -eq 'hub') { $P.AccentHover } else { $P.Accent }
    Fill-Round $g $button (Px 8) $buttonColor
    # The jellyfish and the label centered together as one group.
    $label = 'Entrar a ClaudeMaxxing'
    $mark = $script:HubButtonMark
    $markW = if ($mark) { $mark.Width + (Px 8) } else { 0 }
    $labelW = Measure-TextWidth $label $F.Button
    $startX = $button.X + [int](($button.Width - $markW - $labelW) / 2)
    if ($mark) { $g.DrawImage($mark, $startX, $button.Y + [int](($button.Height - $mark.Height) / 2), $mark.Width, $mark.Height) }
    Draw-Text $g $label $F.Button $P.AccentText ($startX + $markW) $button.Y ($labelW + (Px 4)) $button.Height
    Add-Hit $map 'hub' $button {
        $script:Popup.Hide()
        Show-HubDialog
    }

    $g.DrawRectangle($pen, 0, 0, $w - 1, $h - 1)
    $pen.Dispose()
})

# Esc closes the popup like the other windows.
$Popup.Add_KeyDown({ param($sender, $e) if ($e.KeyCode -eq 'Escape') { $sender.Hide(); $script:LastHidden = Get-Date } })
$Popup.Add_Deactivate({
    $script:Popup.Hide()
    $script:LastHidden = Get-Date
})

$Popup.Add_HandleCreated({ Set-RoundedWindow $script:Popup $script:Palette.Border })

function Show-Popup {
    Update-UsageState
    if (-not $script:View.Fresh -and ((Get-Date) - $script:LastRefreshAt).TotalMinutes -ge 2) { Start-UsageRefresh }
    Move-PopupToCorner
    $script:Popup.Show()
    $script:Popup.Activate()
    $script:Popup.Invalidate()
}

function Switch-Popup {
    if ($script:Popup.Visible) { $script:Popup.Hide(); return }
    # The click that deactivated the popup also lands here; do not reopen it immediately.
    if (((Get-Date) - $script:LastHidden).TotalMilliseconds -lt 400) { return }
    Show-Popup
}

# ---------------------------------------------------------------- tray icon

$script:Notify = New-Object System.Windows.Forms.NotifyIcon
Set-NotifyIconId $Notify $script:TrayIconIds.Claude
$Notify.Icon = Get-TrayIcon
# Its first tooltip names its taskbar place (lib\traysessions.ps1, $TrayIconIds); the usage text replaces it.
$Notify.Text = 'ClaudeMaxxing (Claude)'
$Notify.Visible = -not $Rendering

$menu = New-Object System.Windows.Forms.ContextMenuStrip
# Grouped like the ClaudeMaxxing window: the window, usage, scheduling, the other tools. Names match its sections.
[void]$menu.Items.Add('Entrar a ClaudeMaxxing...', $null, { Show-HubDialog })
# Planear sesion is the automatic agenda's tab now; Maxx Judge (the policy's 'judge') is a link inside it.
[void]$menu.Items.Add((Ux 'Planear sesi\u00f3n...'), $null, { Show-HubDialog 'plan' })
[void]$menu.Items.Add('-')
[void]$menu.Items.Add('Ver uso', $null, { Show-Popup })
[void]$menu.Items.Add('Actualizar uso', $null, { Start-UsageRefresh; Show-Popup })
[void]$menu.Items.Add('Ver uso en claude.ai', $null, { Start-Process 'https://claude.ai/settings/usage' })
[void]$menu.Items.Add('-')
[void]$menu.Items.Add((Ux 'Agendar sesi\u00f3n...'), $null, { Show-ScheduleDialog; Update-ScheduleState })
[void]$menu.Items.Add('Plan semanal...', $null, { Show-ScheduleDialog -Tab 'plan'; Update-ScheduleState })
[void]$menu.Items.Add('-')
# Maxx Whisper: live call copilot in its own process (whisper.ps1).
if (Test-HubModule 'whisper') { [void]$menu.Items.Add('Maxx Whisper...', $null, { Start-WhisperWindow $TrayRoot }) }
# Otros PCs: terminals on paired PCs and the incoming sessions, rebuilt each time the submenu opens.
$script:BridgeMenu = New-Object System.Windows.Forms.ToolStripMenuItem('Otros PCs')
[void]$script:BridgeMenu.DropDownItems.Add('Abrir Otros PCs...', $null, { Show-BridgeDialog })
$script:BridgeMenu.Add_DropDownOpening({ Update-BridgeMenu $script:BridgeMenu })
if (Test-HubModule 'bridge') { [void]$menu.Items.Add($script:BridgeMenu) }
[void]$menu.Items.Add('-')
$script:UpdateMenu = $menu.Items.Add('Buscar actualizaciones...', $null, {
    if ($script:UpdateVersion) { Confirm-AppUpdate } else { Start-UpdateCheck -Manual }
})
[void]$menu.Items.Add('Salir', $null, {
    # Leaving stops the SSH server, which ends what other PCs have open here.
    $open = if ($script:Bridge) { @($script:Bridge.Sessions.Values).Count } else { 0 }
    if ($open -gt 0 -and -not (Confirm-UiAction ((Tx 'Otros PCs tienen {0} sesi\u00f3n(es) abierta(s) en este PC. Al salir se cierran. \u00bfSalir igualmente?') -f $open))) { return }
    [System.Windows.Forms.Application]::Exit()
})
# Translated each time it opens (Tag keeps the Spanish text), so a language change in Configuracion shows here too.
$menu.Add_Opening({
    param($sender, $e)
    foreach ($item in $sender.Items) { if ($null -eq $item.Tag) { $item.Tag = $item.Text }; $item.Text = L $item.Tag }
})
$Notify.ContextMenuStrip = $menu

$Notify.Add_MouseClick({
    param($sender, $e)
    if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Switch-Popup }
})
# The 5-hour and weekly windows as two long bars between the eggs and the jellyfish icon, always in sight, drawn across
# $UsageBarSegments icons (lib\traysessions.ps1). Same click and menu as the jellyfish icon.
$script:UsageBars = @(for ($i = 0; $i -lt $script:UsageBarSegments; $i++) {
    $bar = New-Object System.Windows.Forms.NotifyIcon
    Set-NotifyIconId $bar ($script:TrayIconIds.Bars + $i)
    $bar.ContextMenuStrip = $menu
    $bar.Add_MouseClick({
        param($sender, $e)
        if ($e.Button -eq [System.Windows.Forms.MouseButtons]::Left) { Switch-Popup }
    })
    $bar
})
$Notify.Add_BalloonTipClicked({
    if ($script:BridgeBalloonAction -eq 'dialog') { Show-BridgeDialog }
    elseif ($script:BridgeBalloonAction -eq 'whisper') { Start-WhisperWindow $TrayRoot }
    elseif ($script:BridgeBalloonAction -eq 'update' -and $script:UpdateVersion) { Confirm-AppUpdate }
})

# Updates (lib\update.ps1): a notice once per version, and the menu item to install it.
function Start-UpdateCheck([switch]$Manual) {
    if ($Manual) { $script:UpdateManual = $true }
    if ($script:UpdatePending) { return }
    try {
        $script:UpdatePending = Start-UpdateRequest
        $script:UpdateTimer.Start()
    } catch {
        if ($script:UpdateManual) { Show-UpdateResult @{ State = 'error' } }
    }
}

function Show-UpdateResult($Result) {
    $manual = $script:UpdateManual
    $script:UpdateManual = $false
    $text = $null
    if ($Result.State -eq 'new') {
        $announced = $script:UpdateVersion -eq $Result.Version
        $script:UpdateVersion = $Result.Version
        # Tag keeps the Spanish text the menu translates each time it opens.
        $script:UpdateMenu.Tag = Ux 'Instalar actualizaci\u00f3n...'
        $script:UpdateMenu.Text = L $script:UpdateMenu.Tag
        if ($manual -or -not $announced) { $text = (Tx 'ClaudeMaxxing {0} est\u00e1 disponible. Haz clic para actualizar.') -f $Result.Version }
    } elseif ($manual) {
        $text = switch ($Result.State) {
            'current' { (Tx 'Tienes la \u00faltima versi\u00f3n ({0}).') -f $AppVersion }
            'none' { Tx 'Todav\u00eda no hay versiones publicadas.' }
            default { Tx 'No se pudo buscar la actualizaci\u00f3n. Int\u00e9ntalo m\u00e1s tarde.' }
        }
    }
    if (-not $text) { return }
    $script:BridgeBalloonAction = if ($Result.State -eq 'new') { 'update' } else { '' }
    $script:Notify.ShowBalloonTip(8000, 'ClaudeMaxxing', $text, [System.Windows.Forms.ToolTipIcon]::Info)
}

function Confirm-AppUpdate {
    $question = (Tx '\u00bfActualizar ClaudeMaxxing a {0}? La bandeja se reinicia, y se cierran Maxx Whisper y las sesiones de Otros PCs. Tus datos se conservan.') -f $script:UpdateVersion
    if (-not (Confirm-UiAction $question)) { return }
    try { Start-AppUpdate $TrayRoot } catch {
        $script:Notify.ShowBalloonTip(8000, 'ClaudeMaxxing', ((L 'No se pudo actualizar: ') + $_.Exception.Message), [System.Windows.Forms.ToolTipIcon]::Warning)
    }
}

$script:UpdateTimer = New-Object System.Windows.Forms.Timer
$script:UpdateTimer.Interval = 250
$script:UpdateTimer.Add_Tick({
    if (-not $script:UpdatePending -or -not $script:UpdatePending.Task.IsCompleted) { return }
    $script:UpdateTimer.Stop()
    $result = Complete-UpdateRequest $script:UpdatePending $AppVersion
    $script:UpdatePending = $null
    Show-UpdateResult $result
})

# Like a meeting assistant: when a call app starts using the microphone, offer Maxx Whisper. Only once
# Maxx Whisper has been used on this PC (its settings exist), and not while it is open.
$script:MeetingAppsSeen = @()
function Test-MeetingStarted {
    if (-not (Test-HubModule 'whisper')) { return }
    if (-not (Test-Path -LiteralPath $WhisperSettingsFile) -or (Test-WhisperRunning)) { $script:MeetingAppsSeen = @(); return }
    if (-not (Get-WhisperSettings (Read-JsonFile $WhisperSettingsFile)).meetingNotice) { return }
    try { Import-WhisperNative; $apps = Get-MeetingApps ([ClaudeWhisper.AudioCapture]::MicrophoneUsers()) } catch { return }
    $new = @($apps | Where-Object { $script:MeetingAppsSeen -notcontains $_ })
    $script:MeetingAppsSeen = $apps
    if ($new.Count -eq 0 -or -not $script:Notify.Visible) { return }
    $script:BridgeBalloonAction = 'whisper'
    $script:Notify.ShowBalloonTip(6000, 'Maxx Whisper', ((Tx '{0} est\u00e1 usando el micr\u00f3fono. Haz clic para abrir Maxx Whisper.') -f $new[0]),
        [System.Windows.Forms.ToolTipIcon]::Info)
}

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 15000
$script:Ticks = 0
$timer.Add_Tick({
    $script:Ticks++
    if ($script:Ticks % 20 -eq 0) { Update-ScheduleState }
    # Agenda automatica (lib\hubauto.ps1): a stats scan finished with the window closed, and the hourly sync.
    if (-not $script:HubDialog) { Complete-HubStatsScan }
    Invoke-AutoSchedule
    Test-MeetingStarted
    # Ambientes (lib\harness.ps1): which environment what is open belongs to, and the offer to switch.
    if (Test-HubModule 'ambientes') { try { Invoke-HarnessWatch } catch { } }
    # Business edition (lib\hubbusiness.ps1): calibrate the seat and send the weekly report, every 5 minutes.
    if ($script:Ticks % 20 -eq 1) { try { Update-PolicyAtRuntime; Invoke-BusinessTick } catch { } }
    # Maxx Whip (lib\hub.ps1): the window's forecast, so the whip comes on before the plan runs out.
    if ($script:Ticks % 20 -eq 2) { try { Update-WhipForecast } catch { } }
    # Updates: a minute after starting and every 6 hours. Not by itself in a company, where IT picks the version.
    if ($script:Ticks % 1440 -eq 4) { try { if (-not (Get-BusinessState).Business) { Start-UpdateCheck } } catch { } }
    Update-UsageState
    if ($script:Popup.Visible) { $script:Popup.Invalidate() }
})

Update-ScheduleState
Update-UsageState

# Otros PCs: the first tick sets it up (keys, firewall check, server), so the icon shows without waiting for it.
$script:BridgeTimer = New-Object System.Windows.Forms.Timer
$script:BridgeTimer.Interval = 400
$script:BridgeTimer.Add_Tick({ Invoke-BridgeTick })

# Musica por foco (lib\music.ps1): when a session window takes the focus, its music plays.
$script:MusicTimer = New-Object System.Windows.Forms.Timer
$script:MusicTimer.Interval = 1000
$script:MusicTimer.Add_Tick({ try { Invoke-MusicFocus } catch { $script:Music.Error = $_.Exception.Message } })

if ($RenderLogoTo) {
    New-Item -ItemType Directory -Force -Path $RenderLogoTo | Out-Null
    # The jellyfish of logo.png in its own orange on a transparent square, and the same sizes (plus 256) as
    # logo.ico, the icon of the entry in Settings > Apps (Register-AppEntry).
    $logos = @(foreach ($size in 16, 32, 48, 128, 256) { New-AppLogoBitmap $size })
    foreach ($logo in $logos) {
        if ($logo.Width -lt 256) { $logo.Save((Join-Path $RenderLogoTo "$($logo.Width).png"), [System.Drawing.Imaging.ImageFormat]::Png) }
    }
    Save-PngIcon $logos (Join-Path $RenderLogoTo 'logo.ico')
    foreach ($logo in $logos) { $logo.Dispose() }
    $Notify.Dispose()
    exit 0
}

if ($RenderEggsTo) {
    New-Item -ItemType Directory -Force -Path $RenderEggsTo | Out-Null
    $chosen = Get-SessionSymbol
    foreach ($symbol in @((Get-SessionSymbols $TrayRoot).Keys)) {
        $script:SessionSymbol = $symbol
        $script:EggImages = $null
        $out = Join-Path $RenderEggsTo $symbol
        New-Item -ItemType Directory -Force -Path $out | Out-Null
        foreach ($slotColor in $SlotColors) {
            # On a dark rounded chip, as in the notification area: the tab itself is the session's color, and an egg of
            # that color straight on it would vanish.
            $icon = New-Object System.Drawing.Bitmap(64, 64)
            $g = [System.Drawing.Graphics]::FromImage($icon)
            $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
            $chip = New-Object System.Drawing.SolidBrush((New-Rgb 31 30 29))
            $path = New-Object System.Drawing.Drawing2D.GraphicsPath
            foreach ($corner in @(@(0, 0, 180), @(40, 0, 270), @(40, 40, 0), @(0, 40, 90))) { $path.AddArc($corner[0], $corner[1], 24, 24, $corner[2], 90) }
            $path.CloseFigure()
            $g.FillPath($chip, $path)
            $egg = New-SessionIconBitmap $slotColor.Hex 52
            $g.DrawImage($egg, 6, 6, 52, 52)
            $g.Dispose(); $chip.Dispose(); $path.Dispose(); $egg.Dispose()
            $icon.Save((Join-Path $out "$($slotColor.Name).png"), [System.Drawing.Imaging.ImageFormat]::Png)
            $icon.Dispose()
        }
    }
    # The symbol on as 8-bit text for the statusline, 2 cells on one line (4 x 3 dots): still, and for the egg a hole
    # going round it while it thinks (the GIF's waves do not show at this size; that hole only fits the egg's shape).
    $script:SessionSymbol = $chosen
    $script:EggImages = $null
    $images = Get-EggImages
    $eggDots = if ($images.Still) { ConvertTo-EggDots $images.Still 4 3 } else { $null }
    Write-JsonFile (Join-Path $RenderEggsTo 'statusline.json') ([ordered]@{
        still = $(if ($eggDots) { Format-EggSextants $eggDots } else { @() })
        thinking = $(if ($eggDots -and $chosen -eq $DefaultSymbol) { New-EggWaveFrames $eggDots } else { @() })
    })
    $Notify.Dispose()
    exit 0
}

if ($RenderSnipTo) {
    # A sample screen with an error in it, drawn as Win+Alt+C shows it: a rectangle chosen with a pen mark and its
    # panel (<png>), the shape menu over a window (-menu), the text extracted (-text), the color picker (-color), the
    # recording bar (-bar), and the corner boxes after Win+Shift+S (-box) and after a recording (-video).
    Initialize-SnipNative
    function New-SnipSample {
        $screen = New-Object System.Drawing.Bitmap(1600, 900)
        $g = [System.Drawing.Graphics]::FromImage($screen)
        $g.Clear((New-Rgb 236 236 236))
        Fill-Round $g (New-Rect 80 60 1440 760) 8 (New-Rgb 30 30 30)
        for ($i = 0; $i -lt 14; $i++) { Draw-Text $g ("  {0}  const value = items.map((item) => item.name);" -f (40 + $i)) $script:Fonts.Body (New-Rgb 160 160 160) 100 (90 + 26 * $i) 900 24 }
        Draw-Text $g 'Error: Cannot read properties of undefined' $script:Fonts.Title (New-Rgb 232 112 92) 120 500 720 60
        $g.Dispose()
        $screen
    }
    $origin = New-Object System.Drawing.Point(0, 0)
    $screens = New-Object System.Collections.ArrayList
    [void]$screens.Add(@((New-Rect 0 0 1600 900), (New-Rect 0 0 1600 860)))
    $windows = New-Object System.Collections.ArrayList
    [void]$windows.Add(@(New-Rect 80 60 1440 760))
    $cursor = New-Object System.Drawing.Point(800, 400)
    $region = New-Rect 100 470 620 120
    $stroke = @{ Color = '#E8453C'; Width = 4; Points = (New-Object 'System.Collections.Generic.List[System.Drawing.Point]') }
    foreach ($pt in @(@(130, 560), @(260, 575), @(400, 565), @(520, 572))) { $stroke.Points.Add((New-Object System.Drawing.Point($pt[0], $pt[1]))) }
    $strokes = New-Object System.Collections.ArrayList
    [void]$strokes.Add($stroke)
    $name = [IO.Path]::GetFileNameWithoutExtension($RenderSnipTo)
    $dir = Split-Path -Parent $RenderSnipTo
    Show-SnipCapture (New-SnipSample) $origin $screens $windows $cursor -Render @{ Path = $RenderSnipTo; Region = $region; Tool = 'pen'; Strokes = $strokes }
    Show-SnipCapture (New-SnipSample) $origin $screens $windows $cursor -Render @{ Path = (Join-Path $dir "$name-menu.png"); Shape = 'window'; Menu = $true; Hover = (New-Rect 80 60 1440 760) }
    Show-SnipCapture (New-SnipSample) $origin $screens $windows $cursor -Render @{ Path = (Join-Path $dir "$name-text.png"); Tool = 'text'; Region = $region; Ocr = "Error: Cannot read properties of undefined"; HoverId = 'text' }
    Show-SnipCapture (New-SnipSample) $origin $screens $windows $cursor -Render @{ Path = (Join-Path $dir "$name-color.png"); Tool = 'color'; Loupe = (New-Object System.Drawing.Point(160, 520)); HoverId = 'color' }
    $sample = New-SnipSample
    Show-SnipBox ($sample.Clone($region, $sample.PixelFormat)) (Join-Path $dir "$name-box.png")
    Show-SnipBox ($sample.Clone($region, $sample.PixelFormat)) (Join-Path $dir "$name-video.png") @{ Path = 'C:\video.mp4'; Frames = @(); Duration = [TimeSpan]::FromSeconds(42) }
    $script:SnipRecording = @{ State = 'ready'; Recorder = $null }
    $bar = New-SnipRecordBar (New-Rect 100 470 620 120)
    $script:SnipRecording.Bar = $bar
    Update-SnipRecordBar
    Save-SnipRender $bar (Join-Path $dir "$name-bar.png")
    $Notify.Dispose()
    exit 0
}

if ($RenderHubTo) {
    Show-HubDialog $HubSection $RenderHubTo
    $Notify.Dispose()
    exit 0
}

if ($RenderBridgeTo -or $RenderApprovalTo) {
    Set-BridgePreview
    if ($RenderBridgeTo) { Show-BridgeDialog $RenderBridgeTo }
    if ($RenderApprovalTo) { Show-ApprovalForm $RenderApprovalTo }
    $Notify.Dispose()
    exit 0
}

if ($RenderDialogTo) {
    Show-ScheduleDialog $RenderDialogTo $PreviewCloud $DialogTab
    $Notify.Dispose()
    exit 0
}

if ($RenderTo) {
    $Popup.Location = New-Object System.Drawing.Point(-5000, -5000)
    $Popup.Show()
    [System.Windows.Forms.Application]::DoEvents()
    $bmp = New-Object System.Drawing.Bitmap($Popup.Width, $Popup.Height)
    $Popup.DrawToBitmap($bmp, (New-Rect 0 0 $Popup.Width $Popup.Height))
    $bmp.Save($RenderTo)
    $Notify.Dispose()
    exit 0
}

$timer.Start()
# A company policy without Otros PCs: no SSH server and no discovery on this PC.
if (Test-HubModule 'bridge') { $script:BridgeTimer.Start() }
# The phone app (lib\mobile.ps1): its HTTPS server when Celular is on, and the queue its requests wait in.
Start-MobileTimer
Update-MobileServer
Start-MobileWarmup
$script:MusicTimer.Start()
Update-UsageBarsIcon $script:UsageBars $script:View
# Right end first: Windows puts each new icon at the left end, so the bars line up left to right next to Claude,
# and the eggs (shown next) go to their left.
for ($i = $script:UsageBars.Count - 1; $i -ge 0; $i--) {
    $script:UsageBars[$i].Text = Get-UsageBarsName $i
    $script:UsageBars[$i].Visible = $true
}
Start-SessionIcons
# Captura a Claude Code: the box after a Win+Shift+S snip (lib\snip.ps1).
Start-SnipWatch
Start-UsageOverlay
Start-TrayWatchdog (Join-Path $TrayRoot 'tray.ps1')
Start-UsageRefresh
# An error escaping a timer or click handler would open WinForms' modal error dialog (often behind the windows, the
# tray stuck on it until someone clicks): logged instead, and the tray goes on.
[System.Windows.Forms.Application]::add_ThreadException({
    param($sender, $e)
    Write-SessionIconError $(if ($e.Exception.ErrorRecord) { $e.Exception.ErrorRecord } else { $e.Exception.Message })
})
try {
    [System.Windows.Forms.Application]::Run()
} finally {
    $timer.Stop()
    $script:BridgeTimer.Stop()
    Stop-BridgeTray
    Stop-MobileTimer
    $script:MusicTimer.Stop()
    Stop-Music
    Stop-SessionIcons
    Stop-SnipWatch
    Stop-UsageOverlay
    foreach ($bar in $script:UsageBars) { $bar.Visible = $false; $bar.Dispose() }
    $Notify.Visible = $false
    $Notify.Dispose()
    Remove-Item -LiteralPath $TrayPidFile -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $TrayHome 'eggs.json') -ErrorAction SilentlyContinue
    $script:TrayMutex.ReleaseMutex()
}
