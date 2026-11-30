#!/usr/bin/env bash
# Offer to attach to a tmux session, then offer to log out when it ends.
# Usage: piconnect-tmux.sh [session-name] [seconds]
# Exit status: 0 = caller should log out, 1 = stay in the shell

TMUX_SESSION="${1:-"piconn"}"
WAIT_SECONDS="${2:-3}"

# Release tag this copy was installed from; set by piconnect-tmux-install.sh. Empty skips the update check.
TAG=""
LATEST_RELEASE_API="https://api.github.com/repos/r4d01/piconnect-app/releases/latest"
UPDATE_PROMPT_SECONDS=10
INSTALL_CMD="curl -fsSL https://raw.githubusercontent.com/r4d01/piconnect-app/main/extras/piconnect-tmux-install.sh | bash"

# check_update [script arguments]
# If a newer release than TAG is out, print the update command and ask before running it;
# no answer within UPDATE_PROMPT_SECONDS means no. After updating, restart as the new version.
# Gives up quickly when offline.
check_update() {
    local latest key
    [ -n "${TAG}" ] || return 0
    if command -v curl >/dev/null 2>&1; then
        latest="$(curl -fsSL --max-time 2 "${LATEST_RELEASE_API}" 2>/dev/null)"
    elif command -v wget >/dev/null 2>&1; then
        latest="$(wget -qO- --timeout=2 "${LATEST_RELEASE_API}" 2>/dev/null)"
    else
        return 0
    fi
    latest="$(printf '%s\n' "${latest}" | sed -n 's/^ *"tag_name": *"\([^"]*\)".*/\1/p' | head -n 1)"
    [ -n "${latest}" ] && [ "${latest}" != "${TAG}" ] || return 0

    printf 'piconnect-tmux %s is available (installed: %s). Update command:\n  %s\n' \
        "${latest}" "${TAG}" "${INSTALL_CMD}"
    printf 'Update now? [y/N] (%ds) ' "${UPDATE_PROMPT_SECONDS}"
    if ! read -rsn1 -t "${UPDATE_PROMPT_SECONDS}" key || [[ "${key}" != [yY] ]]; then
        echo
        echo "Update skipped."
        return 0
    fi
    echo
    if bash -o pipefail -c "${INSTALL_CMD}"; then
        exec "${HOME}/.local/bin/piconnect-tmux.sh" "$@"
    fi
    echo "Update failed; continuing with ${TAG}."
}

# countdown MESSAGE
# Returns 0 if the countdown finishes, or 1 if a key was pressed to cancel.
countdown() {
    local i
    for ((i = WAIT_SECONDS; i > 0; i--)); do
        printf '\r%s in %d... (press any key to cancel) ' "${1}" "${i}"
        if read -rsn1 -t 1; then
            # Discard leftover bytes from keys like arrows that send several characters
            while read -rsn1 -t 0.01; do :; done
            printf '\r\033[K'
            return 1
        fi
    done
    printf '\r\033[K'
    return 0
}

# Only run in Raspberry Pi Connect remote shells, outside tmux, with tmux installed
[ -n "${CONNECT_TTY}" ] || exit 1
[ -z "${TMUX}" ] || exit 1
command -v tmux >/dev/null 2>&1 || exit 1

check_update "$@"

if ! countdown "Attaching to tmux session ${TMUX_SESSION}"; then
    printf "\rSkipped tmux. Run 'tmux new -A -s \"%s\"' to attach later." "${TMUX_SESSION}"
    sleep 2
    printf '\r\033[K'
    exit 1
fi

# attach to session or create it
tmux new -A -s "${TMUX_SESSION}" || exit 1

if ! countdown "Logging out"; then
    echo "Logout cancelled."
    exit 1
fi

exit 0