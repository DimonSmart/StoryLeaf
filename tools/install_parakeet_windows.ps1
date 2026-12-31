# Explicit adult/developer installation; the application never downloads audio
# or a speech model. Run this once before opening StoryLeaf.
param([string]$Destination = (Join-Path $env:APPDATA 'com.dimonsmart/StoryLeaf/speech-models/parakeet-v3'))
$ErrorActionPreference = 'Stop'
$release = 'sherpa-onnx-nemo-parakeet-tdt-0.6b-v3-int8'
$uri = "https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models/$release.tar.bz2"
$sha = '45894326b0394a80b928be7f80dad937e94275acd0ebbd8de356c95f4d539f9d'
if (Test-Path -LiteralPath $Destination) { throw "Destination already exists: $Destination. Choose a new folder or remove an old incomplete model manually." }
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("storyleaf-model-" + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
try {
    $archive = Join-Path $work "$release.tar.bz2"
    Write-Host 'Downloading the local Parakeet TDT INT8 model (about 641 MiB extracted). No audio is uploaded.'
    curl.exe --fail --location --retry 2 $uri --output $archive
    if ($LASTEXITCODE -ne 0) { throw 'Model download failed' }
    if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $sha) { throw 'Model archive checksum does not match the reviewed release.' }
    tar.exe -xjf $archive -C $work
    if ($LASTEXITCODE -ne 0) { throw 'Model extraction failed' }
    $model = Join-Path $work $release
    foreach ($file in @('encoder.int8.onnx','encoder.int8.weights','decoder.int8.onnx','joiner.int8.onnx','tokens.txt')) {
        if (!(Test-Path -LiteralPath (Join-Path $model $file) -PathType Leaf)) { throw "Missing $file" }
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $Destination) | Out-Null
    Move-Item -LiteralPath $model -Destination $Destination
    Write-Host "Installed model: $Destination"
    Write-Host 'Restart StoryLeaf; open an English book and choose Start reading aloud.'
} finally {
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
