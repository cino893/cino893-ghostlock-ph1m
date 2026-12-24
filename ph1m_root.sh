#!/usr/bin/env bash
# Host-side retry wrapper for PH1M temporary root (Bash port of ph1m_root.ps1).
# Each attempt starts from a clean reboot. A failed plain-owner attempt may reset
# the TV; this wrapper waits for recovery and retries the whole sequence.
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ADB="${ADB:-}"
MAX_BOOTS=16
COMMAND=""
usage() {
    echo "Usage: $0 --command <cmd|--bridge PORT> [--adb PATH] [--max-boots N]"
}
die() { echo "[-] $*" >&2; exit 1; }
while [ $# -gt 0 ]; do
    case "$1" in
        -c|--command) [ $# -ge 2 ] || die "missing value for $1"; COMMAND="$2"; shift 2 ;;
        --command=*) COMMAND="${1#*=}"; shift ;;
        -a|--adb) [ $# -ge 2 ] || die "missing value for $1"; ADB="$2"; shift 2 ;;
        --adb=*) ADB="${1#*=}"; shift ;;
        -n|--max-boots) [ $# -ge 2 ] || die "missing value for $1"; MAX_BOOTS="$2"; shift 2 ;;
        --max-boots=*) MAX_BOOTS="${1#*=}"; shift ;;
        -h|--help) usage; exit 0 ;;
        *) die "unknown argument: $1" ;;
    esac
done
[ -n "$COMMAND" ] || { usage >&2; exit 2; }
[[ "$MAX_BOOTS" =~ ^[0-9]+$ ]] || die "max-boots must be a positive integer"
WORKER="$SCRIPT_DIR/ph1m_root_once.sh"
[ -f "$WORKER" ] || die "Missing worker: $WORKER"

wait_online() {
    local end=$((SECONDS + $1))
    while [ "$SECONDS" -lt "$end" ]; do
        if "$ADB" devices 2>/dev/null | grep -Eq '^[^[:space:]]+[[:space:]]+device([[:space:]]|$)'; then return 0; fi
        sleep 2
    done
    return 1
}

ATTEMPT=1
while [ "$ATTEMPT" -le "$MAX_BOOTS" ]; do
    echo "================ PH1M root: boot attempt $ATTEMPT/$MAX_BOOTS ================"
    ARGS=(--command "$COMMAND")
    [ -n "$ADB" ] && ARGS+=(--adb "$ADB")
    RC=0
    bash "$WORKER" "${ARGS[@]}" || RC=$?
    if [ "$RC" -eq 0 ]; then echo "[+] SUCCESS on boot attempt $ATTEMPT"; exit 0; fi
    echo "[!] Attempt $ATTEMPT failed (exit $RC). Waiting for TV recovery before next clean boot..."
    if [ -n "$ADB" ] && ! wait_online 120; then echo '[!] TV still offline after 120s'; echo "[!] TIP: set ADB=/path/to/adb or pass --adb PATH"; fi
    if [ -z "$ADB" ]; then echo '[!] TIP: set ADB=/path/to/adb or pass --adb PATH'; fi
    sleep 3
    ATTEMPT=$((ATTEMPT + 1))
done
echo "[-] PH1M root failed after $MAX_BOOTS clean boot attempts" >&2
exit 1
