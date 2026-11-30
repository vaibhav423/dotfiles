#!/usr/bin/env python3
"""
Write the Gemini Cookie header of one Firefox profile to ~/.local/share/gemini/cookies.txt.

Since 2026-11-19 Google no longer accepts a session built from __Secure-1PSID and
__Secure-1PSIDTS alone: gemini.google.com/app redirects to the sign-in page, which carries
the same init values as Gemini, so the client starts "signed in" and then every RPC fails
with 400. The whole Cookie header of a signed-in request to gemini.google.com still works,
which is what Gemini-FastAPI takes as `gemini.clients[].cookies`.

A profile holds one account, so the profile is the account. Gemini-FastAPI uses the
"fastapi" profile by default; pass another name to use another account.

Usage:
    gemini-cookies                  # cookies for the "fastapi" profile
    gemini-cookies work             # cookies for the profile named "work"
    gemini-cookies --restart        # ... and restart Gemini-FastAPI
    gemini-cookies --force          # write even if Firefox looks staler than cookies.txt
"""

import argparse
import configparser
import os
import shutil
import sqlite3
import subprocess
import sys
import tempfile
import time
from pathlib import Path

FIREFOX_DIR = Path.home() / ".mozilla" / "firefox"
PROFILES_INI = FIREFOX_DIR / "profiles.ini"
DATA_DIR = Path.home() / ".local" / "share" / "gemini"
COOKIE_FILE = DATA_DIR / "cookies.txt"
DEFAULT_PROFILE = "fastapi"

SESSION = "gemini-fastapi"
START_SCRIPT = Path.home() / "Water" / "crap" / "scripts" / "start-gemini-fastapi.sh"
SERVER_DIR = Path.home() / "Water" / "crap" / "srcgit" / "gemini-fastapi-nativu"

# The hosts a request to gemini.google.com carries cookies of. accounts.google.com and
# ogs.google.com are other hosts and are not sent there, so they are left out.
SEND_HOSTS = (".google.com", "gemini.google.com", ".gemini.google.com")
REQUIRED = "__Secure-1PSID"
# Host-only cookies of gemini.google.com. Without them text still works; generated image
# downloads can come back 403.
IMAGE_COOKIES = ("OSID", "__Secure-OSID")


def profile_path(name: str) -> Path:
    """Firefox names profile directories <random>.<name>, so profiles.ini does the lookup."""
    ini = configparser.ConfigParser()
    ini.read(PROFILES_INI)
    profiles = {ini[s]["Name"]: ini[s]["Path"] for s in ini.sections() if s.startswith("Profile")}
    if name not in profiles:
        sys.exit(f"No Firefox profile named {name!r}. Known profiles: {', '.join(profiles)}")
    return FIREFOX_DIR / profiles[name]


def read_cookies(profile: Path) -> tuple[str, float]:
    """The Cookie header sent to gemini.google.com, plus how recently the profile used it."""
    db = profile / "cookies.sqlite"
    if not db.exists():
        sys.exit(f"{profile} has no cookies.sqlite - has this profile ever been run?")

    places = ",".join("?" * len(SEND_HOSTS))
    with tempfile.NamedTemporaryFile(suffix=".sqlite", delete=False) as tmp:
        tmp_path = tmp.name
    try:
        # Copied because Firefox holds a lock on the live database.
        shutil.copyfile(db, tmp_path)
        rows = sqlite3.connect(tmp_path).execute(
            f"""
            SELECT name, value, lastAccessed/1000000, COALESCE(originAttributes, '')
            FROM moz_cookies
            WHERE host IN ({places})
            ORDER BY lastAccessed DESC
            """,
            SEND_HOSTS,
        ).fetchall()
    finally:
        Path(tmp_path).unlink(missing_ok=True)

    # A container holds its own cookies, so a profile can carry several accounts at once.
    # Mixing them makes a header no browser would ever send, so only the container whose
    # __Secure-1PSID was used last is read.
    newest_psid: dict[str, float] = {}
    for name, _value, last_used, origin in rows:
        if name == REQUIRED:
            newest_psid[origin] = max(newest_psid.get(origin, 0.0), last_used or 0)
    if not newest_psid:
        sys.exit(
            f"{profile.name} is not signed in to Google - missing {REQUIRED}.\n"
            "Log into gemini.google.com in that profile first."
        )
    origin = max(newest_psid, key=newest_psid.get)
    rows = [r for r in rows if r[3] == origin]

    # One value per name: the most recently used wins, so a rotated cookie beats a stale one.
    newest: dict[str, str] = {}
    newest_use = 0.0
    for name, value, last_used, _origin in rows:
        newest.setdefault(name, value)
        newest_use = max(newest_use, last_used or 0)

    if REQUIRED not in newest:
        sys.exit(
            f"{profile.name} is not signed in to Google - missing {REQUIRED}.\n"
            "Log into gemini.google.com in that profile first."
        )

    missing = [n for n in IMAGE_COOKIES if n not in newest]
    if missing:
        print(f"  note: {', '.join(missing)} missing; generated image downloads may fail")

    header = "; ".join(f"{name}={value}" for name, value in sorted(newest.items()))
    return header, newest_use


