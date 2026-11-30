#!/usr/bin/env bash
# Install piconnect-tmux.sh into ~/.local/bin and add (or replace) its section in ~/.bashrc.
# Uses the files next to this script, or downloads them from the latest GitHub release when run as:
#   curl -fsSL https://raw.githubusercontent.com/r4d01/piconnect-app/main/extras/piconnect-tmux-install.sh | bash
# The release tag is written into the installed script, which uses it to spot newer releases.

set -euo pipefail

REPO_RAW="https://raw.githubusercontent.com/r4d01/piconnect-app"
LATEST_RELEASE_API="https://api.github.com/repos/r4d01/piconnect-app/releases/latest"
BIN="${HOME}/.local/bin/piconnect-tmux.sh"
RC="${HOME}/.bashrc"
BACKUP="${HOME}/.bashrc.piconnect-tmux.bak"
START="# piconnect section start"
END="# piconnect section end"

tmp_dir="$(mktemp -d)"
trap 'rm -rf "${tmp_dir}"' EXIT

# download URL FILE
download() {
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL "$1" -o "$2"
    elif command -v wget >/dev/null 2>&1; then
        wget -qO "$2" "$1"
    else
        echo "Neither curl nor wget is installed." >&2
        exit 1
    fi
}

# Find the source files: next to this script, or from GitHub
src_dir=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
    src_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fi
# Local files get no tag, which turns the installed script's update check off
tag=""
if [ -z "${src_dir}" ] || [ ! -f "${src_dir}/piconnect-tmux.sh" ] || [ ! -f "${src_dir}/piconnect-tmux.bashrc" ]; then
    download "${LATEST_RELEASE_API}" "${tmp_dir}/release.json"
    # Same tag_name parsing as piconnect-tmux.sh; keep them in sync
    tag="$(sed -n 's/^ *"tag_name": *"\([^"]*\)".*/\1/p' "${tmp_dir}/release.json" | head -n 1)"
    [ -n "${tag}" ] || { echo "Could not find the latest release tag." >&2; exit 1; }
    echo "Downloading ${tag} from ${REPO_RAW}"
    src_dir="${tmp_dir}/src"
    mkdir -p "${src_dir}"
    download "${REPO_RAW}/${tag}/extras/piconnect-tmux.sh" "${src_dir}/piconnect-tmux.sh"
    download "${REPO_RAW}/${tag}/extras/piconnect-tmux.bashrc" "${src_dir}/piconnect-tmux.bashrc"
fi
# The tag goes into a sed replacement and a shell string, so allow only plain characters
[[ "${tag}" =~ ^[A-Za-z0-9._-]*$ ]] || { echo "Unexpected tag '${tag}'." >&2; exit 1; }
snippet="${src_dir}/piconnect-tmux.bashrc"
[ -s "${snippet}" ] || { echo "${snippet} is empty." >&2; exit 1; }

# Install the script with the tag filled in
sed "s/^TAG=.*/TAG=\"${tag}\"/" "${src_dir}/piconnect-tmux.sh" >"${tmp_dir}/piconnect-tmux.sh"
install -D -m 755 "${tmp_dir}/piconnect-tmux.sh" "${BIN}"
echo "Installed ${BIN} (${tag:-no release tag, update check off})"

# Add or replace the section in .bashrc
touch "${RC}"
cp "${RC}" "${BACKUP}"
new_rc="${tmp_dir}/bashrc"

if grep -qxF "${START}" "${RC}"; then
    # Replace every marked section's body with the snippet (keeping only the first section)
    if ! awk -v start="${START}" -v end="${END}" '
        NR == FNR { body = body $0 "\n"; next }
        $0 == start {
            if (!done) printf "%s\n%s%s\n", start, body, end
            done = 1; skip = 1; next
        }
        skip && $0 == end { skip = 0; next }
        skip { next }
        { print }
        END { if (skip) exit 2 }
    ' "${snippet}" "${RC}" >"${new_rc}"; then
        echo "${RC} has '${START}' without a matching '${END}'; fix it by hand. Nothing changed." >&2
        exit 1
    fi
    action="Replaced"
else
    { cat "${RC}"; printf '\n%s\n' "${START}"; awk 1 "${snippet}"; printf '%s\n' "${END}"; } >"${new_rc}"
    action="Added"
fi

# Overwrite in place to keep the file's permissions and any symlink
cat "${new_rc}" >"${RC}"
echo "${action} the piconnect section in ${RC} (backup: ${BACKUP})"
echo "It takes effect in new Raspberry Pi Connect remote shells."