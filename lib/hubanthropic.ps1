# "Extras de Anthropic" in the ClaudeMaxxing window: a switch for each plugin of lib\anthropic.ps1 (lib\maxx-worker.ps1
# installs, enables or disables it with claude plugin, hidden), the bot token and the session of the Telegram and
# Discord channels, and the prompt engineering tutorial. Needs theme.ps1, hub.ps1, bridgeui.ps1, sessions.ps1,
# maxx.ps1, anthropic.ps1 and hubbusiness.ps1. Keep this file ASCII.

function Update-HubAnthropic {
    $script:Hub.Cache.AddOns = @(Get-AnthropicAddOnStates)
}

function Get-HubAddOnState([string]$Id) { @($script:Hub.Cache.AddOns | Where-Object { $_.Id -eq $Id })[0] }

function Test-HubMaxxBusy {
    $job = $script:Hub.Cache.MaxxStatus
    [bool]($job -and $job.state -eq 'running')
}

function Set-HubAddOn([string]$Id, [bool]$On) {
    if ($script:Hub.Preview) { return }
    $addOn = Get-AnthropicAddOn $Id
    if (-not $addOn) { return }
    if (Test-HubMaxxBusy) { Set-HubMessage (Tx 'Espera a que termine el cambio en curso.'); return }
    if ($On -and $addOn.Channel -and -not (Test-HubModule 'channels')) { Set-HubMessage (Tx 'La pol\u00edtica de la empresa no permite los canales.') -Failed; return }
    Start-MaxxJob $(if ($On) { 'plugin-on' } else { 'plugin-off' }) -Plugin $addOn.Ref
    $script:Hub.Cache.MaxxStatus = Get-MaxxStatus
    Set-HubMessage ($(if ($On) { L 'Activando ' } else { L 'Desactivando ' }) + $addOn.Label + '...')
}

# The bot token, from the clipboard (as FreeLLMAPI's key): saved where the channel plugin reads it, then wiped.
function Set-HubChannelToken([string]$Id) {
    if ($script:Hub.Preview) { return }
    $addOn = Get-AnthropicAddOn $Id
    $token = ''
    try { $token = ([System.Windows.Forms.Clipboard]::GetText()).Trim() } catch { }
    if (-not (Test-ChannelTokenFormat $addOn.Channel $token)) {
        $where = if ($addOn.Channel -eq 'telegram') { Tx 'Copia primero el token que te da @BotFather en Telegram (/newbot).' } else { Tx 'Copia primero el token del bot en el Developer Portal de Discord (Bot > Reset Token).' }
        Set-HubMessage $where
        return
    }
    try { Save-ChannelToken $addOn.Channel $addOn.TokenVar $token } catch { Set-HubMessage ((L 'No se pudo guardar: ') + $_.Exception.Message) -Failed; return }
    Clear-ClipboardSecret $token
    Set-HubMessage (Tx '\u2713 Token guardado: abre una sesi\u00f3n con el canal.')
    Update-HubAnthropic
}

# A session that listens to the channel: claude --channels, in the folder picked. The bot answers the first message
# with a pairing code, which the user hands to that session.
function Open-HubChannelSession([string]$Id) {
    if ($script:Hub.Preview) { return }
    $addOn = Get-AnthropicAddOn $Id
    $picker = New-Object System.Windows.Forms.FolderBrowserDialog
    $picker.Description = (Tx 'Carpeta de la sesi\u00f3n de ') + $addOn.Label
    if ($picker.ShowDialog($script:HubDialog) -ne 'OK' -or -not $picker.SelectedPath) { return }
    Start-ClaudeCodeSession $picker.SelectedPath '' ('claude --channels plugin:' + $addOn.Ref)
    Set-HubMessage ((Tx 'Escr\u00edbele al bot: te responde con un c\u00f3digo. En la sesi\u00f3n, /{0}:access pair <c\u00f3digo>.') -f $addOn.Channel)
}

