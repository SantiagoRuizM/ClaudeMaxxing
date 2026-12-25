# Hook PreToolUse (SendMessage): a session only messages sessions of its own repository (Get-RepoRoot). A message to a
# live session in another one is denied, unless sameRepoMessages is off (ClaudeMaxxing > Claude Code); anything else
# (a subagent, a teammate, a name it cannot find) goes through.
# stdout is only the deny JSON; it always exits 0.
. "$PSScriptRoot\common.ps1"

try {
    $evt = Read-HookInput
    # "Name [ref]" when a listing showed a ref: the ref is not in the registry, the name is.
    $to = if ($evt -and $evt.tool_input) { ("$($evt.tool_input.to)" -replace '\s*\[[^\]]*\]\s*$', '').Trim() } else { '' }
    if ($to -and (Test-SameRepoMessages)) {
        $targets = @(Get-LiveClaudeSessions | Where-Object { "$($_.name)" -eq $to })
        $ownRepo = Get-RepoRoot "$($evt.cwd)"
        if ($targets.Count -and -not @($targets | Where-Object { (Get-RepoRoot "$($_.cwd)") -eq $ownRepo }).Count) {
            Write-HookOutput ([ordered]@{ hookSpecificOutput = [ordered]@{
                hookEventName            = 'PreToolUse'
                permissionDecision       = 'deny'
                permissionDecisionReason = "$to trabaja en otro repositorio ($($targets[0].cwd)). Solo puedes escribir a las sesiones de tu mismo repositorio; no lo intentes por otra via y diselo al usuario."
            } })
            Write-Log "message to $to denied: other repository"
        }
    }
} catch {
    Write-Log "on-message: $_"
}
exit 0
