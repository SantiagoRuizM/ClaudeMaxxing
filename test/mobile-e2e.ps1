# Celular end to end on this PC, not in the CI: the real HTTPS server (lib\mobile.cs) on a loopback port with a
# throwaway certificate, a client that pins its SHA-256 like the app, pairing with the code, a token request and
# the refusals. The tray's timer is played by a loop calling Invoke-MobileTick. Leaves no certificate or file behind.
# Run: powershell -NoProfile -ExecutionPolicy Bypass -File test\mobile-e2e.ps1

$TrayRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$env:CLAUDEMAXXING_LANG = 'es'
Add-Type -AssemblyName System.Windows.Forms
. (Join-Path $TrayRoot 'lib\common.ps1')
. (Join-Path $TrayRoot 'lib\bridge.ps1')
. (Join-Path $TrayRoot 'lib\mobile.ps1')
. (Join-Path $TrayRoot 'lib\snip.ps1')
. (Join-Path $TrayRoot 'lib\whisper.ps1')
. (Join-Path $TrayRoot 'lib\mobiledictate.ps1')

$script:Failures = 0
function Assert-Equal($Expected, $Actual, [string]$Name) {
    if ($Expected -ne $Actual) { $script:Failures++; Write-Host "FAIL $Name`n  expected: $Expected`n  actual:   $Actual" -ForegroundColor Red }
    else { Write-Host "ok   $Name" }
}

# The client: HTTPS that accepts only the pinned certificate, run on a task so this thread can serve meanwhile.
Add-Type -ReferencedAssemblies System.Net.Http -TypeDefinition @'
using System;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
public static class MobileTestClient {
    public static Task<string> Send(string url, string method, string token, string body, string pin) {
        return Task.Run(() => {
            var handler = new HttpClientHandler();
            handler.ServerCertificateCustomValidationCallback = (m, cert, chain, errors) => {
                using (var sha = SHA256.Create()) {
                    return BitConverter.ToString(sha.ComputeHash(cert.RawData)).Replace("-", "").ToLowerInvariant() == pin;
                }
            };
            try {
                using (var client = new HttpClient(handler)) {
                    client.Timeout = TimeSpan.FromSeconds(20);
                    var request = new HttpRequestMessage(new HttpMethod(method), url);
                    if (token != "") request.Headers.Add("Authorization", "Bearer " + token);
                    if (body != "") request.Content = new StringContent(body, Encoding.UTF8, "application/json");
                    var response = client.SendAsync(request).Result;
                    return ((int)response.StatusCode) + " " + response.Content.ReadAsStringAsync().Result;
                }
            } catch (Exception e) { return "ERR " + (e.InnerException != null ? e.InnerException.Message : e.Message); }
        });
    }
    // $count GETs one after another on a single TLS connection, asking for gzip: "<answers> <gzip answers> <median ms>".
    public static Task<string> Kept(int port, string path, string token, int count) {
        return Task.Run(() => {
            int answers = 0, zipped = 0;
            var times = new System.Collections.Generic.List<double>();
            try {
                using (var tcp = new System.Net.Sockets.TcpClient("127.0.0.1", port))
                using (var ssl = new System.Net.Security.SslStream(tcp.GetStream(), false, (a, b, c, d) => true)) {
                    ssl.ReadTimeout = 8000;
                    ssl.AuthenticateAsClient("pc", null, System.Security.Authentication.SslProtocols.Tls12, false);
                    for (int i = 0; i < count; i++) {
                        var watch = System.Diagnostics.Stopwatch.StartNew();
                        var ask = Encoding.ASCII.GetBytes("GET " + path + " HTTP/1.1\r\nHost: pc\r\nAccept-Encoding: gzip\r\n" + (token == "" ? "" : "Authorization: Bearer " + token + "\r\n") + "\r\n");
                        ssl.Write(ask, 0, ask.Length);
                        var head = new StringBuilder();
                        while (!head.ToString().EndsWith("\r\n\r\n")) { int b = ssl.ReadByte(); if (b < 0) return answers + " " + zipped + " closed"; head.Append((char)b); }
                        string h = head.ToString().ToLowerInvariant();
                        int length = int.Parse(System.Text.RegularExpressions.Regex.Match(h, "content-length: (\\d+)").Groups[1].Value);
                        for (int n = 0; n < length; n++) ssl.ReadByte();
                        times.Add(watch.Elapsed.TotalMilliseconds);
                        answers++;
                        if (h.Contains("content-encoding: gzip")) zipped++;
                    }
                }
            } catch (Exception e) { return answers + " " + zipped + " " + e.Message; }
            times.Sort();
            return answers + " " + zipped + " " + times[times.Count / 2].ToString("0", System.Globalization.CultureInfo.InvariantCulture);
        });
    }
    // A body with no end (/listen): its status, type and whether a first frame (4 bytes) came, then hangs up.
    public static Task<string> Listen(string url, string token, string pin) {
        return Task.Run(() => {
            var handler = new HttpClientHandler();
            handler.ServerCertificateCustomValidationCallback = (m, cert, chain, errors) => {
                using (var sha = SHA256.Create()) {
                    return BitConverter.ToString(sha.ComputeHash(cert.RawData)).Replace("-", "").ToLowerInvariant() == pin;
                }
            };
            try {
                using (var client = new HttpClient(handler)) {
                    var request = new HttpRequestMessage(HttpMethod.Get, url);
                    if (token != "") request.Headers.Add("Authorization", "Bearer " + token);
                    using (var response = client.SendAsync(request, HttpCompletionOption.ResponseHeadersRead).Result) {
                        string head = ((int)response.StatusCode) + " " + response.Content.Headers.ContentType;
                        if (!response.IsSuccessStatusCode) return head;
                        var body = response.Content.ReadAsStreamAsync().Result;
                        var frame = new byte[4];
                        int got = 0;
                        while (got < 4) { int n = body.Read(frame, got, 4 - got); if (n <= 0) break; got += n; }
                        return head + " " + got;
                    }
                }
            } catch (Exception e) { return "ERR " + (e.InnerException != null ? e.InnerException.Message : e.Message); }
        });
    }
}
'@

