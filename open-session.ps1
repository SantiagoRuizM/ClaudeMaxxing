# Opens Claude Code in $Dir in a new Windows Terminal window placed on the next free slot of the screens.
# With n monitors there are n, 2n or 4n slots (Get-SessionsPerScreen: whole screens, halves or quarters); when all are
# taken it says so and opens nothing, unless the limit is off (Test-SessionLimit): then it opens over them. Launched by the "Abrir con Claude Code" Explorer menu entry, which
# reads this command from HKCU\Software\ClaudeCodeMenu\Launcher (written by install.ps1).
# Each session gets its slot's color (tab and Claude Code prompt box) and, from the voice part, a name
# and a voice picked before Claude Code starts; the voice plugin (voice\plugin) loads for that session
# only and completes the title with the role on the first prompt.
# With FreeLLMAPI switched on in the ClaudeMaxxing window (lib\freellm.ps1), the session talks to it instead
# of the Claude plan; if it cannot be reached, the session opens on the plan and says why.
# -Prompt is the session's first prompt (the ClaudeMaxxing window's "Nueva skill..."); without it, /color.
# -Run is the command in place of `claude` (the ClaudeMaxxing window's Telegram and Discord sessions add --channels;
# tests run another command); -StatePath, for testing, keeps a separate session list.
# In a folder with a list of roles (lib\roles.ps1) a small window asks which one works; -NoRole doesn't ask (the phone
# and the environments, which open sessions with nobody at the PC to answer).
param([string]$Dir, [string]$Run = 'claude', [string]$StatePath, [string]$Prompt, [switch]$NoRole)

$TrayRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
. (Join-Path $TrayRoot 'lib\common.ps1')
. (Join-Path $TrayRoot 'lib\sessions.ps1')
. (Join-Path $TrayRoot 'lib\roles.ps1')
. (Join-Path $TrayRoot 'lib\symbols.ps1')
. (Join-Path $TrayRoot 'lib\winapi.ps1')
. (Join-Path $TrayRoot 'lib\freellm.ps1')
. (Join-Path $TrayRoot 'lib\business.ps1')
# wt.exe hands its caller's environment to the new window. Started from a Claude Code shell (a test
# run), that environment turns colors off and changes git prompts; the Explorer menu starts clean.
if ($env:CLAUDECODE) {
    foreach ($name in 'NO_COLOR', 'GIT_EDITOR', 'GIT_TERMINAL_PROMPT', 'GIT_ASKPASS') { Remove-Item "env:$name" -ErrorAction SilentlyContinue }
}
Clear-ClaudeSessionEnv
if ($StatePath) { $SessionsFile = $StatePath }

# Windows Terminal windows; a plain console if wt.exe is missing.
$TerminalClasses = [string[]]@('CASCADIA_HOSTING_WINDOW_CLASS', 'ConsoleWindowClass')
$Caption = 'Claude Code'

function Write-SessionLog([string]$Message) {
    if (-not (Test-Path -LiteralPath $TrayHome)) { New-Item -ItemType Directory -Force -Path $TrayHome | Out-Null }
    Add-Content -LiteralPath $SessionLogFile -Value ((Get-Date).ToString('s') + ' ' + $Message) -Encoding UTF8
}

function Show-Notice([string]$Text) {
    if ('ClaudeTrayWin' -as [type]) { [ClaudeTrayWin]::Notify($Text, $Caption); return }
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show($Text, $Caption)
}

# Name and voice for the session, from voice\hooks\common.ps1. It is loaded in a child scope because it
# defines functions and variables with the same names as lib\common.ps1.
function Register-VoiceSession([string]$SessionId, [string]$ColorName, $Role) {
    $voiceLib = Join-Path $TrayRoot 'voice\hooks\common.ps1'
    if (-not (Test-Path -LiteralPath $voiceLib)) { return $null }
    & {
        . $voiceLib
        $cfg = Get-VoiceConfig
        if (-not (Get-Opt $cfg 'naming.enabled' $true)) { return $null }
        New-ReservedSession $cfg $SessionId $ColorName $Role
    }
}

