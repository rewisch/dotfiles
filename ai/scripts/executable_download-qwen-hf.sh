#!/usr/bin/env bash
# Parallel (Xet) download of Qwen3-Coder-Next abliterated Q4_K_M + SHA256 verification.
set -euo pipefail
REPO=bartowski/huihui-ai_Qwen3-Coder-Next-abliterated-GGUF
SRC=huihui-ai_Qwen3-Coder-Next-abliterated-Q4_K_M.gguf
DST=~/ai/models/Qwen3-Coder-Next-abliterated-Q4_K_M.gguf
HF=~/.local/share/uv/tools/open-webui/bin/hf
SHA=$(curl -s "https://huggingface.co/api/models/$REPO/tree/main" | python3 -I -c "import json,sys;print([f['lfs']['oid'] for f in json.load(sys.stdin) if f['path']=='$SRC'][0])")
echo "$(date +%T) downloading $SRC (expected sha256 $SHA)"
HF_XET_HIGH_PERFORMANCE=1 HF_HUB_DISABLE_TELEMETRY=1 $HF download "$REPO" "$SRC" --local-dir ~/ai/models/.qwen-dl
echo "$(date +%T) verifying"
echo "$SHA  $HOME/ai/models/.qwen-dl/$SRC" | sha256sum -c -
mv ~/ai/models/.qwen-dl/"$SRC" "$DST" && rm -rf ~/ai/models/.qwen-dl && touch "$DST.verified"
echo "$(date +%T) QWEN DONE"
