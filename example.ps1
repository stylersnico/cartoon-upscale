<#
.SYNOPSIS
  Reproduce the demos: take the two public-domain original files (black and white + colour), run the classic and
  the AI upscale, then build the before/after comparisons.

.DESCRIPTION
  Download the two original files from the repository's "originals" release into .\originals\ first:
  - the-skeleton-dance-1929-original.mkv   (black and white, 720x576)
  - the-cookie-carnival-1935-original.mkv  (colour, 720x576)
  They are re-encoded to x265 at their original resolution and pixel aspect ratio, with no other processing,
  original soundtrack only. Opening and closing title cards are not included.

  For each film, a 16-second clip is cut without re-encoding, upscaled in Classic and AI mode, then compared.
  Output in -WorkDir: input clips, classic and AI results, and the comparison MP4/PNG files.

.EXAMPLE
  .\example.ps1
.EXAMPLE
  .\example.ps1 -Video2X C:\tools\video2x\video2x.exe -Encoder libx265
#>
param(
    [string]$WorkDir = (Join-Path $PSScriptRoot 'example'),
    [string]$Originals = (Join-Path $PSScriptRoot 'originals'),
    [string]$Video2X = 'video2x',
    [ValidateSet('hevc_nvenc', 'libx265')] [string]$Encoder = 'hevc_nvenc'
)
$ErrorActionPreference = 'Stop'
$films = @(
    @{ Name = 'the-skeleton-dance-1929';  Title = 'The Skeleton Dance (1929)';  File = 'the-skeleton-dance-1929-original.mkv';  Start = 272; Gif = @{ GifStart = 4; GifGray = $true; GifColors = 32 } },
    @{ Name = 'the-cookie-carnival-1935'; Title = 'The Cookie Carnival (1935)'; File = 'the-cookie-carnival-1935-original.mkv'; Start = 138; Gif = @{ GifStart = 0 } }
)

$in = Join-Path $WorkDir 'input'; New-Item -ItemType Directory -Force $in | Out-Null
foreach ($f in $films) {
    $src = Join-Path $Originals $f.File
    if (-not (Test-Path -LiteralPath $src)) { Write-Warning "missing $src (download it from the originals release)"; continue }
    $clip = Join-Path $in "$($f.Name).mkv"
    if (-not (Test-Path -LiteralPath $clip)) {
        Write-Host "clip: $($f.Name)"
        # 16 s around the 10 s demo window, stream copy (no re-encode)
        & ffmpeg -v error -y -ss ($f.Start - 2) -i $src -t 16 -map 0:v:0 -map '0:a?' -c copy $clip
    }
    foreach ($mode in 'Classic', 'AI') {
        & (Join-Path $PSScriptRoot 'upscale.ps1') -InputPath $clip -OutputDir (Join-Path $WorkDir $mode.ToLower()) `
            -Mode $mode -Encoder $Encoder -Video2X $Video2X
    }
    $gif = $f.Gif
    & (Join-Path $PSScriptRoot 'compare.ps1') -Before $clip -After (Join-Path $WorkDir "ai\$($f.Name).mkv") -Start 2 `
        -Name $f.Name -Title $f.Title -Subtitle 'Original SD 720x576  >  1440x1080   -   Real-ESRGAN realesr-animevideov3 x2' -OutDir (Join-Path $WorkDir 'compare') @gif | Out-Null
}
Write-Host "Done. Comparisons in $(Join-Path $WorkDir 'compare')"
