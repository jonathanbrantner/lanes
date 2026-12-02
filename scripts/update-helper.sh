#!/bin/bash
# Runs after Lanes quits and swaps in the new app. Started by Lanes itself, from a copy in a temp folder.
# Usage: update-helper.sh <pid of Lanes> <new Lanes.app> <installed Lanes.app> <work folder>
# The installed app is only replaced after the new copy has been staged next to it and passed
# `codesign --verify --deep --strict`. If any step fails the old app is put back.
set -u
PID="$1"; NEW="$2"; DEST="$3"; WORK="$4"
LOG="${LANES_UPDATE_LOG:-/dev/null}"
log() { echo "$(date '+%F %T') $*" >> "$LOG" 2>/dev/null; }

case "$DEST" in *.app) ;; *) log "refusing: destination is not an .app"; exit 2;; esac
[ -d "$NEW" ] && [ -d "$DEST" ] || { log "missing app folder"; exit 2; }

# Wait for Lanes to quit (up to 30 s). If it never does, leave everything as it is.
for _ in $(seq 1 60); do
    kill -0 "$PID" 2>/dev/null || break
    sleep 0.5
done
if kill -0 "$PID" 2>/dev/null; then log "Lanes did not quit"; exit 3; fi

STAGE="${DEST}.update-$$"
OLD="${DEST}.old-$$"
rm -rf "$STAGE" "$OLD"
if ! ditto "$NEW" "$STAGE" 2>>"$LOG" || ! codesign --verify --deep --strict "$STAGE" 2>>"$LOG"; then
    log "staging or verification failed, keeping the old app"
    rm -rf "$STAGE"
    [ -z "${LANES_NO_OPEN:-}" ] && open "$DEST"
    exit 4
fi
if ! mv "$DEST" "$OLD" 2>>"$LOG"; then
    log "could not move the old app"; rm -rf "$STAGE"; [ -z "${LANES_NO_OPEN:-}" ] && open "$DEST"; exit 5
fi
if ! mv "$STAGE" "$DEST" 2>>"$LOG"; then
    log "could not move the new app, restoring"
    mv "$OLD" "$DEST"; rm -rf "$STAGE"; [ -z "${LANES_NO_OPEN:-}" ] && open "$DEST"; exit 6
fi
rm -rf "$OLD"
case "$(basename "$WORK")" in lanes-update-*) rm -rf "$WORK";; esac
log "updated"
[ -z "${LANES_NO_OPEN:-}" ] && open "$DEST"
exit 0
