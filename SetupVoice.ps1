param([string]$OllamaExecutable)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
$ollama = Get-Command ollama.exe -ErrorAction SilentlyContinue
$ollamaPath = if ($OllamaExecutable) { $OllamaExecutable } elseif ($ollama) { $ollama.Source } else {
    Join-Path $env:LOCALAPPDATA 'Programs\Ollama\ollama.exe'
}
if (!(Test-Path -LiteralPath $ollamaPath)) {
    throw 'Install Ollama from https://ollama.com/download/windows and open it, then run Setup Voice again.'
}
$env:UV_PYTHON_INSTALL_DIR = Join-Path $PSScriptRoot '.runtime\python'
$env:UV_CACHE_DIR = Join-Path $PSScriptRoot '.runtime\cache'
$uvPath = Join-Path $PSScriptRoot '.runtime\uv\uv.exe'
if (!(Test-Path -LiteralPath $uvPath)) {
    [void](New-Item -ItemType Directory -Force -Path '.runtime')
    Invoke-WebRequest -UseBasicParsing -Uri 'https://github.com/astral-sh/uv/releases/latest/download/uv-x86_64-pc-windows-msvc.zip' -OutFile '.runtime\uv.zip'
    Expand-Archive -LiteralPath '.runtime\uv.zip' -DestinationPath '.runtime\uv' -Force
}
if (!(Test-Path -LiteralPath '.venv\Scripts\python.exe')) {
    & $uvPath venv --python 3.12
    if ($LASTEXITCODE) {
        $python = Get-ChildItem -Path (Join-Path $env:UV_PYTHON_INSTALL_DIR 'cpython-3.12.*\python.exe') -File -ErrorAction SilentlyContinue |
            Select-Object -First 1 -ExpandProperty FullName
        if (!$python) { throw 'Could not install Python 3.12.' }
        & $uvPath venv --python $python --allow-existing
        if ($LASTEXITCODE) { throw 'Could not create the Python environment.' }
    }
}
& $uvPath pip install --link-mode copy --python '.venv\Scripts\python.exe' -r requirements.txt
if ($LASTEXITCODE) { throw 'Could not install the voice dependencies.' }
$env:NO_PROXY = ((@($env:NO_PROXY, "localhost", "127.0.0.1") | Where-Object { $_ }) -join ",")
& $ollamaPath pull qwen2.5:1.5b
if ($LASTEXITCODE) { throw 'Open Ollama and retry the model download.' }
$env:HF_HOME = Join-Path $PSScriptRoot ".runtime\huggingface"
$env:HF_HUB_DISABLE_IMPLICIT_TOKEN = "1"
& '.venv\Scripts\python.exe' voice_app.py --download-speech
if ($LASTEXITCODE) { throw 'Could not download the speech model.' }
Write-Host 'Setup complete. Double-click Start JARVIS.cmd.'
