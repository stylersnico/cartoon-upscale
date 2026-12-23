<#
.SYNOPSIS
  Upscale old cartoons to 1080p: classic (Lanczos) or AI (Real-ESRGAN realesr-animevideov3 x2 via Video2X), then H.265 10-bit.

.DESCRIPTION
  - Input: one video file or a folder (recursive). The folder tree is kept in -OutputDir.
  - Square pixels on output: anamorphic SD sources (SAR != 1) are converted, 4:3 -> 1440x1080, wider -> wider.
  - AI mode first rebuilds a constant-frame-rate lossless copy of the video: SD/VFR sources with irregular
    timestamps would otherwise drift out of sync after Video2X (it renumbers frames at a fixed rate).
  - The declared frame rate is checked against frames / duration and corrected when it is wrong.
  - -PreHeight 540: for "fake HD" sources (SD blown up to 720p/1080p), scale down first, then AI x2 -> 1080.
  - Audio, subtitles and chapters are copied untouched (no re-encode). -AudioLanguage keeps one language only.
  - Resumable: finished files are skipped, a .part file is only renamed after the duration check passes.
  - The source is never modified or deleted.

.EXAMPLE
  .\upscale.ps1 -InputPath D:\videos -OutputDir D:\out -Mode AI
.EXAMPLE
  .\upscale.ps1 -InputPath .\fake-hd.mkv -OutputDir D:\out -Mode AI -PreHeight 540 -AudioLanguage fre
.EXAMPLE
  .\upscale.ps1 -InputPath D:\videos -OutputDir D:\out -Mode Classic -Encoder libx265
#>
param(
    [Parameter(Mandatory)] [string]$InputPath,
    [Parameter(Mandatory)] [string]$OutputDir,
    [ValidateSet('AI', 'Classic')] [string]$Mode = 'AI',
    [int]$Height = 1080,
    [int]$PreHeight = 0,
    [ValidateSet('hevc_nvenc', 'libx265')] [string]$Encoder = 'hevc_nvenc',
    [int]$Quality = 20,                       # NVENC -cq or x265 -crf
    [string]$AudioLanguage = '',              # e.g. fre, eng. Empty = keep every audio track
    [string]$Video2X = 'video2x',             # path to video2x(.exe) 6.x if not in PATH
    [int]$Gpu = 0,
    [string]$TempDir = (Join-Path ([IO.Path]::GetTempPath()) 'cartoon-upscale'),
    [string[]]$Extensions = @('.mkv', '.mp4', '.avi', '.m4v', '.mov', '.ts'),
    [int]$Limit = 0
)
$ErrorActionPreference = 'Continue'
New-Item -ItemType Directory -Force $TempDir, $OutputDir | Out-Null
$failLog = Join-Path $OutputDir '_failures.txt'

function Probe([string]$f, [string[]]$a) { & ffprobe -v error @a -of csv=p=0 $f }
function Ratio([string]$r) { $q = $r -split '/'; [double]$q[0] / $(if ($q.Count -gt 1 -and [double]$q[1]) { [double]$q[1] } else { 1 }) }
function Duration([string]$f) { $d = Probe $f @('-show_entries', 'format=duration'); if ($d) { [double]($d | Select-Object -First 1) } else { 0 } }
function StartOf([string]$f, [string]$sel) { $x = Probe $f @('-select_streams', $sel, '-show_entries', 'stream=start_time'); if ($x -and $x -ne 'N/A') { [double]($x | Select-Object -First 1) } else { 0 } }

