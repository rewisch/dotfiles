# Local offline AI workstation — installation report

Status 2026-12-14 (day 2): **both models installed, tuned, benchmarked and verified offline.**
Qwen3-Coder-Next-abliterated runs with its full native 256K context; GPT-OSS 20B with 96K.
2026-12-18: **Qwen4-35B-A3B added** (official, vision, 256K).

## System (detected)

| | |
|---|---|
| OS | Omarchy (Arch), kernel 7.3.6-17-omarchy |
| CPU | Intel i9-14900KF, 8 P-cores (CPUs 0-15 w/ HT) + 16 E-cores (16-31), AVX2/AVX-VNNI, no AVX-512 |
| RAM | 2 × 32 GB Corsair DDR5 (CMK5X32G2B56Z40A2, rated 5600 CL40), **XMP enabled 2026-12-14: running at 5600 MT/s** (was 4800); 62 GiB usable; swap 62.6 GiB file + 8 GiB zram, swappiness 1 |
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
| Qwen3-Coder-Next abliterated (bartowski/huihui-ai_…-GGUF) | Q4_K_M | `~/ai/models/Qwen3-Coder-Next-abliterated-Q4_K_M.gguf` | 48.56 GB | verified `8e2dc7bb…` (from the HF API) |
| Qwen4-35B-A3B (official `Qwen/Qwen4-35B-A3B`, Apache-2.0, 2026-12-03; bartowski GGUF) | Q4_K_M + mmproj f16 | `~/ai/models/Qwen4-35B-A3B-Q4_K_M.gguf`, `mmproj-Qwen4-35B-A3B-f16.gguf` | 37.31 + 0.90 GB | verified `e460b427…` / `96366d80…` |

GPT-OSS is the same native MXFP4 weights as `ollama.com/library/gpt-oss:20b`, packaged by the llama.cpp team.

Disk used now: ~12 GB models + 2.5 GB Open WebUI + 2.2 GB embeddings + 0.7 GB llama.cpp + 0.5 GB Aider + 48.6 GB Qwen3-Coder + 38.2 GB Qwen4 + 19.2 GB Muse Glimmer ≈ **124 GB**.

## Endpoints (all bound to 127.0.0.1 only)

| URL | What |
|---|---|
| `http://127.0.0.1:8080/v1` | OpenAI-compatible API (chat, completions, streaming, tools). No API key needed. |
| `http://127.0.0.1:8080/ui` | llama-swap dashboard (loaded model, logs, activity) |
| `http://127.0.0.1:3000` | Open WebUI (single-user, no login) |
| `127.0.0.1:49374` | OpenCode's background service (its own) |

Model IDs: `gpt-oss-20b` (also `gpt-oss-20b:low` / `:high` reasoning effort), `qwen3-coder-next` (256K, default), `qwen3-coder-next-64k` (64K, slightly faster), `qwen4-35b` (256K, vision; also `:xhigh` / `:low` / `:off` reasoning).
Only one model is loaded at a time; requesting another swaps automatically. Idle models unload after 30 min.

## Launch commands (`ai`)

