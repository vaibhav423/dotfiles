#!/usr/bin/env bash
# Quick routine check for the local gemini-fastapi service. Read-only, safe to run anytime.
set -u
REPO=/home/ixdire/Water/crap/srcgit/gemini-fastapi-nativu

echo "== service =="
systemctl --user is-active gemini-fastapi

echo "== health =="
curl -sf --max-time 5 http://127.0.0.1:8000/health || echo FAIL
echo

echo "== models =="
MODELS=$(curl -sf --max-time 5 http://127.0.0.1:8000/v1/models | python3 -c 'import sys,json; print(", ".join(m["id"] for m in json.load(sys.stdin)["data"]))' 2>/dev/null)
echo "${MODELS:-FAIL}"

echo "== recent errors (15 min) =="
journalctl --user -u gemini-fastapi --since "15 minutes ago" --no-pager \
  | grep -E '\| (ERROR|WARNING) +\|' | tail -n 15 || true

echo "== smoke chat =="
MODEL=$(printf '%s' "$MODELS" | cut -d, -f1)
curl -sS --max-time 60 -o /tmp/gemini-smoke.json -w 'http=%{http_code} time=%{time_total}s\n' \
  http://127.0.0.1:8000/v1/chat/completions -H 'Content-Type: application/json' \
  -d "{\"model\":\"$MODEL\",\"messages\":[{\"role\":\"user\",\"content\":\"Reply with only: OK\"}]}"
python3 -c 'import json; print("reply:", json.load(open("/tmp/gemini-smoke.json"))["choices"][0]["message"]["content"][:80])' 2>/dev/null || head -c 300 /tmp/gemini-smoke.json

echo "== repo / cookies / media =="
git -C "$REPO" status -sb
stat -c '%y %n' ~/.local/share/gemini/cookies.txt ~/.local/share/gemini/slot.txt
ls -lh "$REPO/data/media" | tail -n 5

echo "== upstream =="
echo "local:    $(git -C "$REPO" rev-parse --short HEAD)"
echo "upstream: $(git -C "$REPO" ls-remote origin HEAD | cut -f1 | cut -c1-7)"
