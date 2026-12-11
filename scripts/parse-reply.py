#!/usr/bin/env python3
"""Parse opencode NDJSON from stdin, print the last assistant text reply."""
import sys, json
try:
    raw = sys.stdin.read()
    txt = ""
    for ln in raw.splitlines():
        try:
            ev = json.loads(ln)
            if isinstance(ev, dict):
                v = ev.get("text") or ev.get("message") or ev.get("result")
                if not v and isinstance(ev.get("part"), dict):
                    v = ev["part"].get("text") or ev["part"].get("content")
                if v:
                    txt = v if isinstance(v, str) else json.dumps(v)
        except Exception:
            pass
    if txt:
        print(txt[:4000])
        sys.exit(0)
    for ln in raw.splitlines():
        ln = ln.strip()
        if ln.startswith("{"):
            try:
                ev = json.loads(ln)
                pt = ev.get("part", {})
                if isinstance(pt, dict) and pt.get("text"):
                    print(pt["text"][:4000])
                    sys.exit(0)
            except Exception:
                pass
    print("(no reply)")
except Exception:
    print("(no reply)")
