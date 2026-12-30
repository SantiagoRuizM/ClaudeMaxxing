# Builds asr\tinyasr.dll: Telegram's TinyASR (https://github.com/dkaraush/tinyasr, Apache-2.0) at the pinned commit, with
# tools\tinyasr.patch. Maintainer tool, not installed: the DLL is committed, as menu\bin is. Needs Git, Rust (MSVC) and
# the C++ build tools. The models are not here: each PC downloads them (lib\asr.ps1, whose hashes go with this commit).
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\build-tinyasr.ps1 [-WorkDir <folder>]
# Keep this file ASCII.
param([string]$WorkDir = (Join-Path $env:TEMP 'claudemaxxing-tinyasr'))

$ErrorActionPreference = 'Stop'
$commit = 'c2e03f26442ab2e4b9e14c3919a85eede2f86d84'
$repo = Split-Path -Parent $PSScriptRoot
$src = Join-Path $WorkDir 'tinyasr'
$dll = Join-Path $WorkDir 'dll'

function Invoke-Tool([string]$Exe, [string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE) { throw "$Exe $($Arguments -join ' ') failed ($LASTEXITCODE)" }
}

# Only the source: the repo also carries every model, over 1 GB.
if (-not (Test-Path -LiteralPath (Join-Path $src '.git'))) {
    New-Item -ItemType Directory -Force -Path $src | Out-Null
    Invoke-Tool git @('init', '-q', $src)
    Invoke-Tool git @('-C', $src, 'config', 'core.autocrlf', 'false')
    Invoke-Tool git @('-C', $src, 'remote', 'add', 'origin', 'https://github.com/dkaraush/tinyasr.git')
    Invoke-Tool git @('-C', $src, 'sparse-checkout', 'set', '--no-cone', '/src/', '/include/', '/Cargo.toml', '/LICENSE')
}
Invoke-Tool git @('-C', $src, 'fetch', '-q', '--depth', '1', '--filter=blob:none', 'origin', $commit)
Invoke-Tool git @('-C', $src, 'checkout', '-q', '-f', $commit)
Invoke-Tool git @('-C', $src, 'apply', '--ignore-whitespace', (Join-Path $PSScriptRoot 'tinyasr.patch'))

# TinyASR only builds a static library: this crate turns its C API into a DLL.
New-Item -ItemType Directory -Force -Path (Join-Path $dll 'src') | Out-Null
$utf8 = New-Object Text.UTF8Encoding($false)
[IO.File]::WriteAllText((Join-Path $dll 'src\lib.rs'), "pub use tinyasr::*;`n", $utf8)
[IO.File]::WriteAllText((Join-Path $dll 'Cargo.toml'), @'
[package]
name = "tinyasr-dll"
version = "0.1.0"
edition = "2024"

[lib]
name = "tinyasr"
crate-type = ["cdylib"]

[dependencies]
tinyasr = { path = "../tinyasr", features = ["c-api"] }

[profile.release]
opt-level = 3
lto = "thin"
codegen-units = 1
panic = "abort"
strip = true
'@, $utf8)

# No C runtime to install, and none of this PC's paths inside the DLL (the repo is public).
$cargoHome = if ($env:CARGO_HOME) { $env:CARGO_HOME } else { Join-Path $env:USERPROFILE '.cargo' }
$env:CARGO_ENCODED_RUSTFLAGS = @('-Ctarget-feature=+crt-static', '-Clink-arg=/PDBALTPATH:%_PDB%', "--remap-path-prefix=$WorkDir=tinyasr",
    "--remap-path-prefix=$cargoHome=cargo", "--remap-path-prefix=$env:USERPROFILE=home") -join [char]0x1f
Invoke-Tool cargo @('build', '--release', '--manifest-path', (Join-Path $dll 'Cargo.toml'))

$built = Join-Path $dll 'target\release\tinyasr.dll'
$text = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($built))
if ($text.IndexOf($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase) -ge 0) { throw 'the DLL has paths of this PC inside' }
Copy-Item -LiteralPath $built -Destination (Join-Path $repo 'asr\tinyasr.dll') -Force
Copy-Item -LiteralPath (Join-Path $src 'LICENSE') -Destination (Join-Path $repo 'asr\LICENSE') -Force
"asr\tinyasr.dll: $((Get-Item -LiteralPath $built).Length) bytes, $((Get-FileHash -LiteralPath $built).Hash.ToLowerInvariant())"
