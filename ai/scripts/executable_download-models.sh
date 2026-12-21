#!/usr/bin/env bash
# Rate-limited, resumable model downloads with SHA256 verification.
# Rate limit keeps the ~140 Mbit/s home line from saturating (bufferbloat breaks DNS).
set -euo pipefail
RATE=${RATE:-10M}
M=~/ai/models
dl() { # url file sha256
  local url=$1 out=$M/$2 sha=$3
  if [[ -f $out.verified ]]; then echo "already verified: $2"; return; fi
  echo "$(date +%T) downloading $2"
  curl -L --fail --retry 20 --retry-delay 10 --retry-all-errors -C - --limit-rate "$RATE" -o "$out" "$url"
  echo "$(date +%T) verifying $2"
  echo "$sha  $out" | sha256sum -c - && touch "$out.verified"
}
dl https://huggingface.co/ggml-org/gpt-oss-20b-GGUF/resolve/main/gpt-oss-20b-MXFP4.gguf \
   gpt-oss-20b-MXFP4.gguf 27cd6c432c7672cb812a92f611cf3ba7bbc35928262bb1e1253ff4ee6ae35901
QSHA=$(curl -s "https://huggingface.co/api/models/bartowski/huihui-ai_Qwen3-Coder-Next-abliterated-GGUF/tree/main" | python3 -I -c "import json,sys;print([f['lfs']['oid'] for f in json.load(sys.stdin) if f['path'].endswith('abliterated-Q4_K_M.gguf')][0])")
dl https://huggingface.co/bartowski/huihui-ai_Qwen3-Coder-Next-abliterated-GGUF/resolve/main/huihui-ai_Qwen3-Coder-Next-abliterated-Q4_K_M.gguf \
   Qwen3-Coder-Next-abliterated-Q4_K_M.gguf "$QSHA"
# Qwen4-35B-A3B (official Qwen/Qwen4-35B-A3B, Apache-2.0, multimodal) — bartowski GGUF + vision projector
Q4API="https://huggingface.co/api/models/bartowski/Qwen4-35B-A3B-GGUF/tree/main"
q4sha() { curl -s "$Q4API" | python3 -I -c "import json,sys;print([f['lfs']['oid'] for f in json.load(sys.stdin) if f['path']=='$1'][0])"; }
dl https://huggingface.co/bartowski/Qwen4-35B-A3B-GGUF/resolve/main/Qwen4-35B-A3B-Q4_K_M.gguf \
   Qwen4-35B-A3B-Q4_K_M.gguf "$(q4sha Qwen4-35B-A3B-Q4_K_M.gguf)"
dl https://huggingface.co/bartowski/Qwen4-35B-A3B-GGUF/resolve/main/mmproj-Qwen4-35B-A3B-f16.gguf \
   mmproj-Qwen4-35B-A3B-f16.gguf "$(q4sha mmproj-Qwen4-35B-A3B-f16.gguf)"
# Muse Glimmer 1.5 30B (Meta, Apache-2.0, dense, multimodal) — official meta-models GGUF + vision projector + DFlash draft model
MGAPI="https://huggingface.co/api/models/meta-models/Muse-Glimmer-1.5-30B-GGUF/tree/main"
mgsha() { curl -s "$MGAPI" | python3 -I -c "import json,sys;print([f['lfs']['oid'] for f in json.load(sys.stdin) if f['path']=='$1'][0])"; }
for f in Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf mmproj-Muse-Glimmer-1.5-30B-INT4.gguf dflash-Muse-Glimmer-1.5-30B-INT4-Q4_K.gguf; do
  dl https://huggingface.co/meta-models/Muse-Glimmer-1.5-30B-GGUF/resolve/main/$f $f "$(mgsha $f)"
done
echo "$(date +%T) ALL DONE"
