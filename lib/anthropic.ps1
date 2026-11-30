# "Extras de Anthropic" in the ClaudeMaxxing window (lib\hubanthropic.ps1): Claude Code plugins from Anthropic's repos,
# each with its switch, installed and switched with `claude plugin` by lib\maxx-worker.ps1 (plugin-on, plugin-off).
#   maxx-extras: the marketplace in the install folder (extras\): three mods of anthropics/claude-code-playground
#     (Apache-2.0; Blast Radius adapted to Windows) and prompt-tutorial, which teaches Anthropic's prompt engineering
#     tutorial. That repo has no license, so the course is downloaded on each PC (Install-PromptTutorialCourse), never
#     copied into this repo.
#   claude-plugins-official: Anthropic's marketplace (Receipts, security-guidance, hookify and the Telegram and Discord
#     channels, which also need Bun, a bot token and a session started with --channels).
# Needs common.ps1 and maxx.ps1. Keep this file ASCII.

$AnthropicExtrasMarketplace = 'maxx-extras'
$PromptTutorialRepo   = 'anthropics/prompt-eng-interactive-tutorial'
$PromptTutorialCommit = '0d277542e927652da25b0014c9b346723af55881'
$PromptTutorialDir    = Join-Path $TrayHome 'prompt-tutorial'
$ChannelsDir          = Join-Path $env:USERPROFILE '.claude\channels'

# Label and Text are drawn later (Ux: the window's language applies when drawn). Channel: Telegram or Discord.
$script:AnthropicAddOns = @(
    @{ Id = 'blast-radius'; Ref = 'blast-radius@maxx-extras'; Group = 'mods'; Label = 'Blast Radius'
        Text = (Ux 'Frena rm -rf, git reset --hard, push --force y migraciones, y muestra qu\u00e9 cambiar\u00edan antes de seguir.') },
    @{ Id = 'replay-theater'; Ref = 'replay-theater@maxx-extras'; Group = 'mods'; Label = 'Replay Theater'
        Text = (Ux 'Repasa una a una las ediciones de archivos del \u00faltimo turno.') },
    @{ Id = 'token-weather'; Ref = 'token-weather@maxx-extras'; Group = 'mods'; Label = 'Token Weather'
        Text = (Ux 'El pron\u00f3stico del contexto encima del prompt: cu\u00e1nto llevas y cu\u00e1nto sum\u00f3 cada turno.') },
    @{ Id = 'receipts'; Ref = 'receipts@claude-plugins-official'; Group = 'plugins'; Label = 'Receipts'
        Text = (Ux 'Un informe de impacto de tu uso de Claude Code, sacado de tus sesiones (/receipts).') },
    @{ Id = 'security-guidance'; Ref = 'security-guidance@claude-plugins-official'; Group = 'plugins'; Label = 'Security guidance'
        Text = (Ux 'Avisa al editar c\u00f3digo con patrones peligrosos: pickle, innerHTML, secretos en el c\u00f3digo...') },
    @{ Id = 'hookify'; Ref = 'hookify@claude-plugins-official'; Group = 'plugins'; Label = 'Hookify'
        Text = (Ux 'Crea reglas que frenan lo que no quieres que Claude haga, escritas en Markdown (/hookify).') },
    @{ Id = 'telegram'; Ref = 'telegram@claude-plugins-official'; Group = 'channels'; Label = 'Telegram'; Channel = 'telegram'; TokenVar = 'TELEGRAM_BOT_TOKEN'
        Text = (Ux 'Escr\u00edbele a una sesi\u00f3n desde Telegram, est\u00e9s donde est\u00e9s.') },
    @{ Id = 'discord'; Ref = 'discord@claude-plugins-official'; Group = 'channels'; Label = 'Discord'; Channel = 'discord'; TokenVar = 'DISCORD_BOT_TOKEN'
        Text = (Ux 'Escr\u00edbele a una sesi\u00f3n desde Discord, est\u00e9s donde est\u00e9s.') },
    @{ Id = 'prompt-tutorial'; Ref = 'prompt-tutorial@maxx-extras'; Group = 'learn'; Label = (Ux 'Tutorial de prompts')
        Text = (Ux 'El curso interactivo de Anthropic: 9 lecciones y 3 ap\u00e9ndices con ejercicios, con el plan.') }
)

function Get-AnthropicAddOn([string]$Id) { @($script:AnthropicAddOns | Where-Object { $_.Id -eq $Id })[0] }

