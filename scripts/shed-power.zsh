#!/usr/bin/env zsh
set -euo pipefail

DRY_RUN=0
KILL_HELPERS=0
PAUSE_SPOTLIGHT=0
RADIOS_OFF=0
RESTORE_PMSET=0
STATE_FILE="${TMPDIR:-/tmp}/shed-power.pmset.env"

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --kill-helpers) KILL_HELPERS=1 ;;
    --pause-spotlight) PAUSE_SPOTLIGHT=1 ;;
    --radios-off) RADIOS_OFF=1 ;;
    --restore) RESTORE_PMSET=1 ;;
    *) echo "Unknown flag: $arg" >&2; exit 2 ;;
  esac
done

run_cmd() {
  if (( DRY_RUN )); then
    printf '[dry-run] %s\n' "${(j: :)${(q)@}}"
  else
    "$@"
  fi
}

if (( RESTORE_PMSET )); then
  if [[ ! -f "$STATE_FILE" ]]; then
    echo "No saved pmset snapshot at $STATE_FILE" >&2
    exit 1
  fi
  # shellcheck disable=SC1090
  source "$STATE_FILE"
  echo "Restoring battery pmset values from $STATE_FILE..."
  [[ -n "${SAVED_POWERNAP:-}" ]] && run_cmd sudo pmset -b powernap "$SAVED_POWERNAP" || true
  [[ -n "${SAVED_TCPKA:-}" ]]    && run_cmd sudo pmset -b tcpkeepalive "$SAVED_TCPKA" || true
  [[ -n "${SAVED_WOMP:-}" ]]     && run_cmd sudo pmset -b womp "$SAVED_WOMP" || true
  [[ -n "${SAVED_LPM:-}" ]]      && run_cmd sudo pmset -b lowpowermode "$SAVED_LPM" || true
  if (( PAUSE_SPOTLIGHT )); then
    run_cmd sudo mdutil -a -i on || true
  fi
  exit 0
fi

KEEP_BIDS=(
  "com.apple.Finder"
  "com.apple.Terminal"
  "com.googlecode.iterm2"
  "com.apple.loginwindow"
  "com.apple.WindowServer"
  "com.apple.dock"
  "com.apple.SystemUIServer"
)

HELPER_PATTERNS=(
  "Electron Helper"
  "Chrome Helper"
  "Code Helper"
  "Docker"
  "com.docker."
  "qemu-system"
  "com.apple.WebKit.GPU"
  "mds_stores"
)

is_kept_bid() {
  local bid="$1"
  local k
  for k in "${KEEP_BIDS[@]}"; do
    [[ "$bid" == "$k" ]] && return 0
  done
  return 1
}

# 0. Quick diagnostics (read-only)
echo "=== Active Sleep/Power Assertions ==="
pmset -g assertions | awk '/Assertion status system-wide/,0' | head -n 30 || true

# 1. Unload loaded Ollama models if CLI is present
if command -v ollama >/dev/null 2>&1; then
  while read -r model _; do
    [[ -z "$model" || "$model" == "NAME" ]] && continue
    echo "Stopping Ollama model: $model"
    run_cmd ollama stop "$model" || true
  done < <(ollama ps 2>/dev/null || true)
fi

# 2. Gracefully quit non-allowlisted GUI apps
APPS_INFO=$(osascript <<'APPLESCRIPT' 2>/dev/null || true
tell application "System Events"
  set out to {}
  repeat with p in (every application process whose background only is false)
    try
      set end of out to ((bundle identifier of p) & "\t" & (name of p) & "\t" & (unix id of p))
    end try
  end repeat
  set AppleScript's text item delimiters to linefeed
  return out as text
end tell
APPLESCRIPT
)

while IFS=$'\t' read -r bid name pid; do
  [[ -z "$bid" ]] && continue
  is_kept_bid "$bid" && continue
  if (( DRY_RUN )); then
    printf "[dry-run] quit app: %s (%s, pid %s)\n" "$name" "$bid" "$pid"
  else
    osascript -e "tell application id \"$bid\" to quit" 2>/dev/null || true
  fi
done <<< "$APPS_INFO"

sleep 2

# 3. SIGTERM remaining non-allowlisted GUI apps (still no SIGKILL)
while IFS=$'\t' read -r bid name pid; do
  [[ -z "$pid" || -z "$bid" ]] && continue
  is_kept_bid "$bid" && continue
  if kill -0 "$pid" 2>/dev/null; then
    if (( DRY_RUN )); then
      printf "[dry-run] TERM pid %s (%s)\n" "$pid" "$bid"
    else
      kill -TERM "$pid" 2>/dev/null || true
    fi
  fi
done <<< "$APPS_INFO"

# 4. Optional: TERM heavy helpers (protecting current shell and parent)
if (( KILL_HELPERS )); then
  local_pids="$$ $PPID"
  for pat in "${HELPER_PATTERNS[@]}"; do
    while read -r pid; do
      [[ -z "$pid" ]] && continue
      case " $local_pids " in *" $pid "*) continue ;; esac
      if (( DRY_RUN )); then
        printf "[dry-run] TERM helper %s (%s)\n" "$pid" "$pat"
      else
        kill -TERM "$pid" 2>/dev/null || true
      fi
    done < <(pgrep -f "$pat" 2>/dev/null || true)
  done
fi

# 5. Snapshot and apply battery pmset levers (only if sudo -n succeeds or dry-run)
if (( ! DRY_RUN )) && sudo -n true 2>/dev/null; then
  batt_block=$(pmset -g custom | awk '/Battery Power:/{f=1;next}/AC Power:/{f=0}f')
  saved_powernap=$(awk '/powernap/{print $2; exit}' <<<"$batt_block" || true)
  saved_tcpka=$(awk '/tcpkeepalive/{print $2; exit}' <<<"$batt_block" || true)
  saved_womp=$(awk '/womp/{print $2; exit}' <<<"$batt_block" || true)
  saved_lpm=$(awk '/lowpowermode/{print $2; exit}' <<<"$batt_block" || true)
  cat >"$STATE_FILE" <<EOF
SAVED_POWERNAP="${saved_powernap}"
SAVED_TCPKA="${saved_tcpka}"
SAVED_WOMP="${saved_womp}"
SAVED_LPM="${saved_lpm}"
EOF
  sudo pmset -b powernap 0 tcpkeepalive 0 womp 0 2>/dev/null || true
  sudo pmset -b lowpowermode 1 2>/dev/null || true
else
  echo "Note: run 'sudo -v' first (or apply manually) for pmset battery changes:"
  echo "  sudo pmset -b powernap 0 tcpkeepalive 0 womp 0 lowpowermode 1"
fi

# 6. Optional Spotlight indexing pause (re-enable with --restore or mdutil -a -i on)
if (( PAUSE_SPOTLIGHT )); then
  run_cmd sudo mdutil -a -i off || true
fi

# 7. Optional radios off (only if you don't need network/BT)
if (( RADIOS_OFF )); then
  run_cmd networksetup -setairportpower en0 off || true
  if command -v blueutil >/dev/null 2>&1; then
    run_cmd blueutil --power 0 || true
  fi
fi
