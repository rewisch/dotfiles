#!/usr/bin/env python3
"""End-to-end benchmark of a model behind the local OpenAI-compatible API (llama-swap).

Measures: load time, TTFT, prompt/generation tok/s at several prompt sizes (server timings),
VRAM/RAM while loaded, tool-calling reliability, coding accuracy (unit-tested, sandboxed),
and a multi-turn "extended session" with a growing context.
stdlib only. Usage: ai-bench-api.py MODEL [--quick] [--ctx-sizes 1000,16000,60000] [--out FILE]
"""
import argparse, json, os, re, subprocess, sys, tempfile, time, urllib.request

API = "http://127.0.0.1:8080"


def post(path, body, stream=False, timeout=1800):
    req = urllib.request.Request(API + path, data=json.dumps(body).encode(),
                                 headers={"Content-Type": "application/json"})
    return urllib.request.urlopen(req, timeout=timeout)


def get(path, timeout=10):
    return json.load(urllib.request.urlopen(API + path, timeout=timeout))


def mem_snapshot():
    vram = subprocess.run(["nvidia-smi", "--query-gpu=memory.used,utilization.gpu", "--format=csv,noheader,nounits"],
                          capture_output=True, text=True).stdout.strip().split(", ")
    rss = 0
    for pid in subprocess.run(["pgrep", "-x", "llama-server"], capture_output=True, text=True).stdout.split():
        try:
            with open(f"/proc/{pid}/status") as f:
                for line in f:
                    if line.startswith(("RssAnon", "RssFile")):
                        rss += int(line.split()[1])
        except OSError:
            pass
    with open("/proc/meminfo") as f:
        mi = {l.split(":")[0]: int(l.split()[1]) for l in f}
    return {"vram_used_mib": int(vram[0]), "gpu_util_pct": int(vram[1]),
            "llama_rss_gib": round(rss / 1048576, 2),
            "sys_mem_available_gib": round(mi["MemAvailable"] / 1048576, 2),
            "swap_used_gib": round((mi["SwapTotal"] - mi["SwapFree"]) / 1048576, 2)}


def unload():
    try:
        urllib.request.urlopen(urllib.request.Request(API + "/api/models/unload", method="POST"), timeout=60)
    except Exception:
        pass


def chat_stream(model, messages, max_tokens=256, **extra):
    """Streams a chat completion; returns dict with ttft, wall, text, server timings."""
    body = {"model": model, "messages": messages, "max_tokens": max_tokens, "stream": True,
            "stream_options": {"include_usage": True}, "temperature": 0.2, **extra}
    t0 = time.perf_counter(); ttft = None; text = ""; reasoning = ""; timings = None; usage = None
    with post("/v1/chat/completions", body, stream=True) as r:
        for raw in r:
            line = raw.decode().strip()
            if not line.startswith("data:"):
                continue
            data = line[5:].strip()
            if data == "[DONE]":
                break
            ev = json.loads(data)
            if ev.get("timings"):
                timings = ev["timings"]
            if ev.get("usage"):
                usage = ev["usage"]
            for ch in ev.get("choices", []):
                d = ch.get("delta", {})
                piece = (d.get("content") or "") + (d.get("reasoning_content") or "")
                if piece and ttft is None:
                    ttft = time.perf_counter() - t0
                text += d.get("content") or ""
                reasoning += d.get("reasoning_content") or ""
    return {"ttft_s": round(ttft or 0, 3), "wall_s": round(time.perf_counter() - t0, 2), "text": text,
            "reasoning_chars": len(reasoning), "timings": timings, "usage": usage}


FILLER = open(__file__).read()  # realistic code-ish filler text


def make_prompt(n_tokens):
    # ~3.3 chars/token for code; repeat filler with markers so caching can't shortcut across sizes
    target_chars = int(n_tokens * 3.3)
    out, i = [], 0
    while sum(map(len, out)) < target_chars:
        out.append(f"\n# --- chunk {i} ---\n" + FILLER); i += 1
    return "".join(out)[:target_chars]


def bench_speed(model, sizes):
    res = []
    for n in sizes:
        msgs = [{"role": "user", "content": make_prompt(n) +
                 f"\n\n[{time.time()}] In two sentences: what does the code above do?"}]
        r = chat_stream(model, msgs, max_tokens=200)
        t = r["timings"] or {}
        row = {"prompt_tokens": t.get("prompt_n"), "pp_tok_s": round(t.get("prompt_per_second", 0), 1),
               "tg_tok_s": round(t.get("predicted_per_second", 0), 1), "gen_tokens": t.get("predicted_n"),
               "ttft_s": r["ttft_s"], **mem_snapshot()}
        print("  speed", json.dumps(row), flush=True)
        res.append(row)
    return res