# Only with the switch on (Test-SessionWorktrees). With another Claude Code session already live in $Dir's repository (Get-RepoRoot, Get-LiveClaudeSessions in
# voice\hooks\common.ps1), this one gets its own worktree so their changes never mix: Claude Code makes it in
# .claude\worktrees\<name> on a new branch, and the work comes back through a PR. Empty outside a repository.
function Get-SessionWorktree([string]$Dir, [string]$Name, [string]$SessionId) {
    $voiceLib = Join-Path $TrayRoot 'voice\hooks\common.ps1'
    if (-not (Test-Path -LiteralPath $voiceLib)) { return '' }
    & {
        . $voiceLib
        $repo = Get-RepoRoot $Dir
        if (-not (Test-Path -LiteralPath (Join-Path $repo '.git'))) { return '' }
        if (-not @(Get-LiveClaudeSessions | Where-Object { (Get-RepoRoot "$($_.cwd)") -eq $repo }).Count) { return '' }
        # "Sofia-1a2b" from "Sofia" with its accent: FormD splits the accent off and the filter drops it.
        $slug = ("$Name".Normalize([Text.NormalizationForm]::FormD) -replace '[^A-Za-z0-9]', '').ToLowerInvariant()
        if (-not $slug) { $slug = 'sesion' }
        '{0}-{1}' -f $slug, $SessionId.Substring(0, 4)
    }
}

function Wait-NewWindow([long[]]$Before, [int]$TimeoutMs) {
    $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
    while ((Get-Date) -lt $deadline) {
        $new = @([ClaudeTrayWin]::GetVisibleWindows($TerminalClasses) | Where-Object { $Before -notcontains $_ })
        if ($new.Count -gt 0) { return $new[0] }
        Start-Sleep -Milliseconds 100
    }
    return $null
}

function Get-LiveMenuSessions { @(Read-JsonFile $SessionsFile | Where-Object { $_ -and [ClaudeTrayWin]::IsLiveWindow([long]$_.hwnd, $TerminalClasses) }) }

# The folder's role for this session. Before the lock below: the window waits for the user, and other sessions may
# open meanwhile. If it fails, the session opens without a role.
$role = $null
$rolesNotice = ''
if (-not $NoRole -and $Dir -and (Test-Path -LiteralPath $Dir -PathType Container) -and (Test-SessionRoles)) {
    $closed = $false
    try {
        $list = Read-FolderRoles $Dir
        if ($list) { $rolesNotice = Format-RolesNotice $list }
        if ($list -and $list.Roles.Count) {
            Import-WinApi
            Add-Type -AssemblyName System.Windows.Forms
            Add-Type -AssemblyName System.Drawing
            . (Join-Path $TrayRoot 'lib\theme.ps1')
            $script:Palette = Get-ClaudePalette (Test-AppsLightTheme)
            $choice = Show-RolePicker $list @(Get-LiveMenuSessions | ForEach-Object { "$($_.roleId)" })
            if ($null -eq $choice) { $closed = $true } elseif ($choice -ge 0) { $role = $list.Roles[$choice] }
        }
    } catch {
        Write-SessionLog "roles: $($_.Exception.Message)"
    }
    if ($closed) { return }
}

