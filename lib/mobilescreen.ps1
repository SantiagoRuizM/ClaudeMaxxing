# Pantalla on the phone: the PC's windows, and one of them as a JPEG, taken as the snipping tool takes it
# (ClaudeTray.SnipDesktop in lib\snip.cs: also where other windows cover it; not minimized ones).

$MobileScreenLabel = 'Pantalla'

# The section: each window a file (MFile, lib\mobile.ps1) that the phone's viewer opens and Actualizar takes again.
function Get-MobileScreenItems {
    $windows = @(Get-MobileWindows)
    if (-not $windows.Count) { return MText 'No hay ventanas abiertas en el PC (las minimizadas no se pueden ver).' }
    MCaption 'TOCA UNA VENTANA PARA VERLA'
    foreach ($w in $windows) { MFile "screen-$($w.id)" $w.title 'image/jpeg' ([scriptblock]::Create("Get-MobileWindowShot '$($w.id)'")) }
}

# The windows on screen now, the top one first: @{ id = <handle>; title }. Untitled ones are skipped: the phone picks by title.
function Get-MobileWindows {
    Initialize-SnipNative
    $titles = $null
    $handles = $null
    [void][ClaudeTray.SnipDesktop]::Windows([ref]$titles, [ref]$handles)
    for ($i = 0; $i -lt $handles.Count; $i++) {
        if ($titles[$i]) { [ordered]@{ id = [string]$handles[$i]; title = $titles[$i] } }
    }
}

# Window $Id as JPEG bytes, its longer side at most $MaxSide px; $null when it is gone or draws nothing. Only a handle
# the enumeration returns right now is captured: the id the phone sends back is never trusted as is.
function Get-MobileWindowShot([string]$Id, [int]$MaxSide = 1600) {
    if (-not @(Get-MobileWindows | Where-Object { $_.id -eq $Id }).Count) { return $null }
    $shot = [ClaudeTray.SnipDesktop]::CaptureWindow([long]$Id)
    if (-not $shot) { return $null }
    try {
        $scale = [Math]::Min(1.0, $MaxSide / [double][Math]::Max($shot.Width, $shot.Height))
        $small = New-Object System.Drawing.Bitmap ([Math]::Max(1, [int]($shot.Width * $scale))), ([Math]::Max(1, [int]($shot.Height * $scale)))
        try {
            $g = [System.Drawing.Graphics]::FromImage($small)
            try {
                $g.InterpolationMode = [System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $g.DrawImage($shot, 0, 0, $small.Width, $small.Height)
            } finally { $g.Dispose() }
            $jpeg = [System.Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
            $params = New-Object System.Drawing.Imaging.EncoderParameters 1
            $params.Param[0] = New-Object System.Drawing.Imaging.EncoderParameter ([System.Drawing.Imaging.Encoder]::Quality), ([long]80)
            $stream = New-Object System.IO.MemoryStream
            $small.Save($stream, $jpeg, $params)
            , $stream.ToArray()
        } finally { $small.Dispose() }
    } finally { $shot.Dispose() }
}