TOOLS = [
    {"type": "function", "function": {"name": "get_weather", "description": "Current weather for a city",
     "parameters": {"type": "object", "properties": {"city": {"type": "string"},
                    "unit": {"type": "string", "enum": ["celsius", "fahrenheit"]}}, "required": ["city"]}}},
    {"type": "function", "function": {"name": "run_shell", "description": "Run a shell command in the project dir",
     "parameters": {"type": "object", "properties": {"command": {"type": "string"}}, "required": ["command"]}}},
    {"type": "function", "function": {"name": "read_file", "description": "Read a file from the project",
     "parameters": {"type": "object", "properties": {"path": {"type": "string"}}, "required": ["path"]}}},
]
TOOL_CASES = [
    ("What's the weather in Zurich in celsius?", "get_weather", lambda a: "zurich" in a.get("city", "").lower()),
    ("Run the test suite with pytest -q.", "run_shell", lambda a: "pytest" in a.get("command", "")),
    ("Show me the contents of src/main.py", "read_file", lambda a: a.get("path", "").endswith("src/main.py")),
    ("List all files in the current directory including hidden ones.", "run_shell", lambda a: "ls" in a.get("command", "")),
    ("Is it raining in Tokyo? Use fahrenheit.", "get_weather", lambda a: "tokyo" in a.get("city", "").lower()),
]


def bench_tools(model, rounds):
    ok = total = 0; fails = []
    for _ in range(rounds):
        for prompt, fn, check in TOOL_CASES:
            total += 1
            body = {"model": model, "messages": [{"role": "user", "content": prompt}], "tools": TOOLS,
                    "tool_choice": "auto", "max_tokens": 2048, "temperature": 0.7}
            try:
                d = json.load(post("/v1/chat/completions", body, timeout=600))
                calls = d["choices"][0]["message"].get("tool_calls") or []
                c = calls[0]["function"] if calls else None
                if c and c["name"] == fn and check(json.loads(c["arguments"])):
                    ok += 1
                else:
                    fails.append({"prompt": prompt, "got": c})
            except Exception as e:
                fails.append({"prompt": prompt, "error": str(e)[:200]})
    print(f"  tools {ok}/{total}", flush=True)
    return {"passed": ok, "total": total, "rate": round(ok / total, 3), "failures": fails[:5]}


CODE_TASKS = [
    ("Write a Python function `merge_intervals(intervals)` that merges overlapping closed intervals given as a list of [start, end] lists and returns them sorted.",
     "assert merge_intervals([[1,3],[2,6],[8,10],[15,18]])==[[1,6],[8,10],[15,18]]\nassert merge_intervals([[1,4],[4,5]])==[[1,5]]\nassert merge_intervals([])==[]\nassert merge_intervals([[5,7],[1,2]])==[[1,2],[5,7]]"),
    ("Write a Python function `lru_cache_sim(capacity, ops)` simulating an LRU cache. ops is a list of ('get', key) or ('put', key, value) tuples. Return a list with the result of every get (-1 if missing).",
     "assert lru_cache_sim(2,[('put',1,1),('put',2,2),('get',1),('put',3,3),('get',2),('put',4,4),('get',1),('get',3),('get',4)])==[1,-1,-1,3,4]"),
    ("Write a Python function `parse_duration(s)` that converts strings like '1h30m', '45s', '2h', '1h2m3s' into total seconds (int). Raise ValueError for invalid input like '' or '5x'.",
     "assert parse_duration('1h30m')==5400\nassert parse_duration('45s')==45\nassert parse_duration('1h2m3s')==3723\nimport pytest\nfor bad in ['', '5x', 'h']:\n    try:\n        parse_duration(bad); raise SystemExit('no error for '+bad)\n    except ValueError: pass"),
    ("Write a Python function `topo_sort(deps)` where deps maps each node to a list of nodes it depends on. Return a list where every node comes after its dependencies. Raise ValueError on cycles.",
     "r=topo_sort({'a':['b','c'],'b':['c'],'c':[],'d':['a']})\nassert all(r.index(x)<r.index(n) for n,ds in {'a':['b','c'],'b':['c'],'c':[],'d':['a']}.items() for x in ds) and len(r)==4\ntry:\n    topo_sort({'x':['y'],'y':['x']}); raise SystemExit('no cycle error')\nexcept ValueError: pass"),
    ("Write a Python function `roman_to_int(s)` and `int_to_roman(n)` for 1..3999.",
     "assert all(roman_to_int(int_to_roman(i))==i for i in range(1,4000))\nassert int_to_roman(1994)=='MCMXCIV' and roman_to_int('MMXXIV')==2024"),
    ("Write a Python function `bank_transfer_safe(balances, transfers)` applying a list of (src, dst, amount) transfers to a dict of balances in order; skip any transfer that would make src negative or involves unknown accounts. Return the final balances dict (do not mutate the input).",
     "b={'a':100,'b':50}\nr=bank_transfer_safe(b,[('a','b',30),('b','a',100),('a','c',5),('b','a',80)])\nassert r=={'a':150,'b':0} and b=={'a':100,'b':50}"),
]


