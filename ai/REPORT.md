# Local offline AI workstation — installation report

Status 2026-12-13 (day 1): **GPT-OSS 20B stack complete, benchmarked and verified offline.**
**Pending (day 2): Qwen3-Coder-Next-abliterated download (48.6 GB) + its offload/context benchmarks.**

## System (detected)

| | |
|---|---|
| OS | Omarchy (Arch), kernel 7.3.6-17-omarchy |
| CPU | Intel i9-14900KF, 8 P-cores (CPUs 0-15 w/ HT) + 16 E-cores (16-31), AVX2/AVX-VNNI, no AVX-512 |
| RAM | 2 × 32 GB Corsair DDR5 (CMK5X32G2B56Z40A2, rated 5600 CL40), **running at 4800 MT/s — XMP off**; 62 GiB usable; swap 62.6 GiB file + 8 GiB zram, swappiness 1 |
| GPU | RTX 5080 16 GB (sm_120 Blackwell), driver 620.85.02, CUDA 13.5 UMD, PCIe gen5 x16 |
| Disk | 1.9 TB NVMe (LUKS), 1.7 TB free |

## Installed software

| Component | Version | Location | Notes |
|---|---|---|---|
| llama.cpp | b13171 (1.1.1-dev, 88405c1af), official CUDA 13.5 build + cudart | `~/ai/bin/llama.cpp` | SHA256 verified; no system CUDA toolkit needed |
| llama-swap | v282 | `~/ai/bin/llama-swap` | SHA256 verified; OpenAI-compatible proxy, on-demand model loading |
| Open WebUI | 0.14.0 (uv tool, Python 3.12, **CPU-only torch**) | `~/.local/share/uv/tools/open-webui` | data: `~/ai/data/open-webui` |
| Embeddings | BAAI/bge-m3 (multilingual, 8K) | `~/.cache/huggingface/hub` | runs on CPU, never competes for VRAM |
| Aider | 0.86.2 (uv tool) | `~/.local/bin/aider` | config `~/ai/config/aider.conf.yml` |
| OpenCode | 2.5.1 (pacman) | `/usr/bin/opencode` | config `~/.config/opencode/opencode.json` (old one backed up in `~/ai/backups/`) |

Not installed (deliberately): Ollama, LM Studio — would duplicate llama.cpp with less control over MoE offload. Docker not used.

## Models

| Model | Quant | File | Size | SHA256 |
|---|---|---|---|---|
| GPT-OSS 20B (ggml-org/gpt-oss-20b-GGUF) | native MXFP4 | `~/ai/models/gpt-oss-20b-MXFP4.gguf` | 12.11 GB | verified `27cd6c43…35901` |
| Qwen3-Coder-Next abliterated (bartowski/huihui-ai_…-GGUF) | Q4_K_M | `~/ai/models/Qwen3-Coder-Next-abliterated-Q4_K_M.gguf` | 48.56 GB | **not downloaded yet** (expected `8e2dc7bb…`) |

GPT-OSS is the same native MXFP4 weights as `ollama.com/library/gpt-oss:20b`, packaged by the llama.cpp team.

Disk used now: ~12 GB models + 2.5 GB Open WebUI + 2.2 GB embeddings + 0.7 GB llama.cpp + 0.5 GB Aider ≈ **18 GB** (≈ 67 GB after Qwen).

## Endpoints (all bound to 127.0.0.1 only)

| URL | What |
|---|---|
| `http://127.0.0.1:8080/v1` | OpenAI-compatible API (chat, completions, streaming, tools). No API key needed. |
| `http://127.0.0.1:8080/ui` | llama-swap dashboard (loaded model, logs, activity) |
| `http://127.0.0.1:3000` | Open WebUI (single-user, no login) |
| `127.0.0.1:49374` | OpenCode's background service (its own) |

Model IDs: `gpt-oss-20b` (also `gpt-oss-20b:low` / `:high` reasoning effort), `qwen3-coder-next` (128K), `qwen3-coder-next-256k`.
Only one model is loaded at a time; requesting another swaps automatically. Idle models unload after 30 min.