$root = Join-Path ([IO.Path]::GetTempPath()) ('cmx-mobile-e2e-' + [guid]::NewGuid().ToString('N'))
$MobileHome = $root
$MobileSettingsFile = Join-Path $root 'settings.json'
$MobileDevicesFile = Join-Path $root 'devices.json'
$MobileLogFile = Join-Path $root 'mobile.log'
$port = Get-Random -Minimum 47900 -Maximum 48900
$thumb = ''
try {
    Save-MobileSettings ([pscustomobject]@{ Enabled = $true; Port = $port; Thumbprint = '' })
    Start-MobileServer
    $thumb = (Get-MobileSettings).Thumbprint
    $pin = Get-MobileFingerprint $script:Mobile.Cert
    function Call([string]$Method, [string]$Path, [string]$Token = '', [string]$Body = '', [string]$Pin = $pin) {
        $task = [MobileTestClient]::Send("https://127.0.0.1:$port$Path", $Method, $Token, $Body, $Pin)
        $deadline = (Get-Date).AddSeconds(25)
        while (-not $task.IsCompleted -and (Get-Date) -lt $deadline) { Invoke-MobileTick; Start-Sleep -Milliseconds 20 }
        $task.Result
    }
    Assert-Equal $true ((Call 'GET' '/info') -like '200 *"app":"ClaudeMaxxing"*') 'e2e: /info over TLS with the pinned certificate'
    Assert-Equal $true ((Call 'GET' '/info' '' '' ('00' * 32)) -like 'ERR *') 'e2e: another certificate fingerprint is refused by the client'
    Assert-Equal $true ((Call 'GET' '/state') -like '401 *') 'e2e: /state without a token'
    Start-MobilePairing
    $answer = Call 'POST' '/pair' '' ('{"code":"' + $script:Mobile.Pairing.Code + '","device":"e2e"}')
    Assert-Equal $true ($answer -like '200 *"token":*') 'e2e: pairing with the QR code'
    $token = ($answer.Substring(4) | ConvertFrom-Json).token
    Assert-Equal $true ((Call 'GET' '/nope' $token) -like '404 *') 'e2e: a token reaches the routes'
    Assert-Equal $true ((Call 'POST' '/pair' '' ('{"code":"x","device":"e2e"}')) -like '401 *') 'e2e: no second pairing without a new code'
    # The voice notes: the list, then one mp3 as base64, over the real server (a made-up history folder).
    $MobileVoiceDir = Join-Path $root 'history'
    $voiceId = '20261121-093453-400-3cd075fb-fe1c-4104-a081-3c1699aa6a6e'
    Write-JsonFile (Join-Path $MobileVoiceDir "$voiceId.json") ([ordered]@{ time = '2026-11-21T09:34:53'; session = '3cd075fb-fe1c-4104-a081-3c1699aa6a6e'; name = 'Ana'; text = 'Listo.' })
    [IO.File]::WriteAllBytes((Join-Path $MobileVoiceDir "$voiceId.mp3"), [byte[]](1, 2, 3))
    Assert-Equal $true ((Call 'GET' '/voices?after=' $token) -like "200 *`"voices`":``[{*`"id`":`"$voiceId`"*") 'e2e: /voices lists the spoken lines'
    Assert-Equal $true ((Call 'GET' "/voice?id=$voiceId" $token) -like '200 *"audio":"AQID"*') 'e2e: /voice sends the mp3'
    Assert-Equal $true ((Call 'GET' '/voices' '') -like '401 *') 'e2e: the voice notes need a paired phone'
    Assert-Equal $true ((Call 'GET' '/hosts' $token) -like '200 *"hosts":`[*') 'e2e: /hosts lists the addresses this PC has now'
    Assert-Equal $true ((Call 'GET' '/hosts' '') -like '401 *') 'e2e: the addresses need a paired phone'
    # A paired phone's requests share one connection, and each wakes the tray: here only its messages are pumped, no tick.
    function Wait-Pumped($Task) {
        $deadline = (Get-Date).AddSeconds(20)
        while (-not $Task.IsCompleted -and (Get-Date) -lt $deadline) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 1 }
        $Task.Result
    }
    $kept = (Wait-Pumped ([MobileTestClient]::Kept($port, '/voices', $token, 20))) -split ' '
    Assert-Equal '20 0' "$($kept[0]) $($kept[1])" 'e2e: 20 requests on one connection'
    Assert-Equal $true ([int]$kept[2] -lt 50) "e2e: an answer waits for no timer (median $($kept[2]) ms)"
    1..20 | ForEach-Object { Write-JsonFile (Join-Path $MobileVoiceDir ('20261121-0934{0:00}-400-long.json' -f $_)) ([ordered]@{ time = '2026-11-21T09:34:53'; session = 'long'; name = 'Ana'; text = ('Listo. ' * 20) })
        [IO.File]::WriteAllBytes((Join-Path $MobileVoiceDir ('20261121-0934{0:00}-400-long.mp3' -f $_)), [byte[]](1)) }
    Assert-Equal '2 2' ((((Wait-Pumped ([MobileTestClient]::Kept($port, '/voices', $token, 2))) -split ' ')[0..1]) -join ' ') 'e2e: a long answer goes compressed'
    Assert-Equal '1' ((Wait-Pumped ([MobileTestClient]::Kept($port, '/info', '', 2))) -split ' ')[0] 'e2e: an unpaired client keeps no connection'
    # Dictation written by TinyASR, with this PC's own models: skipped until something downloaded them.
    Assert-Equal $true ((Call 'GET' '/hear') -like '401 *') 'e2e: the PC hears only a paired phone'
    Assert-Equal $true ((Call 'POST' '/hear?id=0123456789abcdef&n=3&lang=es' $token) -like '410 *') 'e2e: a piece of a dictation the PC lost is refused'
    Assert-Equal $true ((Call 'POST' '/hear?id=..\x&n=0&lang=es' $token) -like '400 *') 'e2e: a dictation needs a proper id'
    function Get-MobileSessions { , @(@{ name = 'Mateo'; folder = 'web' }) }  # not this PC's own
    if ((Call 'GET' '/hear' $token) -like '200 *"es"*') {
        Add-Type -AssemblyName System.Speech
        $speaker = New-Object System.Speech.Synthesis.SpeechSynthesizer
        $spanish = @($speaker.GetInstalledVoices() | Where-Object { $_.Enabled -and $_.VoiceInfo.Culture.Name -like 'es-*' })[0]
        if ($spanish) { $speaker.SelectVoice($spanish.VoiceInfo.Name) }
        $wav = Join-Path $root 'voice.wav'
        $speaker.SetOutputToWaveFile($wav, (New-Object System.Speech.AudioFormat.SpeechAudioFormatInfo(16000, 'Sixteen', 'Mono')))
        $speaker.Speak($(if ($spanish) { 'Revisa la pantalla de login y corrige el color de los botones.' } else { 'Please check the login screen and fix the color of the buttons.' }))
        $speaker.Dispose()
        $env:CMX_VOICE = $(if ($spanish) { 'es' } else { 'en' }) + " $wav"
    } else { Write-Host 'skip e2e: dictation through the PC (TinyASR is not on this PC yet)' }
    if (Get-Command flutter -ErrorAction SilentlyContinue) {
        $env:CMX_SERVER = "$port $pin $token"
        $log = Join-Path $root 'flutter.log'
        $app = Start-Process cmd.exe -ArgumentList "/c flutter test test/server_test.dart > `"$log`" 2>&1" -WorkingDirectory (Join-Path $TrayRoot 'mobile') -WindowStyle Hidden -PassThru
        [void]$app.Handle  # or ExitCode comes back empty
        $deadline = (Get-Date).AddMinutes(3)
        while (-not $app.HasExited -and (Get-Date) -lt $deadline) { [System.Windows.Forms.Application]::DoEvents(); Invoke-MobileTick; Start-Sleep -Milliseconds 5 }
        $env:CMX_SERVER = $env:CMX_VOICE = $null
        if ($app.ExitCode -ne 0) { Get-Content -LiteralPath $log | Select-Object -Last 30 | Out-Host }
        Assert-Equal 0 $app.ExitCode "e2e: the app's own client (mobile\test\server_test.dart)"
    } else { Write-Host "skip e2e: the app's own client (no flutter in PATH)" }
    Get-ChildItem -LiteralPath $MobileVoiceDir -Filter '*-long.*' | Remove-Item
    # Files for the phone: sent as their bytes, not JSON, a marked one from its path and a section's from its provider.
    $note = Join-Path $root 'nota.txt'
    [IO.File]::WriteAllText($note, 'hola desde el PC')
    $marked = (Split-MobileFiles ([char]::ConvertFromUtf32(0x1F4CE) + " $note")).Files[0]
    Assert-Equal '200 hola desde el PC' (Call 'GET' "/file?id=$($marked.id)" $token) 'e2e: /file sends a marked file as it is'
    [void](MFile 'e2e-shot' 'Ventana' 'text/plain' { , [Text.Encoding]::ASCII.GetBytes('captura') })
    Assert-Equal '200 captura' (Call 'GET' '/file?id=e2e-shot' $token) 'e2e: /file sends what a section file provides'
    Assert-Equal $true ((Call 'GET' '/file?id=f-nope' $token) -like '404 *') 'e2e: /file refuses an id it never gave'
    Assert-Equal $true ((Call 'GET' "/file?id=$($marked.id)" '') -like '401 *') 'e2e: /file needs a paired phone'
    # The speakers, live: a frame arrives within a second even when nothing plays.
    $listen = [MobileTestClient]::Listen("https://127.0.0.1:$port/listen", $token, $pin)
    $deadline = (Get-Date).AddSeconds(10)
    while (-not $listen.IsCompleted -and (Get-Date) -lt $deadline) { Invoke-MobileTick; Start-Sleep -Milliseconds 20 }
    Assert-Equal '200 audio/L16; rate=48000; channels=2 4' $listen.Result 'e2e: /listen streams the speakers as PCM'
    $listen = [MobileTestClient]::Listen("https://127.0.0.1:$port/listen?codec=aac", $token, $pin)
    $deadline = (Get-Date).AddSeconds(10)
    while (-not $listen.IsCompleted -and (Get-Date) -lt $deadline) { Invoke-MobileTick; Start-Sleep -Milliseconds 20 }
    Assert-Equal '200 audio/aac 4' $listen.Result 'e2e: /listen?codec=aac streams the speakers as AAC'
    Assert-Equal $true ((Call 'GET' '/listen' '') -like '401 *') 'e2e: /listen needs a paired phone'
    $big = 'x' * (1024 * 1024 + 10)
    Assert-Equal $true ((Call 'POST' '/prompt' $token $big) -notlike '200 *') 'e2e: a body over 1 MB is refused'
} finally {
    Stop-MobileServer
    if ($thumb) { Remove-Item -LiteralPath "Cert:\CurrentUser\My\$thumb" -ErrorAction SilentlyContinue }
    if ($script:Failures -and (Test-Path -LiteralPath $MobileLogFile)) { Get-Content -LiteralPath $MobileLogFile | Select-Object -Last 15 | Out-Host }
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
if ($script:Failures) { Write-Host "$script:Failures failed" -ForegroundColor Red; exit 1 }
Write-Host 'all passed' -ForegroundColor Green