def write_cookies(header: str) -> None:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    tmp = COOKIE_FILE.with_suffix(".txt.tmp")
    tmp.write_text(header)
    os.chmod(tmp, 0o600)
    # Renamed, so a half-written file can never be read as valid credentials.
    tmp.replace(COOKIE_FILE)


def restart_server() -> None:
    if START_SCRIPT.exists():
        cmd = f"'{START_SCRIPT}'"
    else:
        cmd = f"cd {SERVER_DIR} && exec .venv/bin/python run.py"
    res = subprocess.run(
        [
            "bash",
            "-c",
            f"tmux kill-session -t {SESSION} 2>/dev/null; "
            f"tmux new-session -d -s {SESSION} {cmd}",
        ],
        capture_output=True,
        text=True,
    )
    print("  server restarted" if res.returncode == 0 else f"  restart failed: {res.stderr.strip()}")


def main() -> None:
    parser = argparse.ArgumentParser(
        description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter
    )
    parser.add_argument("profile", nargs="?", default=DEFAULT_PROFILE, help="Firefox profile name")
    parser.add_argument("--restart", action="store_true", help="restart Gemini-FastAPI")
    parser.add_argument(
        "--force", action="store_true", help="write even if Firefox looks staler than cookies.txt"
    )
    args = parser.parse_args()

    header, newest_use = read_cookies(profile_path(args.profile))

    # Firefox only refreshes its cookies when the profile is actually opened. If the profile
    # has not been used since the current file was written, its copy is the staler of the two,
    # and overwriting would replace working credentials with dead ones.
    if COOKIE_FILE.exists() and newest_use < COOKIE_FILE.stat().st_mtime - 60 and not args.force:
        sys.exit(
            f"{args.profile} was last used before {COOKIE_FILE} was written, so its cookies\n"
            "are the older copy. Open Firefox with that profile and visit gemini.google.com,\n"
            "then run this again - or pass --force to overwrite anyway."
        )

    # A profile untouched for days holds a session Google has likely already dropped. The
    # server refuses to start on rejected cookies, so refuse here instead of writing them.
    age_hours = (time.time() - newest_use) / 3600
    if age_hours > 24 and not args.force:
        sys.exit(
            f"{args.profile} was last used {age_hours / 24:.0f} day(s) ago, so its cookies are\n"
            "probably rejected. Open Firefox with that profile and visit gemini.google.com,\n"
            "then run this again - or pass --force to write them anyway."
        )

    write_cookies(header)

    count = header.count(";") + 1
    psid = next(p.split("=", 1)[1] for p in header.split("; ") if p.startswith(f"{REQUIRED}="))
    print(f"  {args.profile} -> {COOKIE_FILE}")
    print(f"  {count} cookies, {REQUIRED}={psid[:14]}...")
    if age_hours > 24:
        print("  warning: written with --force; the server will refuse them if Google rejects them")

    if args.restart:
        restart_server()


if __name__ == "__main__":
    main()
