# Adds/removes the block in the user's bash statusline script that snapshots rate limits to usage.json.

$script:BlockStart = '# >>> ClaudeTray'
$script:BlockEnd = '# <<< ClaudeTray'

# Bash block: writes only to its files (never stdout): the plan snapshot when rate_limits come, and each session's line.
$script:StatuslineBlock = @'
# >>> ClaudeTray: snapshot plan rate limits for the tray widget (file only, never stdout)
tray_jq="${JQ_BIN:-$(command -v jq 2>/dev/null)}"
if [ -n "$tray_jq" ]; then
  tray_dir="$HOME/.claude/usage-tray"
  mkdir -p "$tray_dir" 2>/dev/null
  # This session's previous line: its cache time stays put until a new API call changes the cache numbers.
  tray_sid=""; [[ "$input" =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9-]+)\" ]] && tray_sid="${BASH_REMATCH[1]}"
  tray_prev=""; [ -n "$tray_sid" ] && [ -f "$tray_dir/status/$tray_sid.json" ] && IFS= read -r -d '' tray_prev < "$tray_dir/status/$tray_sid.json"
  # One jq for both lines: the plan's rate limits (empty without them) and this session's line for the phone.
  # The prompt cache TTL as Claude Code picks it: 1 hour on a subscription within its limits, 5 minutes on an API key
  # (no rate_limits) or on extra usage (a window at 100%), unless the environment forces one.
  # shortcut: promptCacheTtl in settings.json is not read; read it if someone sets it.
  # shortcut: a session resumed under a new id takes its first run as the time of the last call.
  tray_out=$(printf '%s' "$input" | "$tray_jq" -r --arg old "$tray_prev" '(if .rate_limits != null then ({rate_limits: .rate_limits, updated_at: now} | tojson) else "" end),
    ({id: (.session_id // ""), model: (.model.display_name // ""), effort: (.effort.level // ""), dir: (.workspace.current_dir // .cwd // ""),
      context: (.context_window.used_percentage // null | if . == null then null else floor end),
      cost: (.cost.total_cost_usd // null | if . == null then null else (. * 100 | round) / 100 end),
      start: (.cost.total_duration_ms // null | if . == null then null else ((now - . / 1000) / 60 | floor) * 60 end),
      cache: (.context_window.current_usage as $u | if ($u | type) != "object" then null else
        ((($old | try fromjson catch null) // {}) | .cache // {}) as $o
        | ($u.cache_read_input_tokens // 0) as $r | ($u.cache_creation_input_tokens // 0) as $w
        | (($ENV.CLAUDE_CODE_PROMPT_CACHE_TTL // "" | select(. == "5m" or . == "1h"))
          // (if ($ENV.FORCE_PROMPT_CACHING_5M // "") != "" then "5m" elif .rate_limits == null then "5m"
              elif ([.rate_limits[]? | .used_percentage? // 0] | max // 0) >= 100 then "5m" else "1h" end)) as $ttl
        | (if $o.read == $r and $o.write == $w and ($o.at | type) == "number" then $o.at else (now | floor) end) as $at
        | {read: $r, write: $w, ttl: $ttl, at: $at, until: ($at + (if $ttl == "1h" then 3600 else 300 end))} end)} | tojson)' 2>/dev/null)
  tray_snap="${tray_out%%$'\n'*}"
  tray_line="${tray_out#*$'\n'}"; [ "$tray_line" = "$tray_out" ] && tray_line=""
  if [ -n "$tray_snap" ]; then
    # Rewritten only when the limits change or the copy is a minute old: a statusline can run every second in
    # every session and each write is a Defender scan (a pile of them can hang Defender, and PowerShell with it).
    tray_old=""; [ -f "$tray_dir/usage.json" ] && IFS= read -r -d '' tray_old < "$tray_dir/usage.json"
    tray_at="${tray_old##*\"updated_at\":}"; tray_at="${tray_at%%[.\}]*}"
    [[ "$tray_at" =~ ^[0-9]+$ ]] || tray_at=0
    printf -v tray_now '%(%s)T' -1
    # Each session reports the limits of its own last reply, so an idle one keeps sending old numbers. Within a
    # window usage only grows: a lower percentage for the same reset, or an older reset, is stale and not written.
    tray_stale=0
    for tray_w in five_hour seven_day; do
      tray_ru="\"$tray_w\"[[:space:]]*:[[:space:]]*\{[^}]*\"used_percentage\"[[:space:]]*:[[:space:]]*([0-9]+)"
      tray_rr="\"$tray_w\"[[:space:]]*:[[:space:]]*\{[^}]*\"resets_at\"[[:space:]]*:[[:space:]]*([0-9]+)"
      [[ "$tray_snap" =~ $tray_ru ]] || continue; tray_nu=${BASH_REMATCH[1]}
      [[ "$tray_snap" =~ $tray_rr ]] || continue; tray_nr=${BASH_REMATCH[1]}
      [[ "$tray_old" =~ $tray_ru ]] || continue; tray_ou=${BASH_REMATCH[1]}
      [[ "$tray_old" =~ $tray_rr ]] || continue; tray_or=${BASH_REMATCH[1]}
      # One window's reset can differ by seconds between sources; the next window resets hours later.
      if (( tray_nr < tray_or - 600 || (tray_nr <= tray_or + 600 && tray_nu < tray_ou) )); then tray_stale=1; fi
    done
    if (( tray_stale )); then
      :
    elif [ "${tray_old%,\"updated_at\"*}" != "${tray_snap%,\"updated_at\"*}" ] || (( tray_now - tray_at >= 60 )); then
      printf '%s' "$tray_snap" > "$tray_dir/usage.json.tmp.$$" 2>/dev/null && mv -f "$tray_dir/usage.json.tmp.$$" "$tray_dir/usage.json" 2>/dev/null
    fi
  fi
  # The prompt cache for the script around this block to show (never printed here): tokens in it after the last
  # call, its TTL and when it expires (epoch seconds); empty before the first call.
  tray_cache_tokens=""; tray_cache_ttl=""; tray_cache_until=""
  if [[ "$tray_line" =~ \"cache\":\{\"read\":([0-9]+),\"write\":([0-9]+),\"ttl\":\"([0-9a-z]+)\",\"at\":[0-9]+,\"until\":([0-9]+) ]]; then
    tray_cache_tokens=$(( BASH_REMATCH[1] + BASH_REMATCH[2] )); tray_cache_ttl="${BASH_REMATCH[3]}"; tray_cache_until="${BASH_REMATCH[4]}"
  fi
  # This session's line (model, effort, folder, context, cost, start, cache), shown on the phone (lib\mobile.ps1): one
  # small file per session, rewritten only when it changes (the start is kept to the minute and the cache time moves
  # only on a new call, so not on every run).
  if [ -n "$tray_line" ] && [ -n "$tray_sid" ]; then
    mkdir -p "$tray_dir/status" 2>/dev/null
    if [ "$tray_prev" != "$tray_line" ]; then
      printf '%s' "$tray_line" > "$tray_dir/status/$tray_sid.json.tmp.$$" 2>/dev/null && mv -f "$tray_dir/status/$tray_sid.json.tmp.$$" "$tray_dir/status/$tray_sid.json" 2>/dev/null
    fi
  fi
fi
# <<< ClaudeTray
'@

function Get-StatuslineScriptPath {
    $settingsPath = Join-Path $env:USERPROFILE '.claude\settings.json'
    $settings = Read-JsonFile $settingsPath
    if (-not $settings -or -not $settings.statusLine -or -not $settings.statusLine.command) { return $null }
    $match = [regex]::Match([string]$settings.statusLine.command, '(\S+\.sh)')
    if (-not $match.Success) { return $null }
    $path = $match.Groups[1].Value -replace '^~', $env:USERPROFILE
    $path = $path -replace '/', '\'
    if (Test-Path -LiteralPath $path) { return $path }
    $null
}

function Read-TextFile([string]$Path) {
    [System.IO.File]::ReadAllText($Path)
}

function Write-TextFile([string]$Path, [string]$Text) {
    [System.IO.File]::WriteAllText($Path, $Text, (New-Object System.Text.UTF8Encoding($false)))
}

# Inserts the block right after the line that reads stdin (input=$(cat)), keeping the file's line endings.
function Add-StatuslineBlock([string]$Text) {
    if ($Text.Contains($script:BlockStart)) { return $Text }
    $nl = if ($Text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $block = ($script:StatuslineBlock -replace "`r`n", "`n") -replace "`n", $nl
    $lines = $Text -split "`r?`n", -1
    $anchor = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        if ($lines[$i] -match '^\s*jq\(\)\s*\{') { $anchor = $i; break }
    }
    if ($anchor -lt 0) {
        for ($i = 0; $i -lt $lines.Count; $i++) {
            if ($lines[$i] -match '^\s*input=\$\(cat\)') { $anchor = $i; break }
        }
    }
    if ($anchor -lt 0) { throw 'statusline script does not read stdin into $input; add the block manually' }
    $before = $lines[0..$anchor] -join $nl
    $after = if ($anchor + 1 -lt $lines.Count) { $lines[($anchor + 1)..($lines.Count - 1)] -join $nl } else { '' }
    $before + $nl + $nl + $block + $nl + $after
}

function Remove-StatuslineBlockText([string]$Text) {
    $pattern = '(\r?\n)?' + [regex]::Escape($script:BlockStart) + '[\s\S]*?' + [regex]::Escape($script:BlockEnd) + '\r?\n'
    [regex]::Replace($Text, $pattern, '')
}

function Install-StatuslineBlock([string]$Path) {
    $text = Read-TextFile $Path
    if ($text.Contains($script:BlockStart)) {
        # An update brings a newer block: swap the old one for it in place (the script may have changed around it
        # since it was added), so a fix in the block reaches installed PCs.
        $nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
        $block = ($script:StatuslineBlock -replace "`r`n", "`n") -replace "`n", $nl
        $pattern = [regex]::Escape($script:BlockStart) + '[\s\S]*?' + [regex]::Escape($script:BlockEnd)
        $updated = [regex]::Replace($text, $pattern, { param($m) $block.TrimEnd("`r", "`n") }, 'None')
        if ($updated -eq $text) { return 'already installed' }
        Write-TextFile $Path $updated
        return 'updated'
    }
    $backup = "$Path.bak-claudetray"
    if (-not (Test-Path -LiteralPath $backup)) { Copy-Item -LiteralPath $Path -Destination $backup }
    Write-TextFile $Path (Add-StatuslineBlock $text)
    "installed, backup at $backup"
}

function Uninstall-StatuslineBlock([string]$Path) {
    $text = Read-TextFile $Path
    if (-not $text.Contains($script:BlockStart)) { return 'not installed' }
    Write-TextFile $Path (Remove-StatuslineBlockText $text)
    'removed'
}
