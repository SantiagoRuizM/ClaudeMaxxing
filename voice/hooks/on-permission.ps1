# Hook Notification (permission_prompt, elicitation_dialog): a menu waits for an answer in this session. The phone
# app (lib\mobile.ps1) types its messages into the console, where the Enter would answer the menu; while this mark
# is newer than the transcript (answering writes to it), the phone's text goes through the inbox instead.
. "$PSScriptRoot\common.ps1"

try {
    $evt = Read-HookInput
    if ($evt -and "$($evt.session_id)" -match '^[0-9a-fA-F-]{36}$' -and $evt.transcript_path) {
        $inboxDir = Join-Path $env:USERPROFILE '.claude\usage-tray\mobile\inbox'
        if (Test-Path -LiteralPath $inboxDir) {
            [IO.File]::WriteAllText((Join-Path $inboxDir "$($evt.session_id).menu"), "$($evt.transcript_path)", $Utf8)
        }
    }
} catch {
    Write-Log "on-permission: $_"
}
exit 0
