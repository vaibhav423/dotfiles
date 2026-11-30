#!/bin/bash
# Gemini-FastAPI (Nativu5) with the account cookies kept outside the repo.
set -euo pipefail
export CONFIG_GEMINI__CHAT_MODE="temporary"
cd /home/ixdire/Water/crap/srcgit/gemini-fastapi-nativu

COOKIE_FILE="$HOME/.local/share/gemini/cookies.txt"
if [ -s "$COOKIE_FILE" ]; then
    export CONFIG_GEMINI__CLIENTS__0__COOKIES="$(cat "$COOKIE_FILE")"
fi

SLOT_FILE="$HOME/.local/share/gemini/slot.txt"
if [ -s "$SLOT_FILE" ]; then
    export CONFIG_GEMINI__CLIENTS__0__SLOT="$(cat "$SLOT_FILE" | tr -d '[:space:]')"
fi

exec .venv/bin/python run.py