function Open-HubPromptTutorial {
    if ($script:Hub.Preview) { return }
    if (-not (Test-PromptTutorialCourse)) { Set-HubMessage (Tx 'Activa primero el tutorial: descarga el curso.'); return }
    Start-ClaudeCodeSession $PromptTutorialDir (Tx 'Usa la skill prompt-tutorial: ens\u00e9\u00f1ame ingenier\u00eda de prompts desde donde voy.')
    Set-HubMessage (Tx 'Abriendo el tutorial en Claude Code...')
}

function Draw-HubAnthropicSection($G, $Map, $Hover, [int]$X0, [int]$Inner) {
    $c = $script:Hub.Cache
    $job = $c.MaxxStatus
    $busy = Test-HubMaxxBusy
    $groups = @(
        @{ Id = 'mods'; Caption = 'MODS Y PLUGINS'; Right = 'Para las sesiones nuevas'; Ids = @('blast-radius', 'replay-theater', 'token-weather', 'receipts', 'security-guidance', 'hookify') },
        @{ Id = 'channels'; Caption = 'CANALES'; Right = 'Necesitan Bun y un bot propio'; Ids = @('telegram', 'discord') },
        @{ Id = 'learn'; Caption = 'APRENDER'; Right = 'Gasta un poco del plan, sin API key'; Ids = @('prompt-tutorial') }
    )
    $y = Px 64
    foreach ($group in $groups) {
        Draw-HubCaption $G (Tx $group.Caption) $X0 $y $Inner (Tx $group.Right)
        $card = New-Rect $X0 ($y + (Px 22)) $Inner ($group.Ids.Count * (Px 44) + (Px 8))
        Draw-HubCard $G $card
        $ry = $card.Y + (Px 4)
        foreach ($id in $group.Ids) {
            $addOn = Get-AnthropicAddOn $id
            $state = Get-HubAddOnState $id
            $on = [bool]($state -and $state.Enabled)
            $allowed = -not $addOn.Channel -or (Test-HubModule 'channels')
            $sub = if ($busy -and $job.plugin -eq $addOn.Ref) { Tx 'Aplicando el cambio con claude plugin\u2026' }
                elseif ($job -and $job.state -eq 'error' -and $job.plugin -eq $addOn.Ref) { [string]$job.message }
                elseif (-not $allowed) { Tx 'Apagado por la pol\u00edtica de la empresa.' }
                elseif ($addOn.Channel -and $on) { if ($state.Token) { Tx '\u2713 Token guardado. Abre una sesi\u00f3n y escr\u00edbele al bot.' } else { Tx 'Falta el token del bot: c\u00f3pialo y pulsa Pegar token.' } }
                else { $addOn.Text }
            $row = New-Rect ($card.X + (Px 6)) $ry ($card.Width - (Px 12)) (Px 42)
            Draw-HubToggleRow $G $Map $Hover "addon-$id" $row $addOn.Label $sub $on ([scriptblock]::Create("Set-HubAddOn '$id' `$$(-not $on)")) (-not $busy -and ($allowed -or $on))
            # The row's buttons, left of its switch; drawn after the row, they take the click.
            $right = $row.Right - (Px 58)
            $buttons = @()
            if ($addOn.Channel -and $on -and $allowed) {
                $buttons += @{ Id = "addon-session-$id"; Label = (Tx 'Abrir sesi\u00f3n'); Action = "Open-HubChannelSession '$id'"; Accent = [bool]$state.Token }
                $buttons += @{ Id = "addon-token-$id"; Label = $(if ($state.Token) { Tx 'Cambiar token' } else { Tx 'Pegar token' }); Action = "Set-HubChannelToken '$id'"; Accent = -not $state.Token }
            }
            if ($id -eq 'prompt-tutorial' -and $on) { $buttons += @{ Id = 'addon-tutorial-open'; Label = 'Empezar'; Action = 'Open-HubPromptTutorial'; Accent = $true } }
            foreach ($button in $buttons) {
                $bw = Get-PillWidth $button.Label
                Draw-PillButton $G $Map $Hover $button.Id (New-Rect ($right - $bw) ($row.Y + (Px 8)) $bw (Px 26)) $button.Label ([scriptblock]::Create($button.Action)) -Accent:$button.Accent
                $right -= $bw + (Px 8)
            }
            $ry += Px 44
        }
        $y = $card.Bottom + (Px 12)
    }
}