```
ai start            API server (models load on first request)
ai chat             load GPT-OSS 20B now          ai coder / ai coder-64k    load Qwen 256K / 64K
ai qwen4 (= ai vision)  load Qwen4-35B (images)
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

Final config: all layers on GPU, Flash Attention, **f16 KV cache, ctx 98304 (96K), ubatch 512, batch 2048, 8 threads**.
(Day 1 used the native max 131072 at 15.3 GB VRAM. On day 2 it crashed with CUDA out-of-memory while Zoom/Chrome held extra
GPU memory, so the context was lowered to 96K: 14.7 GB, ~1.6 GB headroom. The 128K numbers below are from day 1.)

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
| Load time (cold) | **2.3 s** |
| VRAM | 14.7–14.8 / 16.3 GB at 96K (15.3 GB at 128K had too little headroom) |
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

## Qwen3-Coder-Next abliterated — benchmarks (measured at 4800 MT/s, XMP re-test below)

Final config: all layers on GPU except the **expert FFNs of 43 of 48 layers, which stay in system RAM** (`--n-cpu-moe 43`),
Flash Attention, **q8_0 KV cache, ctx 262144 (native max)**, batch/ubatch 4096, **8 threads pinned one per P-core**
(`--cpu-mask 0x5555 --cpu-strict 1`). The 64K variant uses `--n-cpu-moe 39`.

llama-bench sweep at short context (4K prompt / 128 generated):

| Config | pp t/s | tg t/s |
|---|---|---|
| all experts in RAM (ncmoe 48) | 1519 | 47.5 |
| ncmoe 40, ub 4096 | 1668 | 53.6 |
| **ncmoe 38, ub 4096** (most that fits) | 1720 | 57.2 |
| ncmoe 36, ub 2048 / 36, ub 1024 | 1088 / 645 | 58.8 / 58.8 |
| ncmoe 38, 8 threads pinned to P-cores | 1701 | **59.3** |
| ncmoe 42, pinned (256K setup) | 1591 | 54.7 |

Threads (ncmoe 38): 6 → 53.9, **8 → 56.8**, 12 → 50.1, 16 → 50.3, 24 → 48.6 tg t/s. More threads hurt: the E-cores hold the P-cores back.
A large ubatch matters more than squeezing one or two more expert layers onto the GPU.

Context depth (lowest ncmoe that fit, pinned threads):

| Depth | ncmoe | pp t/s | tg t/s |
|---|---|---|---|
| 32K | 38 | 1566 | 53.8 |
| 64K | 39 | 1438 | 47.4 |
| 128K | 39 | 1229 | 35.2 |
| 256K | 42 | 737 | 32.6 |

The hybrid architecture (only 12 of 48 layers keep a KV cache) makes long context cheap: going 128K → 256K costs 3 expert
layers and only 35 → 33 tok/s. The server uses one layer more than the minimum (43 / 39): at the bare minimum it crashed
with CUDA out-of-memory when other apps (Zoom) took GPU memory.

End-to-end through the API (256K config):

| Metric | Result |
|---|---|
| Load time (model in page cache) | **2.3 s** (first load from disk after boot: ~30–60 s for 45 GiB) |
| VRAM | 14.5–14.7 / 16.3 GB (64K variant: 14.2 GB) |
| System RAM | llama-server RSS 40–42 GiB (mmap'd experts), ~52 GiB still available, swap ≈ 0 |
| ~900-token prompt | tg 47–54 tok/s, TTFT ≈ 2.3 s |
| ~15K prompt | pp 1245–1290 tok/s, tg 46–52 tok/s, TTFT 12 s |
| ~34K prompt | pp 1350 tok/s, tg 47 tok/s, TTFT 25 s |
| ~64K prompt | pp 1300 tok/s, tg 42 tok/s, TTFT 49 s |
| 128K / 256K | from llama-bench above (pp 1229 / 737, tg 35 / 33); a cold 256K prompt takes ~5 min |
| Tool calling | **20/20** correct (5 cases × 4 rounds, temp 0.7) |
| Coding accuracy | **6/6** unit-tested tasks pass |
| Extended session (8 turns, 31K ctx) | prompt cache reused; TTFT ≈ 3 s every turn, tg 47 → 44 tok/s |
| OpenCode / Aider (fix bug, offline) | pass / pass |

Some API runs overlapped with a Zoom call (CPU load), so short-prompt tg ranged 47–54 tok/s.
The abliterated model showed no tool-calling or coding weakness in these tests. It **does not refuse** requests:
OpenCode's approval prompts are the guardrail.

### After enabling XMP (5600 MT/s), same llama-bench (4K prompt / 128 generated, pinned threads)

| Config | 4800 MT/s pp / tg | 5600 MT/s pp / tg |
|---|---|---|
| ncmoe 38 | 1701 / 59.3 | 1784 / **64.0** (+8 %) |
| ncmoe 42 (≈ 256K setup) | 1591 / 54.7 | 1687 / **60.1** (+10 %) |

All other Qwen numbers above were measured at 4800 MT/s; expect roughly +8–10 % generation now.

## Qwen4-35B-A3B — benchmarks (measured 2026-12-18, RAM 5600 MT/s)

Architecture `qwen4exp`: 41 layers, 256 experts (8 active, ~3B active of 57B total), hybrid linear attention with full
attention every 4th layer plus a sparse-attention indexer; native context 1,048,576. Default reasoning effort `high`.
Final config: `--n-cpu-moe 34` (experts of 34/41 layers in RAM), q8_0 KV, ctx 262144, ub/b 4096, 8 pinned threads,
`--mmproj` vision projector, sampling temp 1.0 / top-p 0.95 / top-k 20 (from the official generation_config).

llama-bench (4K prompt / 128 gen): ncmoe 41 → 3300 / 66.1, 32 → 3670 / 74.6, 28 → 3924 / 79.4, **24 → 4157 / 84.4**
(22 OOM); smaller ubatch: 21/ub 2048 → 3087 / 90.6, 19/ub 1024 → 2101 / 93.2.

| Depth | ncmoe | pp t/s | tg t/s |
|---|---|---|---|
| 32K | 25 | 3969 | 78.3 |
| 128K | 28 | 3432 | 73.4 |
| 256K | 32 | 2858 | **65.7** (Qwen3-Coder: 32.6) |
| 512K | 41 (all experts in RAM) | 2082 | 52.8 |
| 1M | — | does not fit in 16 GB VRAM | |

End-to-end through the API (256K config with vision projector):

| Metric | Result |
|---|---|
| Load | 2.3 s (page cache), VRAM 13.4–13.6 GB, RSS 3.5 GB + page cache |
| ~1K prompt | tg 68.6 tok/s, TTFT 1.2 s |
| ~16K / ~47K prompt | pp 2730 / 2760 tok/s, tg 68.8 / 67.9, TTFT 5.7 / 17.1 s |
| Vision | rendered receipt: invoice no., all items, prices, total check and a drawn shape correct (one letter swap), 5.4 s |
| Tool calling | **20/20** |
| Coding accuracy | **5/6** (topo_sort returned reversed order) |
| Extended session (8 turns, 31K) | TTFT 1.5 s each turn, tg 67–70 tok/s |
| Offline test | all checks pass (incl. Aider, OpenCode) |

512K is possible (all experts in RAM, no vision headroom) but not configured.

## Muse Glimmer 1.5 30B — test (2026-12-21, RAM 5600 MT/s)

Meta, released 2026-12-18, Apache-2.0, **dense** 29.8B (all weights used per token), official `meta-models/Muse-Glimmer-1.5-30B-GGUF`
INT4-Q4_K (15.69 GB, verified) + mmproj (1.66 GB) + DFlash draft model (1.88 GB). Architecture `muse-glimmer`, 52 layers.

- **Vision does not work yet**: llama.cpp b13171 rejects the projector ("unknown projector type: muse-glimmer-1.5"). Needs a newer llama.cpp.
- Does not fit fully in 16 GB: weights alone ~14 GB on GPU + a large KV cache (mostly full-attention layers).
- llama-bench (2K prompt / 128 gen, ub 512): ngl 40 → 15.9, 44 → 20.6, 46 → 23.9, 48 → 28.3, 49 → 31.2, 50 (ub 256) → 34.7 tok/s; 51 OOM.
- Server, 32K ctx: ngl 47 → 25.6 tok/s; + DFlash draft on CPU (ngl 46) → 27.3 (61 % accepted); draft on GPU → OOM crash.
  128K ctx needs ngl 42 → 17.9 tok/s.
- Configured as `muse-glimmer-1.5`: 64K ctx, 43 layers on GPU, DFlash draft on CPU, text only, VRAM 14.9–15.0 GB.

| Metric (API) | Result |
|---|---|
| ~1K / ~14K / ~31K prompt | tg 31.5 / 23.6 / 25.4 tok/s, pp 1080–1330 tok/s, TTFT 0.9 / 11 / 25 s |
| Tool calling | **20/20** |
| Coding | **5/6** (parse_duration: answer had no usable code block) |
| Session (6 turns, 22K) | TTFT 3.3 s, tg 20–23 tok/s |

Verdict: works, but on this GPU it is 2–3× slower than Qwen4-35B-A3B (68 tok/s, 256K, vision) because it is dense.

## Coding-agent configuration

**OpenCode** (autonomous agent, `ai code`): only provider `local` (policy denies all others), default model `local/qwen3-coder-next`
(switch with `-m local/gpt-oss-20b` or `/models`). Permissions: **file edits ask**, **shell commands ask**
(git status/diff/log and ls allowed), `git push`, `rm -rf`, `sudo` **denied**, access outside the project directory **asks**,
web fetch / web search **denied**, session sharing, remote pairing and auto-update disabled.
Adjust directories in `permissions` (e.g. `{ "action": "external_directory", "resource": "~/src/*", "effect": "allow" }`).

**Aider** (terminal pair-programming, `ai aider`): local API, diff edit format, repo map 4096 tokens, auto-commits **off**,
asks before shell commands, analytics/update checks off, litellm cost map local (`LITELLM_LOCAL_MODEL_COST_MAP`).
Use `--model openai/gpt-oss-20b` for the fast model.

VS Code (Cline/Roo Code) not configured: OpenCode + Aider cover the agent and terminal workflows. Either extension can be
pointed at `http://127.0.0.1:8080/v1` (provider "OpenAI Compatible", any key) if wanted.

