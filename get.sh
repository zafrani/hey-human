#!/bin/bash
# One-line installer for Hey Human:
#   curl -fsSL https://raw.githubusercontent.com/zafrani/hey-human/main/get.sh | bash
# Downloads Hey Human into ~/hey-human (or updates the copy already there) and
# runs its install.sh. Set HEYHUMAN_DIR to install somewhere else.
set -euo pipefail

# Everything runs from main, called on the last line, so a download that is cut
# off part-way runs nothing at all.
main() {
  local repo="https://github.com/zafrani/hey-human.git"
  local dir="${HEYHUMAN_DIR:-$HOME/hey-human}"

  if [ "$(uname)" != "Darwin" ]; then
    echo "Hey Human only runs on macOS." >&2
    exit 1
  fi
  if ! xcode-select -p >/dev/null 2>&1; then
    echo "Hey Human needs Apple's command line tools (they provide git, Python and Swift)." >&2
    echo "Run this, finish the installer that opens, then run the Hey Human command again:" >&2
    echo "  xcode-select --install" >&2
    exit 1
  fi

  if [ -f "$dir/heyhuman.py" ] && [ -d "$dir/.git" ]; then
    echo "Updating Hey Human in $dir..."
    git -C "$dir" pull --ff-only
  elif [ -e "$dir" ]; then
    echo "$dir already exists and is not a Hey Human folder." >&2
    echo "Move it away, or choose another place:  HEYHUMAN_DIR=~/somewhere-else" >&2
    exit 1
  else
    echo "Downloading Hey Human to $dir..."
    git clone --depth 1 "$repo" "$dir"
  fi

  "$dir/install.sh"
}

main
