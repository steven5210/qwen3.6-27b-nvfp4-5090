# Qwen3.6-27B-NVFP4 — local vLLM setup for the RTX 5090

A one-script, OpenAI-compatible local LLM: **Qwen3.6-27B-NVFP4** (official NVIDIA
weights) served by **vLLM** in Docker, tuned and tested for a single **RTX 5090**
(SM120, 32 GB). Thinking-capable, 64K context, ~55–60 tok/s warm. No cloud, no
account, runs entirely on your machine.

The launch script bakes in all the SM120 / desktop-Blackwell tuning that took a
while to work out (FlashInfer attention, Marlin FP4 MoE, fp8 KV cache, MTP
speculative decoding, CUDA graphs). If your GPU is a 5090, this config just works —
you don't need to touch any of it.

## What's here
- `start-qwen-portable.ps1` — the launcher. Locates its own folder, so run it from
  anywhere; no path editing.
- `froggeric-chat_template.jinja` — the chat template (must stay next to the script).
- `README.md` — this file.

## One-time setup
1. **NVIDIA driver** — the current one for your 5090 is fine.
2. **Docker Desktop for Windows** — install it (https://www.docker.com/products/docker-desktop/),
   keep the **WSL2** backend (the default). GPU support is automatic; you do *not*
   need a separate NVIDIA container toolkit.
3. **Disk space** — ~40 GB free where Docker stores data (Docker Desktop →
   **Settings → Resources → "Disk image location"**). The vLLM image (~10 GB) and the
   model (~20 GB, auto-downloaded on first run) live there. If your C: is tight, point
   that setting at a bigger drive *before* the first run.

## Run it
1. Clone or download this repo (green **Code** button → *Download ZIP*, then unzip).
   Put it somewhere with room; a path **without spaces** is easiest.
2. Start Docker Desktop and wait until it reports running.
3. Open **PowerShell** in the folder (Shift-right-click → "Open PowerShell here") and run:
   ```powershell
   .\start-qwen-portable.ps1
   ```
   If PowerShell blocks the script, run this once and try again:
   ```powershell
   Set-ExecutionPolicy -Scope CurrentUser RemoteSigned
   ```
4. **First run only** downloads the model (~20 GB, ~10–20 min). Watch progress:
   ```powershell
   docker logs -f qwen
   ```
   Ready when you see **`Application startup complete`**. (Ctrl-C stops watching the
   log — it does *not* stop the server.)
5. Test it (reads the key the script just generated):
   ```powershell
   $key = (Get-Content .\api-key.txt -Raw).Trim()
   curl http://127.0.0.1:8000/v1/models -H "Authorization: Bearer $key"
   ```
   You should see the model `qwen3.6-27b`.

## Everyday use
- **Endpoint:** `http://127.0.0.1:8000/v1`  ·  **Model:** `qwen3.6-27b`
- **API key:** auto-generated on first run and saved in **`api-key.txt`** next to the
  script (also printed at launch). Unique to your machine. `api-key.txt` is
  git-ignored so you can't accidentally commit it. Delete it to rotate the key.
- **Stop:**  `docker stop qwen`
- **Start again later:**  `docker start qwen`  (fast — no re-download)
- It does **not** auto-start on reboot; start it yourself when you want it.

Python (OpenAI client):
```python
from openai import OpenAI
c = OpenAI(base_url="http://127.0.0.1:8000/v1",
           api_key="PASTE_YOUR_KEY_FROM_api-key.txt")
r = c.chat.completions.create(model="qwen3.6-27b",
    messages=[{"role": "user", "content": "Summarize this PDF text: ..."}])
print(r.choices[0].message.content)
```

## Good to know
- **Thinking is ON by default** (~55–60 tok/s warm). For fast structured extraction,
  turn it off per request:
  `extra_body={"chat_template_kwargs": {"enable_thinking": false}}`.
- **PDFs:** this serves text. Extract the PDF text first (e.g. PyMuPDF / `pymupdf`) and
  send that text to the model.
- **Context:** 64K tokens (`--max-model-len 65536`).
- **Sharing over your LAN/Tailscale** (optional): if Tailscale is installed the script
  also publishes on your Tailscale IP (still Bearer-auth'd, never bound to 0.0.0.0 /
  the raw LAN). Not needed for local-only use.
- If the first-run download ever 401s or stalls, just re-run the script — it resumes.
  The model repo is public, so no Hugging Face login is required.

## Notes on the config
- **vLLM v0.25.0** stable image. Not `:nightly` (its Marlin FP4 kernel crashes under
  CUDA-graph capture on SM120). v0.24.0 also works and is ~12% faster if you'd trade
  features for speed — see the comments at the top of the script for the one-line revert.
- **NVFP4 on SM120** runs as Marlin weight-only FP4 (W4A16), not native FP4 tensor
  cores — mostly a prefill cost.
- `--language-model-only` drops the vision encoder (frees ~1–3 GB; text PDFs only).

## Credits
- Model: [`nvidia/Qwen3.6-27B-NVFP4`](https://huggingface.co/nvidia/Qwen3.6-27B-NVFP4)
- Chat template: froggeric's [Qwen-Fixed-Chat-Templates](https://huggingface.co/froggeric/Qwen-Fixed-Chat-Templates)
  (`qwen3.6-froggeric-v21.3`)
- Serving: [vLLM](https://github.com/vllm-project/vllm)