## Offline / privacy verification

`ai offline-test` runs llama-swap, the model, Open WebUI, Aider and OpenCode inside `unshare -rn` (loopback only, no internet):
**all checks passed for both models (day 2)**: no internet, inference, streaming, tool calling, Open WebUI up, embedding model
from local cache, WebUI lists local models, Aider edited code, OpenCode edited code. `ai offline-test qwen3-coder-next` / `gpt-oss-20b`.
After the test it kills its own processes that are still in the test namespace, and it does not restart the services (`ai start`).

- All listening sockets are 127.0.0.1. No firewall or system changes made.
- Open WebUI: `OFFLINE_MODE`, `HF_HUB_OFFLINE`, telemetry/Scarf/version check/community sharing/web search/Ollama all off.
- llama-swap help-agent chat disabled.
- OpenCode's service made one small (~2.8 KB) HTTPS request to opencode.ai at startup — almost certainly its version check
  (`opencode.ai/update/api/…` is in the binary). Not needed (offline test passes); with `OPENCODE_DISABLE_FREE_MODELS=1`
  (set by `ai code`) no external connection was observed. Prompts/code only go to 127.0.0.1:8080.

Needs internet: downloading models/updates, `uv tool upgrade`, `pacman -Syu`, web search (disabled).

## Known limitations


