#!/usr/bin/env bash
# Exercises ccfind against a fabricated session store, so CI needs no real Claude Code data.
set -uo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
CCFIND="$ROOT/bin/ccfind"

TMP=$(mktemp -d) || exit 1
trap 'rm -rf "$TMP"' EXIT

export CLAUDE_CONFIG_DIR="$TMP/cfg"
export CCFIND_NO_UPDATE_CHECK=1
export NO_COLOR=1

mkdir -p "$CLAUDE_CONFIG_DIR/projects/-tmp-demo"
cat > "$CLAUDE_CONFIG_DIR/projects/-tmp-demo/s1.jsonl" <<'JSON'
{"type":"user","origin":{"kind":"human"},"timestamp":"2026-01-02T03:04:05.000Z","cwd":"/tmp/demo","sessionId":"11111111-1111-1111-1111-111111111111","message":{"role":"user","content":"teach me about widgets"}}
{"type":"user","origin":{"kind":"human"},"timestamp":"2026-01-02T03:05:05.000Z","cwd":"/tmp/demo","sessionId":"11111111-1111-1111-1111-111111111111","message":{"role":"user","content":"<command-message>deploy</command-message><command-name>/deploy</command-name><command-args>prod</command-args>"}}
{"type":"user","origin":{"kind":"human"},"timestamp":"2026-01-02T03:06:05.000Z","cwd":"/tmp/demo","sessionId":"11111111-1111-1111-1111-111111111111","message":{"role":"user","content":"demo-multi one"}}
{"type":"user","origin":{"kind":"human"},"timestamp":"2026-01-02T03:07:05.000Z","cwd":"/tmp/demo","sessionId":"11111111-1111-1111-1111-111111111111","message":{"role":"user","content":"demo-multi two"}}
{"type":"user","origin":{"kind":"human"},"timestamp":"2026-01-03T09:00:00.000Z","cwd":"/tmp/demo","sessionId":"22222222-2222-2222-2222-222222222222","message":{"role":"user","content":[{"type":"text","text":"שלום widgets in an array block"}]}}
{"type":"user","message":{"role":"user","content":[{"tool_use_id":"t1","type":"tool_result","content":"widgets tool output that must not be indexed"}]}}
{"type":"assistant","message":{"role":"assistant","content":"widgets assistant text that must not be indexed"}}
not valid json at all
JSON

# Claude Code before ~2.1.181 wrote no origin field on any entry.
mkdir -p "$CLAUDE_CONFIG_DIR/projects/-tmp-legacy"
cat > "$CLAUDE_CONFIG_DIR/projects/-tmp-legacy/s3.jsonl" <<'JSON'
{"type":"user","timestamp":"2025-06-01T10:00:00.000Z","cwd":"/tmp/legacy","sessionId":"33333333-3333-3333-3333-333333333333","message":{"role":"user","content":"gizmo legacy typed prompt"}}
{"type":"user","isMeta":true,"timestamp":"2025-06-01T10:01:00.000Z","cwd":"/tmp/legacy","sessionId":"33333333-3333-3333-3333-333333333333","message":{"role":"user","content":"gizmo meta caveat"}}
{"type":"user","isCompactSummary":true,"timestamp":"2025-06-01T10:02:00.000Z","cwd":"/tmp/legacy","sessionId":"33333333-3333-3333-3333-333333333333","message":{"role":"user","content":"gizmo compaction summary"}}
{"type":"user","timestamp":"2025-06-01T10:03:00.000Z","cwd":"/tmp/legacy","sessionId":"33333333-3333-3333-3333-333333333333","message":{"role":"user","content":"<local-command-stdout>gizmo stdout</local-command-stdout>"}}
{"type":"user","isSidechain":true,"timestamp":"2025-06-01T10:04:00.000Z","cwd":"/tmp/legacy","sessionId":"44444444-4444-4444-4444-444444444444","message":{"role":"user","content":"gizmo subagent brief"}}
{"type":"user","origin":{"kind":"task-notification"},"timestamp":"2025-06-01T10:05:00.000Z","cwd":"/tmp/legacy","sessionId":"55555555-5555-5555-5555-555555555555","message":{"role":"user","content":"gizmo task notification"}}
JSON

fails=0
check() {
  if [ "$1" -eq 0 ]; then
    printf '  ok   %s\n' "$2"
  else
    printf '  FAIL %s\n' "$2"
    fails=$((fails + 1))
  fi
}

out=$("$CCFIND" -l widgets 2>&1)
case "$out" in *"teach me about widgets"*) check 0 "renders a matching prompt" ;;
                                        *) check 1 "renders a matching prompt"; echo "$out" ;; esac
case "$out" in *"/tmp/demo"*) check 0 "renders the session directory" ;;
                           *) check 1 "renders the session directory" ;; esac
case "$out" in *"שלום"*) check 0 "renders non-ASCII prompt text" ;;
                      *) check 1 "renders non-ASCII prompt text" ;; esac
case "$out" in *"tool output"*|*"assistant text"*) check 1 "indexes only typed prompts" ;;
                                                *) check 0 "indexes only typed prompts" ;; esac

# Both sessions mention widgets; one row each, never two rows for one session.
rows=$(printf '%s\n' "$out" | grep -cE '^ +[0-9]+  [~/]')
[ "$rows" -eq 2 ]
check $? "one row per session (got $rows, want 2)"

