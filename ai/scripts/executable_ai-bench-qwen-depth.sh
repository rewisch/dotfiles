#!/usr/bin/env bash
# Depth sweep (MODEL=<gguf> TAG=<name> DEPTHS=... NCMOE_LIST=...; default Qwen3-Coder-Next): for each context depth, find the lowest n-cpu-moe that fits, record pp/tg at that depth.
set -u
AI=$HOME/ai; export LD_LIBRARY_PATH=$AI/bin/llama.cpp
f=$AI/bench/sweep-${TAG:-qwen}-depth-$(date +%Y%m%d-%H%M).jsonl
for d in ${DEPTHS:-32768 65536 131072 258048}; do
  for n in ${NCMOE_LIST:-38 39 40 41 42 43 44 46 48}; do
    echo "$(date +%T) depth=$d ncmoe=$n" >&2
    if out=$("$AI/bin/llama.cpp/llama-bench" -o jsonl -m ${MODEL:-$AI/models/Qwen3-Coder-Next-abliterated-Q4_K_M.gguf} \
        -ngl 99 -fa 1 -ctk ${KV:-q8_0} -ctv ${KV:-q8_0} -ncmoe $n -t 8 -C 0x5555 --cpu-strict 1 \
        -ub 4096 -b 4096 -p 4096 -n 128 -d $d -r 1 2>/dev/null) && [ -n "$out" ]; then
      echo "$out" | tee -a "$f"; break
    fi
  done
done
echo DONE >&2
