#!/usr/bin/env bash
# Offer to update when a newer release is out, then to attach to a tmux session, then to
# log out when it ends.
# Usage: piconnect-tmux.sh [session-name] [seconds]
# Exit status: 0 = caller should log out, 1 = stay in the shell

TMUX_SESSION="${1:-"piconn"}"
WAIT_SECONDS="${2:-3}"

# Release tag this copy was installed from; set by piconnect-tmux-install.sh. Empty skips the update check.
TAG=""
LATEST_RELEASE_API="https://api.github.com/repos/r4d01/piconnect-app/releases/latest"
UPDATE_PROMPT_SECONDS=10
INSTALL_CMD="curl -fsSL https://raw.githubusercontent.com/r4d01/piconnect-app/main/extras/piconnect-tmux-install.sh | bash"

# If a newer release than TAG is out, print the update command and count down; pressing y
# runs it, anything else or the countdown ending skips it. After updating, ask the user to
# reconnect and log out (exit 0), unless they cancel (exit 1). Gives up quickly when offline.
check_update() {
    local latest
    # INSTALL_CMD needs curl, so there's no point checking without it
    [ -n "${TAG}" ] && command -v curl >/dev/null 2>&1 || return 0
    # Same tag_name parsing as piconnect-tmux-install.sh; keep them in sync
    latest="$(curl -fsSL --max-time 2 "${LATEST_RELEASE_API}" 2>/dev/null |
        sed -n 's/^ *"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
    [ -n "${latest}" ] && [ "${latest}" != "${TAG}" ] || return 0

    printf 'piconnect-tmux %s is available (installed: %s). Update command:\n  %s\n' \
        "${latest}" "${TAG}" "${INSTALL_CMD}"
    countdown "Skipping update" "${UPDATE_PROMPT_SECONDS}" "press y to update, Enter or Esc to skip" "yY"
    if [ -z "${COUNTDOWN_KEY}" ]; then
        echo "Update skipped."
        return 0
    fi
    if ! bash -o pipefail -c "${INSTALL_CMD}"; then
        echo "Update failed; continuing with ${TAG}."
        return 0
    fi
    echo "Updated to ${latest}. Reconnect to use the new version."
    offer_logout
}

# Count down to logging out: exit 0 (caller logs out), or exit 1 (stay) if cancelled.
offer_logout() {
    countdown "Logging out" && exit 0
    echo "Logout cancelled."
    exit 1
}

# countdown MESSAGE [SECONDS] [HINT] [KEYS]
# Returns 0 if the countdown finishes or Enter skips the wait, or 1 if stopped by Esc or one of
# KEYS. The key that stopped it is left in COUNTDOWN_KEY (empty for Esc). Other keys are ignored.
countdown() {
    local i j key
    COUNTDOWN_KEY=""
    for ((i = ${2:-${WAIT_SECONDS}}; i > 0; i--)); do
        printf '\r\033[K%s in %d... (%s) ' "${1}" "${i}" "${3:-"press Enter to continue, Esc to cancel"}"
        # Poll in tenths of a second so a key stops the countdown promptly
        for ((j = 0; j < 10; j++)); do
            key=""
            # Enter ends the read with nothing in key; a timeout returns non-zero instead
            if read -rsn1 -t 0.1 key && [ -z "${key}" ]; then
                printf '\r\033[K'
                return 0
            fi
            if [ "${key}" = $'\e' ]; then
                # Esc alone sends just this byte; arrows and other special keys send more right after
                if read -rsn1 -t 0.01; then
                    while read -rsn1 -t 0.01; do :; done
                    continue
                fi
                printf '\r\033[K'
                return 1
            fi
            if [[ -n "${key}" && "${4:-}" == *"${key}"* ]]; then
                COUNTDOWN_KEY="${key}"
                printf '\r\033[K'
                return 1
            fi
        done
    done
    printf '\r\033[K'
    return 0
}

# Only run in Raspberry Pi Connect remote shells, outside tmux, with tmux installed
[ -n "${CONNECT_TTY}" ] || exit 1
[ -z "${TMUX}" ] || exit 1
command -v tmux >/dev/null 2>&1 || exit 1

check_update

if ! countdown "Attaching to tmux session ${TMUX_SESSION}"; then
    printf "\rSkipped tmux. Run 'tmux new -A -s \"%s\"' to attach later." "${TMUX_SESSION}"
    sleep 2
    printf '\r\033[K'
    exit 1
fi

# IGNOREEOF=1 is set only in the new session's environment, so its shells need Ctrl+D twice to
# exit, which keeps one stray Ctrl+D from ending the session.
# The remote shell runs inside the rpi-connect systemd user service, and so would a tmux server
# started from it, so restarting Pi Connect would kill the session. Start a missing session in
# its own systemd scope instead. If that fails, the attach below creates it the old way.
if ! tmux has-session -t "=${TMUX_SESSION}" 2>/dev/null && command -v systemd-run >/dev/null 2>&1; then
    systemd-run --user --scope --quiet --collect \
        tmux new -d -s "${TMUX_SESSION}" -e IGNOREEOF=1 >/dev/null 2>&1 || true
fi

# Attach to the session, or create it if it still doesn't exist
tmux new -A -s "${TMUX_SESSION}" -e IGNOREEOF=1 || exit 1

offer_logout