- Both models use 14.2–14.8 GB VRAM. A GPU-heavy app (game, video calls, many browser tabs) can still push llama-server into
  CUDA out-of-memory (it then crashes with SIGABRT and reloads on the next request). Run `ai unload` before gaming.
- The API serves one request at a time (`--parallel 1`): a long prompt or benchmark blocks other chats until it finishes.
- Qwen at 256K: a full cold 256K prompt takes ~5 min to process; agents fill context gradually and reuse the cache.
- After a reboot the first Qwen load reads 45 GiB from disk; later loads take seconds while it stays in the page cache.
- Open WebUI's embeddings run on CPU (by design); embedding very large document sets takes a while.

## Troubleshooting

| Symptom | Fix |
|---|---|
| "upstream command exited prematurely" | Another process holds VRAM: `ai status`, then `ai stop` and kill stray `llama-server`. `ai logs` for details. |
| "Process crashed: llama-server" / CUDA error: out of memory | Another app took VRAM. `ai unload`, or raise `--n-cpu-moe` (Qwen) / lower `--ctx-size` (GPT-OSS) by one step. |
| Model load fails with OOM | `ai unload`, close GPU-heavy apps; or lower `--ctx-size` / `--ubatch-size` in `~/ai/config/llama-swap.yaml` (auto-reloaded). |
| Open WebUI shows no models | `ai start`; check `curl 127.0.0.1:8080/v1/models`. |
| Slow responses | `ai status`: check swap usage (should be 0) and GPU util. |
| OpenCode can't reach model | `opencode models` must list `local/...`; API must be running (`ai start`). |

## Possible next steps (not done)

- Optional extra models: a small FIM model for editor autocomplete, a vision model. Not installed.
- `OPENCODE_DISABLE_CLAUDE_CODE=1` would stop OpenCode from loading `~/.claude/CLAUDE.md` into the local models' prompt.

Configs and scripts are tracked in chezmoi (`~/.local/share/chezmoi/ai/…`).