# One launcher at a time, from reading the session list until the new window is recorded,
# so two quick clicks never take the same slot.
$mutex = New-Object System.Threading.Mutex($false, 'Local\ClaudeTraySessions')
try { $owned = $mutex.WaitOne(60000) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
try {
    if (-not $Dir -or -not (Test-Path -LiteralPath $Dir -PathType Container)) { throw "no existe la carpeta $Dir" }
    Import-WinApi

    $areas = @(Get-WorkAreas)
    $perScreen = Get-SessionsPerScreen
    $slots = Get-ScreenSlots $areas (Get-ScreenFirst) $perScreen
    $sessions = @(Get-LiveMenuSessions)
    $slot = Get-FreeSlot $slots.Count $sessions (-not (Test-SessionLimit))
    if ($slot -lt 0) {
        Write-JsonFile $SessionsFile $sessions
        Write-SessionLog "full: $($sessions.Count) sessions, $($areas.Count) monitors; not opening $Dir"
        Show-Notice (Format-SessionsFullMessage $sessions.Count $areas.Count $perScreen)
        return
    }

    # Without the limit, sessions past the last slot go over the slots again from the first.
    $rect = $slots[$slot % $slots.Count]
    $color = Get-SlotColor $slot
    $sessionId = [guid]::NewGuid().ToString()
    $identity = $null
    # Sessions message each other by name: a second session with this role, or a random name that is the same, gets another.
    if ($role -and @($sessions | ForEach-Object { "$($_.name)" }) -contains $role.Name) { $role.Name = '' }
    try {
        $identity = Register-VoiceSession $sessionId $color.Name $role
    } catch {
        Write-SessionLog "voice name not reserved: $($_.Exception.Message)"
    }
    $rolePrompt = if ($role) { Write-RolePrompt $role $(if ($identity) { "$($identity.name)" } else { $role.Name }) $slot } else { '' }
    $pluginDir = Join-Path $TrayRoot 'voice\plugin'
    if (-not (Test-Path -LiteralPath (Join-Path $pluginDir '.claude-plugin\plugin.json'))) { $pluginDir = '' }
    $worktree = ''
    if (Test-SessionWorktrees) { try { $worktree = Get-SessionWorktree $Dir "$($identity.name)" $sessionId } catch { Write-SessionLog "worktree: $($_.Exception.Message)" } }
    $command = Format-ClaudeCommand $Run $sessionId $pluginDir $color.Name '' $Prompt $worktree $rolePrompt
    $backend = 'plan'
    try {
        # A company policy can turn FreeLLMAPI off (lib\business.ps1): every session then stays on the Claude plan.
        $free = if (Test-ModuleAllowed (Get-BusinessState) 'freellm') { Get-FreeLlmLaunch } else { [pscustomobject]@{ Prefix = ''; Notice = ''; Settings = '' } }
        $freeNotice = $free.Notice
        if ($free.Prefix) { $command = $free.Prefix + (Format-ClaudeCommand $Run $sessionId $pluginDir $color.Name $free.Settings $Prompt $worktree $rolePrompt); $backend = 'freellm' }
    } catch {
        Write-SessionLog "freellm: $($_.Exception.Message)"
    }

    $before = [long[]]@([ClaudeTrayWin]::GetVisibleWindows($TerminalClasses))
    # With the voice plugin its hooks write the tab's title ("name - role", no spark or spinner before it).
    if ($pluginDir) { $command = 'set CLAUDE_CODE_DISABLE_TERMINAL_TITLE=1&& ' + $command }
    # The tab shows the symbol chosen now once install.ps1 has written the terminal profiles; it keeps it for good.
    $wtProfile = if (Test-Path -LiteralPath $TerminalFragmentFile) { Get-SessionProfileName $color.Name (Get-SavedSymbol $TrayRoot) } else { '' }
    # That profile's font has the egg glyphs: the statusline draws the egg with them only where this is set.
    if ($wtProfile) { $command = 'set CLAUDEMAXXING_EGG_FONT=1&& ' + $command }
    try {
        Start-Process -FilePath 'wt.exe' -ArgumentList (Format-WtArguments $Dir $command $rect $color.Hex $wtProfile) -WorkingDirectory $Dir -ErrorAction Stop
    } catch {
        Write-SessionLog "wt.exe failed ($($_.Exception.Message)); using cmd.exe"
        Start-Process -FilePath 'cmd.exe' -ArgumentList "/k $command" -WorkingDirectory $Dir -ErrorAction Stop
    }

    $hwnd = Wait-NewWindow $before 15000
    if (-not $hwnd) {
        Write-JsonFile $SessionsFile $sessions
        Write-SessionLog "slot ${slot}: no new terminal window appeared for $Dir"
        return
    }
    # Recorded before placing, so the slot is taken even if placing fails.
    $sessions += [pscustomobject]@{
        slot = $slot; hwnd = [long]$hwnd; dir = $Dir; at = (Get-Date).ToString('o')
        sessionId = $sessionId; color = $color.Name; name = "$($identity.name)"; backend = $backend
        roleId = $(if ($role) { $role.Id } else { '' })
    }
    Write-JsonFile $SessionsFile $sessions

    $frame = [ClaudeTrayWin]::Place($hwnd, $rect.X, $rect.Y, $rect.Width, $rect.Height, 12)
    [ClaudeTrayWin]::Activate($hwnd)
    Write-SessionLog ("slot {0} hwnd {1}: target {2},{3} {4}x{5}, frame {6},{7} {8}x{9}, {10} {11} {12}, {13}, {14}" -f $slot, $hwnd,
        $rect.X, $rect.Y, $rect.Width, $rect.Height, $frame[0], $frame[1], ($frame[2] - $frame[0]), ($frame[3] - $frame[1]),
        $color.Name, $sessionId, $identity.name, $Dir, ($backend + $(if ($worktree) { ", worktree $worktree" }) + $(if ($role) { ", role $($role.Role)" })))
} catch {
    Write-SessionLog "error: $($_.Exception.Message)"
    Show-Notice "No se pudo abrir Claude Code: $($_.Exception.Message)"
} finally {
    if ($owned) { $mutex.ReleaseMutex() }
}
# After releasing the lock: a notice waits for a click.
if ($freeNotice) { Show-Notice $freeNotice }
if ($rolesNotice) { Show-Notice $rolesNotice }
