<#
.SYNOPSIS
  Before/after demo of an upscale: split-screen video (10 s max, no audio), an animated GIF of the centre at 1:1
  pixels, and a demo plate (title band, full frames side by side, 2x zoom on the centre).

.DESCRIPTION
  Left half: the source with a classic upscale (bicubic) to the output size. Right half: the upscaled file.
  Both sides use the same square-pixel geometry as upscale.ps1, so nothing is stretched.
  Outputs in -OutDir: <Name>.mp4, <Name>.gif (plays inline on GitHub), <Name>.png (demo plate).

.EXAMPLE
  .\compare.ps1 -Before src.mkv -After out.mkv -Start 20 -Name skeleton-dance -Title "The Skeleton Dance (1929)"
#>
param(
    [Parameter(Mandatory)] [string]$Before,
    [Parameter(Mandatory)] [string]$After,
    [Parameter(Mandatory)] [double]$Start,           # seconds
    [Parameter(Mandatory)] [string]$Name,            # output base name
    [string]$Title = '',
    [double]$Seconds = 10,
    [double]$StillAt = 3,                            # still frame, seconds after -Start
    [string]$LeftLabel = 'Classic upscale (bicubic)',
    [string]$RightLabel = 'AI upscale (Real-ESRGAN)',
    [string]$Subtitle = '',
    [double]$MaxMB = 9.5,                            # MP4 size cap (GitHub: 10 MB per uploaded video on a free plan); 0 = no cap                          # second line of the plate title band, e.g. the source and model
    [double]$GifStart = 0,                           # GIF start, seconds into the demo video
    [double]$GifSeconds = 4,
    [int]$GifFps = 10,
    [int]$GifColors = 128,
    [switch]$GifGray,                                # black-and-white film: grey palette, much smaller GIF
    [string]$OutDir = (Join-Path $PSScriptRoot 'demos'),
    [string]$Font = ''
)
if ($Seconds -gt 10) { $Seconds = 10 }
New-Item -ItemType Directory -Force $OutDir | Out-Null
if (-not $Font) { $Font = @('C:/Windows/Fonts/arialbd.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/System/Library/Fonts/Supplemental/Arial Bold.ttf') | Where-Object { Test-Path $_ } | Select-Object -First 1 }
$ff = $Font -replace ':', '\:'
function Label([string]$t, [string]$x) { "drawtext=fontfile='$ff':text='$($t -replace "'", "’" -replace ':', '\:')':x=${x}:y=20:fontsize=34:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=10" }

$o = (& ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 $After | Select-Object -First 1) -split ','
$W = [int]$o[0]; $H = [int]$o[1]
$p = (& ffprobe -v error -select_streams v:0 -show_entries stream=width,height,sample_aspect_ratio -of csv=p=0 $Before | Select-Object -First 1) -split ','
$sar = 1.0; if ($p[2] -match '^(\d+):(\d+)$' -and [int]$matches[2]) { $sar = [double]$matches[1] / [double]$matches[2] }
$tw = [int]([math]::Round([double]$p[0] * $sar / [double]$p[1] * $H / 2) * 2); $w43 = [int]($H * 4 / 3); if ($tw -gt $w43 -and $tw -le $w43 + 20) { $tw = $w43 }; $tw = [math]::Min($tw, $W)   # same rule as upscale.ps1
$classic = "scale=${tw}:${H}:flags=bicubic,setsar=1,pad=${W}:${H}:(ow-iw)/2:0"
$half = [int]($W / 2)
function VStart([string]$f) { $x = & ffprobe -v error -select_streams v:0 -show_entries stream=start_time -of csv=p=0 $f | Select-Object -First 1; if ($x -and $x -ne 'N/A') { [double]$x } else { 0 } }
# seek each file relative to its own first video frame (a source whose video starts after its audio would be off by a frame)
function SS([string]$f, [double]$at) { ('{0:0.000}' -f ($at + (VStart $f))).Replace(',', '.') }
$t = ('{0:0.000}' -f $Seconds).Replace(',', '.')

# Split-screen video
$fc = "[0:v]$classic,crop=${half}:${H}:0:0,$(Label $LeftLabel 20)[l];" +
      "[1:v]crop=${half}:${H}:${half}:0,$(Label $RightLabel 'w-tw-20')[r];" +
      "[l][r]hstack,drawbox=x=$($half - 2):y=0:w=4:h=ih:color=white:t=fill" +
      $(if ($Title) { ",drawtext=fontfile='$ff':text='$($Title -replace ':', '\:')':x=(w-tw)/2:y=h-60:fontsize=28:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=8" } else { '' }) +
      ",setpts=PTS-STARTPTS[v]"
$mp4 = Join-Path $OutDir "$Name.mp4"
& ffmpeg -v error -y -ss (SS $Before $Start) -i $Before -ss (SS $After $Start) -i $After -filter_complex $fc -map '[v]' -an -t $t -map_metadata -1 -map_chapters -1 `
    -c:v libx264 -preset slow -crf 18 -pix_fmt yuv420p -movflags +faststart $mp4
if ($MaxMB -gt 0 -and (Get-Item -LiteralPath $mp4).Length -gt $MaxMB * 1MB) {
    # too big: two-pass re-encode of that clip at the bitrate that fits (3 % kept for the container)
    $dur = [double]::Parse((& ffprobe -v error -show_entries format=duration -of csv=p=0 $mp4), [Globalization.CultureInfo]::InvariantCulture)
    $kbps = [int]($MaxMB * 1MB * 8 * 0.97 / $dur / 1000)
    $hq = "$mp4.hq.mp4"; Move-Item -LiteralPath $mp4 $hq -Force
    $plog = Join-Path ([IO.Path]::GetTempPath()) "compare-$Name"
    & ffmpeg -v error -y -i $hq -c:v libx264 -preset slow -b:v "${kbps}k" -pass 1 -passlogfile $plog -an -f null -
    & ffmpeg -v error -y -i $hq -c:v libx264 -preset slow -b:v "${kbps}k" -pass 2 -passlogfile $plog -pix_fmt yuv420p -an -movflags +faststart $mp4
    Get-ChildItem ([IO.Path]::GetTempPath()) -Filter "compare-$Name*" | Remove-Item -Force -ErrorAction SilentlyContinue
}

# GIF: the centre of the split-screen video at 1:1 pixels (half width, half height), so the difference stays visible
# at README size. One palette for the whole clip, no dithering (film grain makes dithered GIFs huge).
$gw = [int]($W / 2); $gh = [int]($H / 2)
function GLabel([string]$t, [string]$x) { "drawtext=fontfile='$ff':text='$($t -replace "'", "’" -replace ':', '\:')':x=${x}:y=12:fontsize=22:fontcolor=white:box=1:boxcolor=black@0.6:boxborderw=6" }
$gs = ('{0:0.000}' -f $GifStart).Replace(',', '.'); $g = ('{0:0.000}' -f [math]::Min($GifSeconds, $Seconds - $GifStart)).Replace(',', '.')
$gray = if ($GifGray) { 'format=gray,format=rgb24,' } else { '' }
$gsrc = if (Test-Path -LiteralPath "$mp4.hq.mp4") { "$mp4.hq.mp4" } else { $mp4 }   # GIF from the uncapped clip
& ffmpeg -v error -y -ss $gs -t $g -i $gsrc -filter_complex `
    "[0:v]fps=$GifFps,crop=${gw}:${gh}:(iw-${gw})/2:(ih-${gh})/2,$gray$(GLabel $LeftLabel 12),$(GLabel $RightLabel 'w-tw-12'),split[a][b];[a]palettegen=max_colors=${GifColors}:stats_mode=diff[p];[b][p]paletteuse=dither=none:diff_mode=rectangle" `
    -loop 0 (Join-Path $OutDir "$Name.gif")
Remove-Item -LiteralPath "$mp4.hq.mp4" -Force -ErrorAction SilentlyContinue

# Still: full frames side by side, then a 2x zoom on the centre
$sa = $Start + $StillAt
$zw = [int]($W / 3); $zh = [int]($H / 3)
$fcs = "[0:v]$classic,split[a1][a2];[1:v]split[b1][b2];" +
       "[a1]scale=$half`:-2,$(Label $LeftLabel 20)[A];[b1]scale=$half`:-2,$(Label $RightLabel 20)[B];" +
       "[a2]crop=${zw}:${zh}:(iw-${zw})/2:(ih-${zh})/2,scale=$half`:-2:flags=neighbor,$(Label 'Zoom x2' 20)[C];" +
       "[b2]crop=${zw}:${zh}:(iw-${zw})/2:(ih-${zh})/2,scale=$half`:-2:flags=neighbor,$(Label 'Zoom x2' 20)[D];" +
       "[A][B]hstack[top];[C][D]hstack[bot];[top][bot]vstack"
if ($Title -or $Subtitle) {
    # title band above the plate
    $fcs += ",pad=iw:ih+110:0:110:color=0x1e1e1e"
    if ($Title) { $fcs += ",drawtext=fontfile='$ff':text='$($Title -replace "'", "’" -replace ':', '\:')':x=(w-tw)/2:y=18:fontsize=40:fontcolor=white" }
    if ($Subtitle) { $fcs += ",drawtext=fontfile='$ff':text='$($Subtitle -replace "'", "’" -replace ':', '\:')':x=(w-tw)/2:y=70:fontsize=24:fontcolor=0xcccccc" }
}
& ffmpeg -v error -y -ss (SS $Before $sa) -i $Before -ss (SS $After $sa) -i $After -filter_complex $fcs -frames:v 1 (Join-Path $OutDir "$Name.png")
Get-ChildItem $OutDir -Filter "$Name.*" | Select-Object Name, @{ n = 'MB'; e = { [math]::Round($_.Length / 1MB, 1) } }