out=$("$CCFIND" -l deploy 2>&1)
case "$out" in *"/deploy prod"*) check 0 "slash commands render as typed" ;;
                              *) check 1 "slash commands render as typed"; echo "$out" ;; esac
case "$out" in *"command-name"*) check 1 "no raw command XML leaks" ;;
                              *) check 0 "no raw command XML leaks" ;; esac

out=$("$CCFIND" -l gizmo 2>&1)
case "$out" in *"gizmo legacy typed prompt"*) check 0 "indexes prompts from logs without an origin" ;;
                                           *) check 1 "indexes prompts from logs without an origin"; echo "$out" ;; esac
case "$out" in *meta*|*compaction*|*stdout*|*subagent*|*notification*) check 1 "skips non-typed entries in origin-less logs"; echo "$out" ;;
                                                                    *) check 0 "skips non-typed entries in origin-less logs" ;; esac

"$CCFIND" --version | grep -qE '^ccfind [0-9]+\.[0-9]+\.[0-9]+$'
check $? "--version prints a semver"

# The picker draws one frame per keystroke; CCFIND_TUI_FRAME renders exactly one
# so it can be asserted on without a terminal.
frame=$(CCFIND_TUI_FRAME=1 "$CCFIND" widgets 2>&1)
case "$frame" in *"enter resume"*) check 0 "picker frame shows the key hints" ;;
                               *) check 1 "picker frame shows the key hints"; echo "$frame" ;; esac
case "$frame" in *"1 of 2"*) check 0 "picker frame shows the position" ;;
                          *) check 1 "picker frame shows the position" ;; esac
case "$frame" in *"▶"*) check 0 "picker frame marks the selection" ;;
                     *) check 1 "picker frame marks the selection" ;; esac

frame2=$(CCFIND_TUI_FRAME=1 CCFIND_TUI_FRAME_SEL=2 "$CCFIND" widgets 2>&1)
case "$frame2" in *"2 of 2"*) check 0 "picker frame follows the selection" ;;
                           *) check 1 "picker frame follows the selection" ;; esac

# The command-line query seeds the picker's search box, and filtering happens
# in the renderer against the whole index.
case "$frame" in *"› widgets"*) check 0 "search box is seeded from the command line" ;;
                             *) check 1 "search box is seeded from the command line" ;; esac
case "$frame" in *"type to search"*) check 0 "picker advertises live search" ;;
                                  *) check 1 "picker advertises live search" ;; esac

empty=$(CCFIND_TUI_FRAME=1 "$CCFIND" zzzz-no-such-prompt-zzzz 2>&1)
case "$empty" in *"nothing matches"*) check 0 "picker shows an empty state" ;;
                                   *) check 1 "picker shows an empty state" ;; esac

# One session, two matching prompts: the search must still yield a single row.
rows=$(CCFIND_NO_TUI=1 "$CCFIND" -l demo-multi 2>/dev/null | grep -cE '^ +[0-9]+  [~/]')
[ "$rows" -le 1 ]
check $? "a session with several matching prompts yields one row (got $rows)"

# The highlighted session unfolds its other matching prompts as a tree.
tree=$(CCFIND_TUI_FRAME=1 "$CCFIND" demo-multi 2>&1)
case "$tree" in *"└─ "*"demo-multi one"*) check 0 "highlighted session unfolds its other matches" ;;
                                         *) check 1 "highlighted session unfolds its other matches"; echo "$tree" ;; esac
case "$tree" in *"+1 more"*) check 0 "a session row counts its other matches" ;;
                          *) check 1 "a session row counts its other matches" ;; esac
tree=$(CCFIND_TUI_FRAME=1 "$CCFIND" tmp/demo 2>&1)
case "$tree" in *"└─ "*|*"more"*) check 1 "a folder-name match does not unfold every prompt"; echo "$tree" ;;
                              *) check 0 "a folder-name match does not unfold every prompt" ;; esac

# A short terminal must drop items rather than overflow it.
tall=$(CCFIND_TUI_FRAME=1 LINES=40 "$CCFIND" widgets 2>&1 | wc -l | tr -d ' ')
short=$(CCFIND_TUI_FRAME=1 LINES=9 "$CCFIND" widgets 2>&1 | wc -l | tr -d ' ')
[ "$short" -lt "$tall" ] && [ "$short" -le 9 ]
check $? "frame shrinks to fit a short terminal ($short lines at 9 rows, $tall at 40)"

CCFIND_NO_TUI=1 "$CCFIND" widgets >/dev/null 2>&1
check $? "CCFIND_NO_TUI falls back to the plain list"

"$CCFIND" --help | grep -q 'usage:'
check $? "--help prints usage"

"$CCFIND" -l zzzz-no-such-prompt-zzzz >/dev/null 2>&1
[ $? -eq 1 ]
check $? "exits 1 when nothing matches"

# A second run must reuse the index rather than rebuild it.
before=$(wc -l < "$CLAUDE_CONFIG_DIR/ccfind-cache/index.tsv")
"$CCFIND" -l widgets >/dev/null 2>&1
after=$(wc -l < "$CLAUDE_CONFIG_DIR/ccfind-cache/index.tsv")
[ "$before" -eq "$after" ]
check $? "incremental refresh does not duplicate rows ($before then $after)"

if [ "$fails" -eq 0 ]; then
  echo "all checks passed"
else
  echo "$fails check(s) failed"
  exit 1
fi
