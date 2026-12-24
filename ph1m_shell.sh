#!/usr/bin/env bash
# PH1M temporary root shell over an ADB-forwarded loopback TCP bridge.
# Bash port of ph1m_shell.ps1 for Linux/macOS (and Git Bash/WSL with adb).
# Default: clean reboot + retry + exploit + adb forward + interactive uid=0 shell.
# -e/--execute CMD may be repeated: all commands run in ONE root shell session.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-}"
PORT=12345
MAX_BOOTS=16
EXECUTE=()
usage() {
    cat <<'EOF'
Usage: ph1m_shell.sh [--adb PATH] [--port PORT] [--max-boots N] [--execute CMD ...]
  -a, --adb PATH        adb executable (default: $ADB or adb in PATH)
  -p, --port PORT       device loopback bridge port (default 12345)
  -n, --max-boots N     fresh-boot attempts (default 16)
  -e, --execute CMD     run CMD in one root session; repeat for more commands
  -h, --help
Without --execute, opens an interactive uid=0 shell. Leave it with `exit`.
EOF
}
die() { echo "[-] $*" >&2; exit 1; }
while [ $# -gt 0 ]; do
    case "$1" in
        -a|--adb) [ $# -ge 2 ] || die "missing value for $1"; ADB="$2"; shift 2 ;;
        --adb=*) ADB="${1#*=}"; shift ;;
        -p|--port) [ $# -ge 2 ] || die "missing value for $1"; PORT="$2"; shift 2 ;;
        --port=*) PORT="${1#*=}"; shift ;;
        -n|--max-boots) [ $# -ge 2 ] || die "missing value for $1"; MAX_BOOTS="$2"; shift 2 ;;
        --max-boots=*) MAX_BOOTS="${1#*=}"; shift ;;
        -e|--execute|-c|--command) [ $# -ge 2 ] || die "missing value for $1"; EXECUTE+=("$2"); shift 2 ;;
        --execute=*|--command=*) EXECUTE+=("${1#*=}"); shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
if [ -z "$ADB" ]; then
    if command -v adb >/dev/null 2>&1; then ADB="$(command -v adb)";
    elif [ -n "${ANDROID_HOME:-}" ] && [ -x "$ANDROID_HOME/platform-tools/adb" ]; then ADB="$ANDROID_HOME/platform-tools/adb";
    elif [ -n "${ANDROID_SDK_ROOT:-}" ] && [ -x "$ANDROID_SDK_ROOT/platform-tools/adb" ]; then ADB="$ANDROID_SDK_ROOT/platform-tools/adb";
    elif [ -x "$HOME/Android/Sdk/platform-tools/adb" ]; then ADB="$HOME/Android/Sdk/platform-tools/adb";
    elif [ -x "$HOME/Library/Android/sdk/platform-tools/adb" ]; then ADB="$HOME/Library/Android/sdk/platform-tools/adb";
    else die "adb not found. Put adb in PATH or set ADB / pass --adb PATH."; fi
fi
if ! command -v "$ADB" >/dev/null 2>&1 && [ ! -x "$ADB" ]; then die "adb executable not found: $ADB"; fi
[[ "$PORT" =~ ^[0-9]+$ ]] && [ "$PORT" -ge 1024 ] && [ "$PORT" -le 65535 ] || die "Port must be integer 1024..65535"
RUNNER="$SCRIPT_DIR/ph1m_root.sh"
[ -f "$RUNNER" ] || die "Missing host-side runner: $RUNNER"

echo "[*] Starting PH1M root bridge on device loopback port $PORT (fresh boot, max $MAX_BOOTS attempts)..."
bash "$RUNNER" --command "--bridge $PORT" --adb "$ADB" --max-boots "$MAX_BOOTS" || die "Host-side runner failed"
"$ADB" forward --remove "tcp:$PORT" >/dev/null 2>&1 || true
"$ADB" forward "tcp:$PORT" "tcp:$PORT" >/dev/null || die "adb forward failed"
echo "[+] adb forward tcp:$PORT tcp:$PORT active"

if [ "${#EXECUTE[@]}" -gt 0 ]; then
    TMP=$(mktemp "${TMPDIR:-/tmp}/ph1m_cmds.XXXXXX") || die "mktemp failed"
    trap 'rm -f "$TMP"' EXIT
    for CMD in "${EXECUTE[@]}"; do printf '%s\n' "$CMD" >> "$TMP"; done
    printf '%s\n' 'echo __PH1M_DONE__' 'exit' >> "$TMP"
    echo '================ ROOT SHELL OUTPUT ================'
    "$ADB" shell "nc 127.0.0.1 $PORT" < "$TMP" 2>&1 | tr -d '\r' || true
    echo '==================================================='
    echo "[+] Commands ran in one normalized root shell session (uid=0, fresh cred slab)."
    echo "[+] Bridge stays alive on 127.0.0.1:$PORT while the holder lives; reboot to clean up."
else
    echo "[*] Opening interactive root shell (type 'exit' to leave; holder/bridge stay alive)."
    echo "[*] From another terminal you can also use: adb shell -t \"nc 127.0.0.1 $PORT\""
    "$ADB" shell -t "nc 127.0.0.1 $PORT" || true
    echo "[+] Interactive bridge session ended. Reboot the TV to remove the temporary root."
fi
