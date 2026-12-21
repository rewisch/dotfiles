#!/usr/bin/env bash
# Start a throwaway llama-server with the given args on 127.0.0.1:10100, run two prompts, report speed + VRAM, stop it.
# usage: ai-try-server.sh <label> <llama-server args...>
set -u
AI=$HOME/ai; export LD_LIBRARY_PATH=$AI/bin/llama.cpp
label=$1; shift
"$AI/bin/llama.cpp/llama-server" --host 127.0.0.1 --port 10100 --no-webui "$@" > "$AI/logs/try-$label.log" 2>&1 &
pid=$!
for i in $(seq 1 180); do curl -sf -m 2 127.0.0.1:10100/health >/dev/null && break; kill -0 $pid 2>/dev/null || { echo "$label: server died"; grep -iE 'error|out of memory' "$AI/logs/try-$label.log" | tail -2; exit 1; }; sleep 1; done
vram=$(nvidia-smi --query-gpu=memory.used --format=csv,noheader,nounits)
python3 - "$label" "$vram" <<'PY'
import json,sys,urllib.request
label,vram=sys.argv[1],sys.argv[2]
prompts=["Write a complete Python module implementing an LRU cache class with get/put, type hints, docstrings and 5 pytest tests.",
         "Explain in about 300 words how TCP congestion control works (slow start, congestion avoidance, fast retransmit)."]
res=[]
for p in prompts:
    b={"messages":[{"role":"user","content":p}],"max_tokens":700,"temperature":0.7}
    d=json.load(urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:10100/v1/chat/completions",json.dumps(b).encode(),{"Content-Type":"application/json"}),timeout=900))
    t=d.get("timings",{}); res.append((round(t.get("predicted_per_second",0),1), t.get("draft_n"), t.get("draft_n_accepted")))
print(f"{label}: VRAM {vram} MiB | tg code/text {res[0][0]} / {res[1][0]} tok/s | draft acc {res[0][1:]} {res[1][1:]}")
PY
kill $pid; wait $pid 2>/dev/null