## Launch commands (`ai`)

```
ai start            API server (models load on first request)
ai chat             load GPT-OSS 20B now          ai coder / ai coder-256k   load Qwen (after download)
ai switch <model>   swap model                    ai unload                  free VRAM, keep API
ai webui            Open WebUI + open browser     ai code [dir]              OpenCode agent
ai aider [files]    Aider on the coder model      ai stop                    stop everything
ai status           VRAM/RAM/swap/temps/sockets   ai bench quick|full|sweep-gptoss|sweep-qwen
ai offline-test     full stack in a no-network namespace
ai logs [api|webui]
```
Services are systemd **user** units `ai-api` and `ai-webui`, started on demand (not at login).
To start at login: `systemctl --user enable ai-api ai-webui`.

## GPT-OSS 20B — benchmarks (measured)

Final config: all layers on GPU, Flash Attention, **f16 KV cache, ctx 131072 (native max), ubatch 512, batch 2048, 8 threads**.

llama-bench sweep (pp = prompt processing, tg = generation, tok/s):

| Config | pp4096 | tg128 |
|---|---|---|
| f16 KV, ub 2048 | 16196 | 272.7 |
| f16 KV, ub 512 | 14292 | 272.7 |
| q8_0 KV, ub 2048 | 15799 | 254.6 |
| q8_0 KV, ub 512 | 13912 | 259.5 |

Depth scaling (f16, ub 2048): pp/tg at 16K 10879/238, 32K 8370/214, 64K 5675/179.
At 128K depth: f16+ub 1024 → OOM; **f16+ub 512 → pp 3533 / tg 137**; q8_0+ub 1024 → pp 3503 / tg 96.
→ f16 KV beats q8_0 on speed, and with ub 512 the full 128K context fits. q8_0 brings no benefit here.

End-to-end through the API (server timings):

| Metric | Result |
|---|---|
| Load time (cold, 128K ctx) | **2.3 s** |
| VRAM (128K ctx loaded) | 15.3 / 16.3 GB (≈1 GB headroom for desktop) |
| System RAM | llama-server RSS 1.1–1.4 GB, 0 swap |
| TTFT, short prompt | 0.10 s |
| ~1K prompt | pp 10.9K tok/s, tg 236 tok/s |
| ~14K prompt | pp 12.3K tok/s, tg 219 tok/s, TTFT 1.2 s |
| ~63K context | pp 8.4K tok/s, tg 166 tok/s |
| ~125K context | tg 130 tok/s; full cold 128K prompt ≈ 30 s to first token |
| GPU utilization while generating | 89–93 % |
| Tool calling | **20/20** correct (5 cases × 4 rounds, temp 0.7) |
| Coding accuracy | **6/6** unit-tested tasks pass (sandboxed, no network) |
| Extended session (8 turns, 30K ctx) | prompt cache reused each turn; TTFT 0.33 → 0.53 s, tg 234 → 198 tok/s |
| OpenCode (fix bug + run test) | pass, 7 s |
| Aider (fix bug) | pass, 5 s |
| Open WebUI chat + RAG (upload doc, cited answer) | pass |

Raw data: `~/ai/bench/`.

## Coding-agent configuration

**OpenCode** (autonomous agent, `ai code`): only provider `local` (policy denies all others), default model `local/qwen3-coder-next`
(use `-m local/gpt-oss-20b` or `/models` until Qwen is downloaded). Permissions: **file edits ask**, **shell commands ask**
(git status/diff/log and ls allowed), `git push`, `rm -rf`, `sudo` **denied**, access outside the project directory **asks**,
web fetch / web search **denied**, session sharing, remote pairing and auto-update disabled.
Adjust directories in `permissions` (e.g. `{ "action": "external_directory", "resource": "~/src/*", "effect": "allow" }`).

