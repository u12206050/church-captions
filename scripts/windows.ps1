# Builds dist\ChurchCaptions\ChurchCaptions.exe on 64-bit Windows 10 or 11.
# Needs Blood 0.0.28 (https://blood-lang.org), LLVM (clang and lld-link), and Visual Studio Build
# Tools with the C++ desktop workload. Run it from the x64 Native Tools prompt:
#   powershell -ExecutionPolicy Bypass -File scripts\windows.ps1
# Add "norwegian" or "both" at the end for Norwegian speech. English is the default.
param([ValidateSet('english', 'norwegian', 'both')][string]$Speech = 'english')
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-Location (Join-Path $PSScriptRoot '..')
if (-not (Get-Command blood -ErrorAction SilentlyContinue)) { throw 'Install Blood 0.0.28 first: https://blood-lang.org' }
$data = Join-Path $env:LOCALAPPDATA 'ChurchCaptions'
New-Item -ItemType Directory -Force (Join-Path $data 'models'), (Join-Path $data 'bibles') | Out-Null

function Get-Checked($url, $file, $sha) {
    if ((Test-Path $file) -and (Get-FileHash $file -Algorithm SHA256).Hash -eq $sha) { Write-Host "ok        $(Split-Path $file -Leaf)"; return }
    Write-Host "fetching  $(Split-Path $file -Leaf)"
    Invoke-WebRequest -UseBasicParsing $url -OutFile "$file.part"
    if ((Get-FileHash "$file.part" -Algorithm SHA256).Hash -ne $sha) { Remove-Item "$file.part"; throw "The download of $(Split-Path $file -Leaf) was damaged. Please run this again." }
    Move-Item -Force "$file.part" $file
}
$hub = 'https://huggingface.co/handy-computer'
$models = @('Nemotron-3-Diarization-Q8_0.gguf', 'silero-vad-v6.2-F32.gguf')
if ($Speech -ne 'norwegian') { $models += 'cohere-transcribe-2.0-nano-Q8_0.gguf' }
if ($Speech -ne 'english') { $models += 'pianissimo-no-Q4_K_M.gguf' }
$models = $models | ForEach-Object { Join-Path $data "models\$_" }
if ($Speech -ne 'norwegian') { Get-Checked "$hub/cohere-transcribe-2.0-nano-gguf/resolve/e964315c3683c5c767418452ccce0819f455ac11/cohere-transcribe-2.0-nano-Q8_0.gguf" (Join-Path $data 'models\cohere-transcribe-2.0-nano-Q8_0.gguf') '2afb16bce03e75f2c25aefc3dbc0eaba8734a98a6ddb3bba50147d6b6fcbcd89' }
if ($Speech -ne 'english') { Get-Checked 'https://huggingface.co/KlangAI/pianissimo-no-gguf/resolve/5ed9d63ae367a4e9d8e0136452d63882c1bbecf8/pianissimo-no-Q4_K_M.gguf' (Join-Path $data 'models\pianissimo-no-Q4_K_M.gguf') '108cfbfc3f4b5b716f965f0e396e0ab9e9d9bc93b23f5c1f2a4f4cf90c933fb4' }
Get-Checked "$hub/Nemotron-3-Diarization-gguf/resolve/dfb4385f5adcd8a108821404b787dbf3835b4590/Nemotron-3-Diarization-Q8_0.gguf" (Join-Path $data 'models\Nemotron-3-Diarization-Q8_0.gguf') '8bb6dbb3de10c94f2b413e83e0219f6a7c4a86e3a9be3074e2b46e17b9770028'
Get-Checked "$hub/silero-vad-v6.2-gguf/resolve/a9b2d61c20ae4ddf3644edb34969e8185a485448/silero-vad-v6.2-F32.gguf" (Join-Path $data 'models\silero-vad-v6.2-F32.gguf') '0d871a800c420fdd5d1b17a3aea4296d1c39608f0ff4a9295eb76457eb1c88e6'
$archive = Join-Path $data 'engine-windows.tar.gz'
Get-Checked 'https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/transcribe-native-0.6.0-windows-x86_64-cpu-vulkan.tar.gz' $archive 'd30604227513b5b6545544940806379b5d4e2349efd47265d4db6611cdab453f'

# Cloudflare's own build of cloudflared, for links that work everywhere. Take a newer one at least once a year.
$tunnel = Join-Path $data 'cloudflared.exe'
Get-Checked 'https://github.com/cloudflare/cloudflared/releases/download/2026.12.2/cloudflared-windows-amd64.exe' $tunnel '6957105acaf646bd45a85f651057bde93738a7124dc41d6324f8abfe530a7264'

# Everything goes into one folder, so it can be copied to a computer that has none of these tools.
$out = 'dist\ChurchCaptions'
New-Item -ItemType Directory -Force "$out\engine", "$out\bibles", "$out\models" | Out-Null
tar -xzf $archive -C "$out\engine" --strip-components 1
if ($LASTEXITCODE -ne 0) { throw 'Could not unpack the speech engine.' }
Copy-Item -Force assets\bibles\*.txt "$out\bibles"
Copy-Item -Force assets\viewer.html, assets\subtitles.html $out
Copy-Item -Force LICENSE.md, PAID-LICENCE.md, LICENCES.md, assets\cloudflared-licence.txt $out
Copy-Item -Force $tunnel $out
Copy-Item -Force $models "$out\models"
# Microsoft's C runtime, which a clean Windows may not have.
if ($env:VCToolsRedistDir) { Copy-Item -Force (Join-Path $env:VCToolsRedistDir 'x64\Microsoft.VC*.CRT\*.dll') $out } else { Write-Warning 'Not in the x64 Native Tools prompt, so the C runtime is not put in the folder.' }
blood build captions.main.main -o "$out\ChurchCaptions.exe"
if ($LASTEXITCODE -ne 0) { throw 'The build did not finish.' }
Write-Host "Built $out\ChurchCaptions.exe"
