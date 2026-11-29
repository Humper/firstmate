#!/usr/bin/env bash
# Live driver: real bin/fm-lock.sh against a disposable lab home.
# Usage: drive-reused-pid.sh <repo-root> <label>
set -u
ROOT=$1; LABEL=$2
LAB=$(mktemp -d "${TMPDIR:-/tmp}/fm-lab.XXXXXX")
"$ROOT/bin/fm-lab-home.sh" create "$LAB" >/dev/null 2>&1 || true
mkdir -p "$LAB/state" "$LAB/xbin"
ln -s /bin/bash "$LAB/xbin/claude"
CL="$LAB/xbin/claude"
STANDIN=; OWNER=
reap() { for p in $STANDIN $OWNER; do pkill -P "$p" 2>/dev/null; kill "$p" 2>/dev/null; done; }
trap 'reap; rm -rf "$LAB"' EXIT
E() { env -u NO_MISTAKES_GATE -u FM_GATE_REFUSE_BYPASS -u FM_ROOT_OVERRIDE -u FM_STATE_OVERRIDE -u FM_DATA_OVERRIDE -u FM_CONFIG_OVERRIDE -u FM_PROJECTS_OVERRIDE -u CLAUDE_CODE_SESSION_ID -u CLAUDE_PID FM_HOME="$LAB" "$@"; }
session() { E "$CL" -c 'CLAUDE_CODE_SESSION_ID='"$1"' CLAUDE_PID=$$ "$0"; echo "  [exit $?] session-pid=$$"' "$ROOT/bin/fm-lock.sh" 2>&1; }
status() { E "$ROOT/bin/fm-lock.sh" status 2>&1; }
show() { echo "  files: .lock=$(cat $LAB/state/.lock 2>/dev/null) .lock-session=$(cat $LAB/state/.lock-session 2>/dev/null) .lock-start=$(cat $LAB/state/.lock-start 2>/dev/null || echo '<none>')"; }
starttime() { E bash -c '. "$0/bin/fm-wake-lib.sh"; fm_pid_start_time '"$1" "$ROOT" 2>/dev/null || echo '?'; }
echo "=== [$LABEL] $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null) lab home $LAB"
echo "--- S1: fresh acquisition by a claude session records its start time"
session S-first; show
echo "--- S2: reboot - .lock names a pid now held by a NEW live claude-named process; .lock-start is the previous boot's"
"$CL" -c 'sleep 600; exit 0' </dev/null >/dev/null 2>&1 & STANDIN=$!
sleep 0.2
echo "  stand-in pid $STANDIN live start time: $(starttime $STANDIN)"
printf '%s\n' "$STANDIN" > $LAB/state/.lock; printf 'S-oldboot\n' > $LAB/state/.lock-session
printf '%s proc-starttime=1\n' "$STANDIN" > $LAB/state/.lock-start; show
echo "  status: $(status)"
session S-newboot; show
pkill -P $STANDIN; kill $STANDIN; STANDIN=
echo "--- S3: adversarial - genuine live owner session holds the lock; a second session must be refused"
E "$CL" -c 'CLAUDE_CODE_SESSION_ID=S-owner CLAUDE_PID=$$ "$0"; sleep 600; exit 0' "$ROOT/bin/fm-lock.sh" </dev/null >$LAB/owner.out 2>&1 &
for i in $(seq 50); do grep -q acquired $LAB/owner.out 2>/dev/null && break; sleep 0.1; done
OWNER=$(cat $LAB/state/.lock)
echo "  owner output: $(cat $LAB/owner.out); owner live start: $(starttime $OWNER)"; show
echo "  status: $(status)"
session S-intruder; show
echo "--- S4: adversarial - a ps-lstart-format record beside the live owner is not compared; owner keeps the lock"
printf '%s Thu Jan  1 00:00:01 1970\n' "$OWNER" > $LAB/state/.lock-start; show
echo "  status: $(status)"
session S-intruder2; show
echo "=== done"
