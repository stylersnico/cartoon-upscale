# cartoon-upscale

Upscale old cartoons (SD or "fake HD" sources) to 1080p, either with a classic Lanczos resize or with AI (**Real-ESRGAN `realesr-animevideov3` x2** through [Video2X](https://github.com/k4yt3x/video2x)), then encode to H.265 10-bit without touching the audio.

I used these scripts to upscale a few hundred animated shorts and more than a thousand TV cartoon episodes for my own media server. The model was picked to stay **as close as possible to the original**: no invented detail, no "vector art" look, grain and line work kept.

## Demos (public-domain works)

Left: classic upscale (bicubic). Right: AI upscale. Both start from the same original SD file (720x576).

The animations show the centre of the 1440x1080 output at 1:1 pixels (no resize), so what you see is what the player shows.

| **The Skeleton Dance** (1929), black and white | **The Cookie Carnival** (1935), colour |
|---|---|
| ![The Skeleton Dance, classic vs AI upscale](demos/the-skeleton-dance-1929.gif) | ![The Cookie Carnival, classic vs AI upscale](demos/the-cookie-carnival-1935.gif) |

Demo plates (full frames side by side, then a 2x zoom on the centre):

[![The Skeleton Dance, demo plate](demos/the-skeleton-dance-1929.png)](demos/the-skeleton-dance-1929.png)

[![The Cookie Carnival, demo plate](demos/the-cookie-carnival-1935.png)](demos/the-cookie-carnival-1935.png)

10-second split-screen videos (H.264, 1440x1080, no audio, under 10 MB): [The Skeleton Dance](demos/the-skeleton-dance-1929.mp4) · [The Cookie Carnival](demos/the-cookie-carnival-1935.mp4).

## Installation

Tested on Windows 11 with an NVIDIA RTX 5080. What you need:

- [FFmpeg](https://ffmpeg.org/) with ffprobe.
- [Video2X 6.x](https://github.com/k4yt3x/video2x/releases) for `-Mode AI`. It runs on any Vulkan GPU (NVIDIA, AMD, Intel) and ships with the Real-ESRGAN models: nothing else to download.
- PowerShell 5.1 (already in Windows) or PowerShell 7.
- An up-to-date graphics driver. NVIDIA cards encode with `hevc_nvenc`; for anything else, add `-Encoder libx265` to the commands.

**1. Git, FFmpeg and the Visual C++ runtime** (in PowerShell):

```powershell
winget install --id Git.Git -e
winget install --id Gyan.FFmpeg -e
winget install --id Microsoft.VCRedist.2015+.x64 -e
```

**2. Video2X** (188 MB), extracted to `C:\video2x` and added to your user `PATH`:

```powershell
$ProgressPreference = 'SilentlyContinue'
Invoke-WebRequest -Uri https://github.com/k4yt3x/video2x/releases/download/6.4.0/video2x-windows-amd64.zip -OutFile "$env:TEMP\video2x.zip" -UseBasicParsing
Expand-Archive -Path "$env:TEMP\video2x.zip" -DestinationPath C:\video2x
[Environment]::SetEnvironmentVariable('Path', [Environment]::GetEnvironmentVariable('Path', 'User') + ';C:\video2x', 'User')
```

`$ProgressPreference` hides the progress bar, which makes downloads very slow in PowerShell 5.1.

**3. Close PowerShell, open a new window** (so it sees the new `PATH`), then check:

```powershell
ffmpeg -version
video2x --version
video2x --list-devices
```

The last command lists your GPUs. If the right one is not number 0, pass its number to `upscale.ps1` with `-Gpu`.

**4. The scripts:**

```powershell
git clone https://github.com/stylersnico/cartoon-upscale.git
Set-Location cartoon-upscale
Set-ExecutionPolicy -Scope Process Bypass
```

The last line allows scripts in this window only: run it again in each new window, or your system may refuse to start them.

**5. Check that everything works** with the two sample films (430 MB):

```powershell
$ProgressPreference = 'SilentlyContinue'
New-Item -ItemType Directory -Force originals
Invoke-WebRequest -Uri https://github.com/stylersnico/cartoon-upscale/releases/download/originals/the-skeleton-dance-1929-original.mkv -OutFile originals\the-skeleton-dance-1929-original.mkv -UseBasicParsing
Invoke-WebRequest -Uri https://github.com/stylersnico/cartoon-upscale/releases/download/originals/the-cookie-carnival-1935-original.mkv -OutFile originals\the-cookie-carnival-1935-original.mkv -UseBasicParsing
.\example.ps1
```

Without an NVIDIA card, run `.\example.ps1 -Encoder libx265`. The comparisons land in `example\compare\` and should look like the demos above.

On Linux, Video2X ships as an AppImage and PowerShell 7 can run the scripts, but I have not tested it.
## Usage

```powershell
# AI upscale of a whole folder (tree kept), every audio track copied
.\upscale.ps1 -InputPath D:\videos -OutputDir D:\out -Mode AI

# "Fake HD" source (SD blown up to 720p/1080p): back to 540 lines first, then AI x2 -> 1080p
.\upscale.ps1 -InputPath .\episode.mkv -OutputDir D:\out -Mode AI -PreHeight 540

# Keep one audio language only (ISO 639-2 code as in the file: fre, eng, ger...)
.\upscale.ps1 -InputPath D:\videos -OutputDir D:\out -Mode AI -AudioLanguage fre

# Classic upscale (Lanczos), CPU encoder
.\upscale.ps1 -InputPath D:\videos -OutputDir D:\out -Mode Classic -Encoder libx265

# Before/after demo: 10 s split-screen MP4 (no audio), a GIF of the centre at 1:1 and a demo plate (PNG)
.\compare.ps1 -Before .\videos\short.mkv -After .\out\short.mkv -Start 20 -Name my-demo -Title "My short (1929)"

# Black-and-white film: grey palette for a much smaller GIF, starting 4 s into the demo
.\compare.ps1 -Before .\videos\short.mkv -After .\out\short.mkv -Start 20 -Name my-demo -GifStart 4 -GifGray -GifColors 32
```

| Parameter | Default | |
|---|---|---|
| `-Mode` | `AI` | `AI` (Real-ESRGAN x2 then resize) or `Classic` (Lanczos only) |
| `-Height` | `1080` | output height, width follows the display aspect ratio |
| `-PreHeight` | `0` | scale down before the AI pass (fake-HD sources) |
| `-Encoder` | `hevc_nvenc` | or `libx265` |
| `-Quality` | `20` | NVENC `-cq` or x265 `-crf` |
| `-AudioLanguage` | all tracks | keep this language only (falls back to the first track) |
| `-Gpu` | `0` | Video2X GPU index |
| `-TempDir` | system temp | lossless intermediates go here (several GB per episode) |

`compare.ps1` keeps each demo MP4 under 9.5 MB (`-MaxMB`, two-pass re-encode only when needed), so it can be dropped into a GitHub README, issue or PR, where uploaded videos are limited to 10 MB on a free plan. `-MaxMB 0` turns the cap off.

The output is resumable: finished files are skipped and a `.part` file is only renamed once its duration matches the source. Failures go to `_failures.txt` in the output folder, details in the per-file log in `-TempDir`. Sources are never modified.

## Reproduce the demos

Step 5 of the [installation](#installation) runs the whole test. The two files of the [originals release](../../releases/tag/originals), one black and white and one in colour, are the original SD files (720x576) re-encoded to x265 at their original resolution and pixel aspect ratio, with no crop, deinterlacing or filter, and the original soundtrack only. Opening and closing title cards are not included.

For each film, a 16-second clip is cut without re-encoding, upscaled in `Classic` and `AI` mode, then compared. Results land in `example\compare\` (MP4, GIF and PNG plate): they are the files in `demos\`.

## What the script takes care of

These are the problems I hit on real sources. Each one is handled in `upscale.ps1`:

- **Non-square pixels.** SD video is often stored as 720x576 or 704x576 with a pixel aspect ratio. The output uses square pixels at the right display shape (4:3 -> 1440x1080, narrower frames are pillarboxed instead of stretched).
- **Irregular timestamps.** Some sources have extra or missing frames at splices (variable frame rate). Video2X renumbers frames at a fixed rate, so the picture slowly drifts away from the sound. The AI pass therefore starts from a lossless constant-frame-rate copy.
- **Wrong declared frame rate.** One source declared 23.976 fps while its timestamps ran at 25. The real rate (frames / duration) is measured and the nearest standard rate is used.
- **Audio longer than the picture.** On some sources the audio runs 1-3 s past the last frame. Checks use the video track length, not just the file length.
- **Video starting after the audio.** The offset between the first audio and video timestamps is kept (the AI copy always starts at 0).
- **Video2X stopping silently** when two jobs share one GPU: each AI pass is checked on its duration and retried up to 3 times.
- **Fake HD.** Sources already upscaled with a plain resize have no real detail at 720p/1080p. Going back to 540 lines first (`-PreHeight 540`) gives the model a frame it understands, and x2 lands directly on 1080p.

## Model choice

I compared `realesr-animevideov3` with Real-CUGAN on black-and-white and colour shorts. Real-CUGAN was too smooth and looked "vectorised" on the black-and-white ones. `realesr-animevideov3` cleans the lines and compression noise while keeping the drawing as it was.

For scale: a 12-second SD clip takes 23 s end to end in AI mode on an RTX 5080. Lossless intermediates (FFV1) need several GB of free space for a full episode.

## Copyright

The demos and the original files only use works that are in the **public domain in the United States**: published before 1931, or published before 1964 without a copyright renewal. They were also chosen so that no character, logo or title card covered by a trademark appears in them.

In the **European Union**, works from outside the EU benefit from the "rule of the shorter term" (Term Directive, article 7): a US work whose protection has expired in the United States is generally in the public domain in EU countries too. Some countries have exceptions (Germany, for instance, does not apply it to US works), and countries outside the EU may protect these works longer.

This is general information, not legal advice: check the rules of your own country before reusing these files.

## License

Scripts: [MIT](LICENSE).
