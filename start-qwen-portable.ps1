# start-qwen-portable.ps1  —  PORTABLE / SHAREABLE version
# Runs Qwen3.6-27B-NVFP4 on vLLM on ANY RTX 5090 (SM120, 32 GB) box.
# This is the same proven config, tuned & tested on the RTX 5090 (SM120, 32 GB); the ONLY difference is it locates
# its own folder ($PSScriptRoot) instead of a hardcoded J:\ path, so you can drop
# this folder anywhere and just run it — no path editing.
#
# WHAT YOU NEED (one-time):
#   1. A recent NVIDIA driver (the one that shipped with your 5090 is fine).
#   2. Docker Desktop for Windows, WSL2 backend (installer default). GPU works
#      out of the box on Docker Desktop >= 4.x — no extra toolkit to install.
#   3. ~40 GB free on whatever drive Docker stores data on (Docker Desktop ->
#      Settings -> Resources -> "Disk image location"). The vLLM image (~10 GB)
#      + the model (~20 GB, auto-downloaded on first run) live there.
#      If your C: is tight, point that setting at a bigger drive first.
#
# HOW TO RUN:
#   - Put this file + froggeric-chat_template.jinja in the SAME folder
#     (e.g. C:\qwen-llm). A path with no spaces is simplest.
#   - Open PowerShell IN that folder and run:   .\start-qwen-portable.ps1
#   - First run downloads the model (~20 GB, one-time, ~10-20 min on a normal
#     connection). After that it boots in ~2 min. The model is PUBLIC on
#     Hugging Face — no login / token needed.
#   - Later: stop with   docker stop qwen   / start again with   docker start qwen
#     (only re-run this script if you change a setting below).
#
# NOTES:
#   - v0.25.0 stable image. (nightly is broken on SM120: Marlin FP4 crashes under
#     CUDA-graph capture.) v0.25 fixed the FlashInfer autotune thrash that plagued
#     v0.24, so autotune runs ON (stock). v0.24.0 is ~12% faster if you ever want
#     to trade features for speed (also set enable_flashinfer_autotune:false then).
#   - --language-model-only drops the vision encoder (frees ~1-3 GB; text PDFs only).
#   - Publishes on localhost + your Tailscale IP if Tailscale is installed (so you
#     can share it like Steven does). No Tailscale -> localhost only. Either way
#     it's Bearer-auth'd and never bound to 0.0.0.0 / the raw LAN.

$ErrorActionPreference = 'Stop'
if (-not (Get-Command docker -ErrorAction SilentlyContinue)) { $env:Path += ';C:\Program Files\Docker\Docker\resources\bin' }

# This folder (holds the chat template, mounted read-only at /config). Forward
# slashes so Docker's --mount parser is happy on Windows.
$configDir = $PSScriptRoot -replace '\\','/'

# --- API key (Bearer). Auto-generated on FIRST run, saved next to this script in
#     api-key.txt, and reused on every later run. It is unique to THIS machine and
#     is NOT anyone else's key. Delete api-key.txt to rotate it. ---
$keyFile = Join-Path $PSScriptRoot 'api-key.txt'
if (-not (Test-Path $keyFile)) {
    $rand = -join ((48..57) + (65..90) + (97..122) | Get-Random -Count 32 | ForEach-Object { [char]$_ })
    "sk-qwen-$rand" | Set-Content -NoNewline -Path $keyFile
    Write-Host "Generated a new API key -> $keyFile"
}
$apiKey = (Get-Content -Raw $keyFile).Trim()

# --- Publish on localhost (you) + Tailscale IP (to share). Never 0.0.0.0. ---
$tsip = $null
try { $tsip = ((tailscale ip -4 2>$null) | Select-Object -First 1).Trim() } catch {}
$publish = @('-p','127.0.0.1:8000:8000')
if ($tsip) { $publish += @('-p', "${tsip}:8000:8000"); Write-Host "Publishing on Tailscale IP ${tsip}:8000 (shareable)" }
else       { Write-Host 'Tailscale IP not found -> localhost only.' }

docker rm -f qwen 2>$null | Out-Null

$dockerArgs = @('run','-d','--name','qwen','--gpus','all','--ipc=host','--restart','no') `
  + $publish `
  + @(
    '-v','qwen-cache:/root/.cache',
    '-v','hf-cache:/root/.cache/huggingface',
    '--mount',"type=bind,source=$configDir,target=/config,readonly",
    '-e','FLASHINFER_CUDA_ARCH_LIST=12.0f',
    '-e','TRITON_CACHE_DIR=/root/.cache/triton',
    '-e','VLLM_ENABLE_INDUCTOR_MAX_AUTOTUNE=0',
    '-e','VLLM_TRITON_FORCE_FIRST_CONFIG=1',
    '-e','VLLM_FLASHINFER_AUTOTUNE_CACHE_DIR=/root/.cache/flashinfer_autotune',
    'vllm/vllm-openai:v0.25.0',
    'nvidia/Qwen3.6-27B-NVFP4',
    '--served-model-name','qwen3.6-27b',
    '--api-key', $apiKey,
    '--trust-remote-code',
    '--language-model-only',
    '--attention-backend','flashinfer',
    '--kernel-config','{"enable_flashinfer_autotune": true, "moe_backend": "marlin"}',
    '--kv-cache-dtype','fp8',
    '--gpu-memory-utilization','0.85',
    '--max-model-len','65536',
    '--max-num-seqs','4',
    '--enable-chunked-prefill',
    '--enable-prefix-caching',
    '--async-scheduling',
    '--speculative-config','{"method":"mtp","num_speculative_tokens":3,"moe_backend":"triton"}',
    '--reasoning-parser','qwen3',
    '--chat-template','/config/froggeric-chat_template.jinja',
    '--tool-call-parser','qwen3_coder',
    '--enable-auto-tool-choice',
    '--override-generation-config','{"temperature":0.6,"top_p":0.95,"top_k":20,"min_p":0.0}',
    '--default-chat-template-kwargs','{"enable_thinking":true}'
  )

docker @dockerArgs
Write-Host "Launched 'qwen' (Bearer auth required)."
Write-Host "  local  : http://127.0.0.1:8000/v1"
if ($tsip) { Write-Host "  tailnet: http://${tsip}:8000/v1" }
Write-Host ""
Write-Host "Your API key (saved in api-key.txt): $apiKey"
Write-Host "First run downloads ~20 GB (one-time). Watch progress:  docker logs -f qwen"
Write-Host "Ready when you see 'Application startup complete'. Then test:"
Write-Host "  curl http://127.0.0.1:8000/v1/models -H 'Authorization: Bearer $apiKey'"