$item = Get-Item -LiteralPath $InputPath
if ($item.PSIsContainer) {
    $root = $item.FullName.TrimEnd('\', '/')
    $files = Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object { $Extensions -contains $_.Extension.ToLower() } | Sort-Object FullName
} else { $root = $item.DirectoryName.TrimEnd('\', '/'); $files = @($item) }
if ($Limit) { $files = $files | Select-Object -First $Limit }

$n = 0; $total = @($files).Count
foreach ($f in $files) {
    $n++
    $rel = [IO.Path]::ChangeExtension($f.FullName.Substring($root.Length + 1), '.mkv')
    $out = Join-Path $OutputDir $rel; $part = "$out.part"
    if (Test-Path -LiteralPath $out) { continue }
    Write-Host "[$n/$total] $rel"
    New-Item -ItemType Directory -Force (Split-Path $out) | Out-Null
    $log = Join-Path $TempDir (($rel -replace '[\\/:*?"<>|]', '_') + '.log')
    $pre = Join-Path $TempDir 'pre.mkv'; $ai = Join-Path $TempDir 'ai.mkv'
    Remove-Item -LiteralPath $part, $pre, $ai -Force -ErrorAction SilentlyContinue

    # Display aspect -> target width at $Height, square pixels (4:3 -> 1440x1080)
    $p = (Probe $f.FullName @('-select_streams', 'v:0', '-show_entries', 'stream=width,height,sample_aspect_ratio') | Select-Object -First 1) -split ','
    $sar = 1.0; if ($p[2] -match '^(\d+):(\d+)$' -and [int]$matches[2]) { $sar = [double]$matches[1] / [double]$matches[2] }
    $tw = [int]([math]::Round([double]$p[0] * $sar / [double]$p[1] * $Height / 2) * 2)
    $w43 = [int]($Height * 4 / 3); if ($tw -gt $w43 -and $tw -le $w43 + 20) { $tw = $w43 }   # slightly-over-4:3 SD frames -> 4:3, narrower ones are pillarboxed
    $padW = [math]::Max($tw, $w43)

    # Real frame rate: the declared one is sometimes wrong (e.g. 23.976 declared, 25 in the timestamps)
    $rfr = ((Probe $f.FullName @('-select_streams', 'v:0', '-show_entries', 'stream=r_frame_rate')) | Select-Object -First 1).Trim()
    $frames = [double]((Probe $f.FullName @('-select_streams', 'v:0', '-count_packets', '-show_entries', 'stream=nb_read_packets')) | Select-Object -First 1)
    $dSrc = Duration $f.FullName
    if ($dSrc -gt 0 -and $frames -gt 0 -and [math]::Abs($frames / $dSrc - (Ratio $rfr)) / (Ratio $rfr) -gt 0.02) {
        $real = $frames / $dSrc
        $rfr = @('24000/1001', '24', '25', '30000/1001', '30', '50', '60000/1001') | Sort-Object { [math]::Abs($real - (Ratio $_)) } | Select-Object -First 1
        Add-Content $log "declared frame rate corrected to $rfr (measured $([math]::Round($real, 3)))"
    }
    $dVideo = $frames / (Ratio $rfr)   # video track length: on some sources the audio runs 1-3 s longer than the picture

    $scale = "scale=${tw}:${Height}:flags=lanczos,setsar=1,pad=${padW}:${Height}:(ow-iw)/2:0"
    if ($Mode -eq 'AI') {
        # 1) constant frame rate, optional pre-downscale, lossless
        $vf = "fps=$rfr"; if ($PreHeight) { $vf += ",scale=-2:${PreHeight}:flags=lanczos" }
        & ffmpeg -v error -y -i $f.FullName -map 0:v:0 -vf $vf -c:v ffv1 $pre
        # 2) Real-ESRGAN x2. Video2X sometimes stops silently (two jobs on one GPU): up to 3 tries, checked on duration
        for ($try = 1; $try -le 3; $try++) {
            Remove-Item -LiteralPath $ai -Force -ErrorAction SilentlyContinue
            & $Video2X -i $pre -o $ai -p realesrgan --realesrgan-model realesr-animevideov3 -s 2 -d $Gpu -c ffv1 `
                --no-copy-streams --no-progress --log-level warn *>> $log
            $dAi = if (Test-Path -LiteralPath $ai) { Duration $ai } else { 0 }
            if ([math]::Abs($dVideo - $dAi) -lt 1) { break }
            Add-Content $log "--- AI try $try failed ($dAi s instead of $dVideo s)"
        }
        Remove-Item -LiteralPath $pre -Force -ErrorAction SilentlyContinue
        if ([math]::Abs($dVideo - $dAi) -ge 1) { Write-Warning "AI failed: $rel (see $log)"; Add-Content $failLog $f.FullName; continue }
        $vin = $ai; $vfOut = $scale
    } else { $vin = $f.FullName; $vfOut = "fps=$rfr,$scale" }

    # 3) final encode; audio/subs/chapters copied from the source with the same audio/video offset
    $amap = @('-map', '1:a?')
    if ($AudioLanguage) {
        $langs = @(Probe $f.FullName @('-select_streams', 'a', '-show_entries', 'stream_tags=language'))
        $ia = [array]::IndexOf([string[]]$langs, $AudioLanguage); if ($ia -lt 0) { $ia = 0 }   # fallback: first track
        $amap = @('-map', "1:a:$ia?")
    }
    # keep the source audio/video offset: delay whichever stream started later (the AI copy always starts at 0)
    $diff = (StartOf $f.FullName 'a:0') - (StartOf $f.FullName 'v:0'); $aoff = [math]::Max(0.0, $diff); $voff = [math]::Max(0.0, -$diff)   # 0.0, not 0: [math]::Max(0, 0.056) picks the int overload and returns 0
    if ($Mode -eq 'Classic') { $voff = 0; $aoff = 0 }   # same file twice: timestamps already line up
    if ($voff -gt 0) { $vfOut = "setpts=PTS+$(('{0:0.000}' -f $voff).Replace(',', '.'))/TB,$vfOut" }   # -itsoffset would be cancelled by ffmpeg's start-time normalisation
    $venc = if ($Encoder -eq 'hevc_nvenc') { @('-c:v', 'hevc_nvenc', '-preset', 'p7', '-tune', 'hq', '-profile:v', 'main10', '-pix_fmt', 'p010le', '-rc', 'vbr', '-cq', $Quality, '-b:v', '0') }
            else { @('-c:v', 'libx265', '-preset', 'slow', '-crf', $Quality, '-pix_fmt', 'yuv420p10le') }
    Add-Content $log "final pass: start diff $diff s, video filter $vfOut, audio delay $aoff s"
    & ffmpeg -v error -y -i $vin -itsoffset ('{0:0.000}' -f $aoff).Replace(',', '.') -i $f.FullName `
        -map 0:v:0 @amap -map '1:s?' -map_chapters 1 -map_metadata 1 -vf $vfOut @venc -c:a copy -c:s copy -f matroska $part 2>> $log
    Remove-Item -LiteralPath $ai -Force -ErrorAction SilentlyContinue

    # 4) check: same length as the source file or its video track (a dropped audio track can be longer), +-1 s
    $dOut = if (Test-Path -LiteralPath $part) { Duration $part } else { 0 }
    if ([math]::Abs($dSrc - $dOut) -lt 1 -or [math]::Abs($dVideo - $dOut) -lt 1) { Move-Item -LiteralPath $part -Destination $out }
    else { Write-Warning "Encode failed: $rel (source $dSrc s, output $dOut s, see $log)"; Add-Content $failLog $f.FullName }
}
Write-Host 'Done.'