**Aider** (terminal pair-programming, `ai aider`): local API, diff edit format, repo map 4096 tokens, auto-commits **off**,
asks before shell commands, analytics/update checks off, litellm cost map local (`LITELLM_LOCAL_MODEL_COST_MAP`).
Use `--model openai/gpt-oss-20b` until Qwen is there.

VS Code (Cline/Roo Code) not configured: OpenCode + Aider cover the agent and terminal workflows. Either extension can be
pointed at `http://127.0.0.1:8080/v1` (provider "OpenAI Compatible", any key) if wanted.

## Offline / privacy verification

`ai offline-test` runs llama-swap, the model, Open WebUI, Aider and OpenCode inside `unshare -rn` (loopback only, no internet):
**all 10 checks passed** — no internet, inference, streaming (99 SSE chunks), tool calling, Open WebUI up, embedding model from
local cache, WebUI lists local models, Aider edited code, OpenCode edited code.

- All listening sockets are 127.0.0.1. No firewall or system changes made.
- Open WebUI: `OFFLINE_MODE`, `HF_HUB_OFFLINE`, telemetry/Scarf/version check/community sharing/web search/Ollama all off.
- llama-swap help-agent chat disabled.
- OpenCode's service made one small (~2.8 KB) HTTPS request to opencode.ai at startup — almost certainly its version check
  (`opencode.ai/update/api/…` is in the binary). Not needed (offline test passes); with `OPENCODE_DISABLE_FREE_MODELS=1`
  (set by `ai code`) no external connection was observed. Prompts/code only go to 127.0.0.1:8080.

Needs internet: downloading models/updates, `uv tool upgrade`, `pacman -Syu`, web search (disabled).

## Known limitations

- RAM runs at 4800 MT/s instead of its rated 5600 (XMP disabled in BIOS). Irrelevant for GPT-OSS (all in VRAM), but Qwen's
  expert weights live in RAM and its generation speed is bandwidth-bound: enabling XMP should give roughly +10–15%.

- GPT-OSS at 128K uses ~15.3 GB VRAM; a GPU-heavy app (game, big browser tabs) started while it's loaded may hit VRAM limits.
  Run `ai unload` first. If you never need >64K, set `--ctx-size 65536 --ubatch-size 2048` for ~12% faster prompt processing.
- The Qwen model IDs exist in the API but fail to load until the model file is downloaded.
- Open WebUI's embeddings run on CPU (by design); embedding very large document sets takes a while.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "upstream command exited prematurely" | Another process holds VRAM: `ai status`, then `ai stop` and kill stray `llama-server`. `ai logs` for details. |
| Model load fails with OOM | `ai unload`, close GPU-heavy apps; or lower `--ctx-size` / `--ubatch-size` in `~/ai/config/llama-swap.yaml` (auto-reloaded). |
| Open WebUI shows no models | `ai start`; check `curl 127.0.0.1:8080/v1/models`. |
| Slow responses | `ai status`: check swap usage (should be 0) and GPU util. |
| OpenCode can't reach model | `opencode models` must list `local/...`; API must be running (`ai start`). |

## Day 2 — Qwen3-Coder-Next (to do)

1. Download: `~/ai/scripts/download-models.sh` (resumable, verifies SHA256; `RATE=0` for uncapped).
   ~48.6 GB: 1.5–2.5 h at the 5–9 MB/s observed tonight.
2. `ai bench sweep-qwen` → pick `--n-cpu-moe` (expert layers kept in RAM) and threads; then 32K/64K/128K/256K context tests.
3. Update `--n-cpu-moe` in `llama-swap.yaml` (currently a 40/42 placeholder), run `ai bench full qwen3-coder-next` and `ai offline-test qwen3-coder-next`.

Expected memory: Q4_K_M 45.2 GiB → ~8–9 GiB of experts on GPU, ~36 GiB in RAM (page cache), leaving ~15 GiB for the OS.
Its hybrid attention (only 12 of 48 layers keep a KV cache) makes 256K context cheap: ~3 GiB at q8_0.

Configs and scripts are tracked in chezmoi (`~/.local/share/chezmoi/ai/…`, commit 7593696).