# Each add-on: Installed, Enabled (user scope, as plugin-on installs them) and, for a channel, whether its bot token is saved.
function Get-AnthropicAddOnStates([string]$ClaudeHome = (Join-Path $env:USERPROFILE '.claude')) {
    $list = Read-JsonFile (Join-Path $ClaudeHome 'plugins\installed_plugins.json')
    $settings = Read-JsonFile (Join-Path $ClaudeHome 'settings.json')
    foreach ($addOn in $script:AnthropicAddOns) {
        $installed = [bool]($list -and $list.plugins -and $list.plugins.PSObject.Properties[$addOn.Ref])
        $flag = if ($settings -and $settings.enabledPlugins) { $settings.enabledPlugins.PSObject.Properties[$addOn.Ref] } else { $null }
        $token = $false
        if ($addOn.Channel) { $token = Test-ChannelToken $addOn.Channel $addOn.TokenVar (Join-Path $ClaudeHome 'channels') }
        [pscustomobject]@{ Id = $addOn.Id; Installed = $installed; Enabled = [bool]($installed -and $flag -and $flag.Value); Token = $token }
    }
}

# ---------------------------------------------------------------- channels: the bot token

function Test-ChannelTokenFormat([string]$Channel, [string]$Token) {
    # Telegram: <bot id>:<35 chars> from BotFather. Discord: three base64url parts joined by dots.
    if ($Channel -eq 'telegram') { return $Token -match '^\d{5,}:[A-Za-z0-9_-]{30,}$' }
    $Token -match '^[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{4,}\.[A-Za-z0-9_-]{20,}$'
}

# Where the channel plugin reads its token: ~/.claude/channels/<channel>/.env, as its /<channel>:configure writes it.
function Save-ChannelToken([string]$Channel, [string]$Var, [string]$Token, [string]$Dir = $ChannelsDir) {
    if (-not (Test-ChannelTokenFormat $Channel $Token)) { throw 'not a bot token' }
    $folder = Join-Path $Dir $Channel
    if (-not (Test-Path -LiteralPath $folder)) { New-Item -ItemType Directory -Force -Path $folder | Out-Null }
    $file = Join-Path $folder '.env'
    # Other lines of the file (its own settings) stay; only the token line is replaced.
    $lines = @()
    if (Test-Path -LiteralPath $file) { $lines = @([IO.File]::ReadAllLines($file) | Where-Object { $_ -notmatch ('^\s*' + $Var + '=') }) }
    [IO.File]::WriteAllLines($file, [string[]](@($lines) + "$Var=$Token"), (New-Object Text.UTF8Encoding($false)))
}

function Test-ChannelToken([string]$Channel, [string]$Var, [string]$Dir = $ChannelsDir) {
    $file = Join-Path (Join-Path $Dir $Channel) '.env'
    if (-not (Test-Path -LiteralPath $file)) { return $false }
    [bool](@([IO.File]::ReadAllLines($file)) -match ('^\s*' + $Var + '=\S'))
}

# The channel's MCP server runs on Bun.
function Test-BunInstalled {
    [bool](Get-Command bun -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath (Join-Path $env:USERPROFILE '.bun\bin\bun.exe'))
}

# ---------------------------------------------------------------- the prompt engineering tutorial

function Test-PromptTutorialCourse([string]$Dir = $PromptTutorialDir) {
    Test-Path -LiteralPath (Join-Path $Dir 'course\Anthropic 1P\01_Basic_Prompt_Structure.ipynb')
}

# Downloads the course at the pinned commit (GitHub's zip of it) and keeps its "Anthropic 1P" notebooks and README.
# Nothing in it is run: the prompt-tutorial skill reads the notebooks. Done again only when it is missing.
function Install-PromptTutorialCourse([string]$Dir = $PromptTutorialDir) {
    if (Test-PromptTutorialCourse $Dir) { return }
    $zip = Join-Path $env:TEMP ('prompt-tutorial-' + [guid]::NewGuid().ToString('N') + '.zip')
    $unpacked = $zip + '.d'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest -UseBasicParsing -Uri ('https://codeload.github.com/{0}/zip/{1}' -f $PromptTutorialRepo, $PromptTutorialCommit) -OutFile $zip
        Expand-Archive -LiteralPath $zip -DestinationPath $unpacked -Force
        $root = @(Get-ChildItem -LiteralPath $unpacked -Directory)[0]
        $lessons = Join-Path $root.FullName 'Anthropic 1P'
        if (-not $root -or -not (Test-Path -LiteralPath $lessons)) { throw 'the download has no Anthropic 1P folder' }
        $course = Join-Path $Dir 'course'
        if (Test-Path -LiteralPath $course) { Remove-Item -LiteralPath $course -Recurse -Force }
        New-Item -ItemType Directory -Force -Path $course | Out-Null
        Copy-Item -LiteralPath $lessons -Destination $course -Recurse
        Copy-Item -LiteralPath (Join-Path $root.FullName 'README.md') -Destination $course -ErrorAction SilentlyContinue
    } finally {
        Remove-Item -LiteralPath $zip -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath $unpacked -Recurse -Force -ErrorAction SilentlyContinue
    }
}
