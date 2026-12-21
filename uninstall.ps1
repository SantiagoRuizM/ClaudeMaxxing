# Removes ClaudeMaxxing for the current user: the tray and its sign-in task, the voice hotkeys, the
# "Abrir con Claude Code" Explorer entry (package, certificate and launcher), Otros PCs (its SSH server, firewall
# rules and ~/.ssh/config block; the rules go in the same UAC prompt as the menu certificate), scheduled sessions,
# the statusline block, the voice hooks if they were installed for every session, the Settings > Apps entry and
# the install folder. Usage data (~/.claude/usage-tray), voice state (%TEMP%\claude-voice) and Maxx Judge's trials
# (%LOCALAPPDATA%\ClaudeJudge) are kept unless
# -RemoveData. -KeepMenu leaves the Explorer entry, which then opens plain Windows Terminal.
# Runs from the repo or from the install folder (Settings > Apps uses the installed copy, with -Pause so its
# console window waits for Enter instead of closing before the messages can be read).
param([string]$InstallDir, [switch]$KeepMenu, [switch]$RemoveData, [switch]$Pause)

$Here = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $Here 'lib\common.ps1')
. (Join-Path $Here 'lib\schedule.ps1')
. (Join-Path $Here 'lib\statusline.ps1')
. (Join-Path $Here 'lib\installer.ps1')
. (Join-Path $Here 'lib\catalog.ps1')
. (Join-Path $Here 'lib\judge.ps1')
. (Join-Path $Here 'lib\bridge.ps1')
. (Join-Path $Here 'lib\bridgeinstall.ps1')
. (Join-Path $Here 'lib\mobile.ps1')
if (-not $InstallDir) { $InstallDir = $DefaultInstallDir }
$InstallDir = [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')
$powershell = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'

$stopped = Stop-RecordedTray
if ($stopped) { Write-Host "tray stopped (PID $stopped)" }
$stopped = Stop-RecordedWhisper
if ($stopped) { Write-Host "Maxx Whisper stopped (PID $stopped)" }
# Hidden workers started from the install folder (a trial, a debate, the FreeLLMAPI download): they hold files in it.
$workerPattern = [regex]::Escape((Join-Path $InstallDir 'lib') + '\') + '(judge-worker|debate-worker|maxx-worker|freellm-install)\.ps1'
foreach ($proc in @(Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" -ErrorAction SilentlyContinue | Where-Object { "$($_.CommandLine)" -match $workerPattern })) {
    & taskkill.exe /T /F /PID $proc.ProcessId 2>$null | Out-Null
    Write-Host "stopped a background worker (PID $($proc.ProcessId))"
}
if (Remove-TrayStart) { Write-Host "sign-in task removed: $TrayTaskPath$TrayTaskName" }
foreach ($link in $TrayLink, $LegacyTrayLink) {
    if (Test-Path -LiteralPath $link) { Remove-Item -LiteralPath $link; Write-Host "removed $link" }
}

# Voice: hotkeys (listener and startup shortcut), and the hooks/rule/(voz) if voice\install.ps1 put them in ~/.claude.
$voiceDir = Join-Path $InstallDir 'voice'
if (-not (Test-Path -LiteralPath (Join-Path $voiceDir 'ctl.ps1'))) { $voiceDir = Join-Path $Here 'voice' }
& $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $voiceDir 'ctl.ps1') hotkeys off | ForEach-Object { Write-Host $_ }
$settingsPath = Join-Path $env:USERPROFILE '.claude\settings.json'
$claudeMd = Join-Path $env:USERPROFILE '.claude\CLAUDE.md'
$globalVoice = ((Test-Path -LiteralPath $settingsPath) -and ((Get-Content -LiteralPath $settingsPath -Raw) -match 'hooks[\\/]+(speak|on-prompt)\.ps1')) -or
    ((Test-Path -LiteralPath $claudeMd) -and ((Get-Content -LiteralPath $claudeMd -Raw) -match 'claudevoice:start'))
if ($globalVoice) {
    & $powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $voiceDir 'install.ps1') -Uninstall | ForEach-Object { Write-Host $_ }
}

# Otros PCs: the server stopped with the tray above; removing the firewall rules needs admin rights.
Write-Host (Uninstall-SshInclude)
$bridgeRules = @(Get-NetFirewallRule -Group $BridgeFirewallGroup -ErrorAction SilentlyContinue).Count
# Celular: its firewall rule goes in the same UAC prompt; its certificate (CurrentUser, no admin) goes now.
$mobileRules = @(Get-NetFirewallRule -Group $MobileFirewallGroup -ErrorAction SilentlyContinue).Count
$rulesScript = @(if ($bridgeRules) { Get-BridgeFirewallRemovalScript }; if ($mobileRules) { Get-MobileFirewallRemovalScript }) -join "`n"
$mobileThumb = (Get-MobileSettings).Thumbprint
if ($mobileThumb) { Remove-Item -LiteralPath "Cert:\CurrentUser\My\$mobileThumb" -ErrorAction SilentlyContinue; Write-Host 'Celular: certificate removed' }

# Ambientes: the Chrome extension stays loaded until removed in chrome://extensions; without its host it does nothing.
Unregister-HarnessHost
Write-Host 'Ambientes: native host unregistered (remove the extension in chrome://extensions)'

if ($KeepMenu) {
    if (Test-Path -LiteralPath $MenuKey) { Remove-ItemProperty -LiteralPath $MenuKey -Name Launcher -ErrorAction SilentlyContinue }
    Write-Host 'menu launcher removed (the Explorer entry opens plain Windows Terminal)'
    if ($rulesScript) { [void](Invoke-Elevated $rulesScript) }
} else {
    & (Join-Path $Here 'menu\uninstall.ps1') -AlsoElevated $rulesScript
}
if ($bridgeRules) {
    if (@(Get-NetFirewallRule -Group $BridgeFirewallGroup -ErrorAction SilentlyContinue).Count) {
        Write-Host "Otros PCs firewall rules kept (UAC declined): remove the '$BridgeFirewallGroup' group in Windows Defender Firewall"
    } else {
        Write-Host 'Otros PCs firewall rules removed'
    }
}

$removed = Remove-AllSessionTasks
Write-Host "scheduled sessions removed: $removed"

$statusline = Get-StatuslineScriptPath
if ($statusline) { Write-Host "statusline: $(Uninstall-StatuslineBlock $statusline)" }
Write-Host (Uninstall-TerminalProfiles)
Write-Host (Uninstall-SymbolFonts)
Write-Host "Peek: $(Uninstall-PeekSettings (Join-Path $env:USERPROFILE '.claude\settings.json') (Join-Path $InstallDir 'peek'))"
Write-Host "Theme: $(Uninstall-ThemeSettings (Join-Path $env:USERPROFILE '.claude\settings.json') (Join-Path $InstallDir 'theme'))"
Write-Host "Maxx Whip: $(Uninstall-PeekSettings (Join-Path $env:USERPROFILE '.claude\settings.json') (Join-Path $InstallDir 'whip'))"
Write-Host "PDF: $(Uninstall-PeekSettings (Join-Path $env:USERPROFILE '.claude\settings.json') (Join-Path $InstallDir 'pdf'))"
try { Set-ClaudeShipPrRule $false; Write-Host 'Claude Ship: PR rule removed from ~/.claude/CLAUDE.md' } catch { Write-Host "Claude Ship: $($_.Exception.Message)" }
# The catalog: the skill copies it made (marked) and the MCP servers it added (catalog-applied.json); yours stay.
$none = @{ skills = @{}; mcp = @{} }
$catalogTargets = Get-CatalogTargets
try { [void](Sync-CatalogSkills $none $catalogTargets (Join-Path $InstallDir 'catalog')); Write-Host 'catalog skills removed' } catch { Write-Host "catalog skills: $($_.Exception.Message)" }
$claude = Resolve-ClaudePath
# Extras de Anthropic: the maxx-extras marketplace lived in the install folder; Anthropic's own plugins stay.
if ($claude) {
    Clear-ClaudeSessionEnv
    [void](& $claude plugin marketplace remove maxx-extras 2>&1)
    Write-Host $(if ($LASTEXITCODE) { 'Extras de Anthropic: no maxx-extras marketplace' } else { 'Extras de Anthropic: maxx-extras marketplace and its plugins removed' })
}
if ($claude -and (Get-CatalogApplied).Count) {
    Clear-ClaudeSessionEnv
    $errors = Invoke-CatalogMcpSync { param($a) $o = & $claude @a 2>&1 | Out-String; @{ Ok = ($LASTEXITCODE -eq 0); Output = $o.Trim() } } $none $catalogTargets (Get-CatalogItems (Join-Path $InstallDir 'catalog'))
    Write-Host $(if ($errors.Count) { 'catalog MCP servers: ' + ($errors -join '; ') } else { 'catalog MCP servers removed' })
}

if (Test-Path -LiteralPath $UninstallKey) { Remove-Item -LiteralPath $UninstallKey -Recurse; Write-Host 'Settings > Apps entry removed' }

if ($RemoveData) {
    foreach ($dir in $TrayHome, (Join-Path $env:TEMP 'claude-voice'), $JudgeHome) {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        Write-Host "removed $dir"
    }
    # The backups the installer made of the user's files, and the business edition's local report folder (a shared
    # one from the policy is the team's: left alone).
    foreach ($file in (Join-Path $env:USERPROFILE '.claude\settings.json.bak-claudemaxxing'), $(if ($statusline) { "$statusline.bak-claudetray" })) {
        if ($file -and (Test-Path -LiteralPath $file)) { Remove-Item -LiteralPath $file -Force; Write-Host "removed $file" }
    }
    $reports = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "$AppName\informes"
    if (Test-Path -LiteralPath $reports) {
        Remove-Item -LiteralPath $reports -Recurse -Force -ErrorAction SilentlyContinue
        $parent = Split-Path -Parent $reports
        if (-not @(Get-ChildItem -LiteralPath $parent -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $parent -ErrorAction SilentlyContinue }
        Write-Host "removed $reports"
    }
} else {
    Write-Host "data kept in $TrayHome, $(Join-Path $env:TEMP 'claude-voice') and $JudgeHome (-RemoveData deletes them)"
}

# The install folder last. When this script runs from inside it, a detached cmd deletes it once we exit.
if (Test-Path -LiteralPath $InstallDir) {
    if ($Here.TrimEnd('\') -like "$InstallDir*") {
        Set-Location -LiteralPath $env:TEMP
        Start-Process -FilePath cmd.exe -WindowStyle Hidden -WorkingDirectory $env:TEMP `
            -ArgumentList ('/c ping -n 3 127.0.0.1 >nul & rmdir /s /q "{0}"' -f $InstallDir)
        Write-Host "$InstallDir will be deleted in a few seconds"
    } else {
        Remove-Item -LiteralPath $InstallDir -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $InstallDir) { Write-Host "some files in $InstallDir are in use; delete it after closing the open menu sessions" }
        else { Write-Host "removed $InstallDir" }
    }
}
Write-Host "$AppName uninstalled."
if ($Pause) { [void](Read-Host 'Press Enter to close') }