def extract_code(text):
    blocks = re.findall(r"```(?:python|py)?\s*\n(.*?)```", text, re.S)
    return "\n\n".join(blocks) if blocks else text


def run_sandboxed(code, tests):
    with tempfile.TemporaryDirectory() as d:
        p = os.path.join(d, "t.py")
        open(p, "w").write(code + "\n\n" + tests.replace("import pytest\n", "") + "\nprint('PASS')\n")
        try:  # no network inside the sandbox
            r = subprocess.run(["unshare", "-rn", sys.executable, "-I", p], capture_output=True, text=True, timeout=30, cwd=d)
            return "PASS" in r.stdout, (r.stderr or r.stdout)[-300:]
        except subprocess.TimeoutExpired:
            return False, "timeout"


def bench_code(model):
    ok = 0; det = []
    for prompt, tests in CODE_TASKS:
        r = chat_stream(model, [{"role": "system", "content": "You are an expert Python programmer. Reply with a single python code block, no explanation."},
                                {"role": "user", "content": prompt}], max_tokens=4096)
        passed, err = run_sandboxed(extract_code(r["text"]), tests)
        ok += passed
        det.append({"task": prompt[:50], "pass": passed, "err": None if passed else err,
                    "tg_tok_s": round((r["timings"] or {}).get("predicted_per_second", 0), 1)})
    print(f"  code {ok}/{len(CODE_TASKS)}", flush=True)
    return {"passed": ok, "total": len(CODE_TASKS), "details": det}


def bench_session(model, turns, chunk_tokens):
    """Simulates an extended agent session: context grows each turn, prompt cache should make later turns cheap."""
    msgs = [{"role": "system", "content": "You are a coding assistant reviewing a codebase file by file."}]
    rows = []
    for t in range(turns):
        msgs.append({"role": "user", "content": f"File {t}:\n```python\n{make_prompt(chunk_tokens)}\n```\nGive one improvement suggestion in one sentence."})
        r = chat_stream(model, msgs, max_tokens=120)
        msgs.append({"role": "assistant", "content": r["text"] or "ok"})
        tm = r["timings"] or {}
        rows.append({"turn": t + 1, "ctx_tokens": (r["usage"] or {}).get("prompt_tokens"),
                     "new_prompt_tokens": tm.get("prompt_n"), "cached": tm.get("cache_n"),
                     "ttft_s": r["ttft_s"], "pp_tok_s": round(tm.get("prompt_per_second", 0), 1),
                     "tg_tok_s": round(tm.get("predicted_per_second", 0), 1)})
        print("  session", json.dumps(rows[-1]), flush=True)
    return rows


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("model")
    ap.add_argument("--ctx-sizes", default="1000,8000,30000")
    ap.add_argument("--tool-rounds", type=int, default=4)
    ap.add_argument("--session-turns", type=int, default=8)
    ap.add_argument("--session-chunk", type=int, default=4000)
    ap.add_argument("--skip", default="", help="comma list of: speed,tools,code,session")
    ap.add_argument("--out")
    a = ap.parse_args(); skip = set(a.skip.split(","))
    out = {"model": a.model, "date": time.strftime("%F %T")}

    unload(); time.sleep(2)
    base = mem_snapshot()
    t0 = time.perf_counter()
    urllib.request.urlopen(f"{API}/upstream/{a.model}/health", timeout=900).read()
    out["load_time_s"] = round(time.perf_counter() - t0, 1)
    out["mem_idle_before_load"] = base
    out["mem_after_load"] = mem_snapshot()
    print(f"  loaded in {out['load_time_s']}s", out["mem_after_load"], flush=True)
    chat_stream(a.model, [{"role": "user", "content": "hi"}], max_tokens=8)  # warmup
    if "speed" not in skip: out["speed"] = bench_speed(a.model, [int(x) for x in a.ctx_sizes.split(",")])
    if "tools" not in skip: out["tools"] = bench_tools(a.model, a.tool_rounds)
    if "code" not in skip: out["code"] = bench_code(a.model)
    if "session" not in skip: out["session"] = bench_session(a.model, a.session_turns, a.session_chunk)
    out["mem_end"] = mem_snapshot()
    path = a.out or os.path.expanduser(f"~/ai/bench/api-{a.model}-{time.strftime('%Y%m%d-%H%M%S')}.json")
    json.dump(out, open(path, "w"), indent=1)
    print("saved", path)


if __name__ == "__main__":
    main()
