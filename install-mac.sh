#!/usr/bin/env bash
set -euo pipefail

dry_run=0
home_dir="$HOME"
email=""
contractor_ok=0

usage() {
  cat <<'EOF'
usage: ./install-mac.sh [--dry-run] [--home <path>] [--email <user@corfai.com|user@corf.ai>] [--contractor-ok]

Checks Mac tooling, GitHub auth, SSH key setup, and private CAP root clone.
Dry-run mode prints planned actions and does not mutate the machine.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run)
      dry_run=1
      shift
      ;;
    --home)
      home_dir="${2:-}"
      shift 2
      ;;
    --email)
      email="${2:-}"
      shift 2
      ;;
    --contractor-ok)
      contractor_ok=1
      shift
      ;;
    --help|-h)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [[ -n "$email" ]]; then
  if [[ ! "$email" =~ @corfai\.com$ && ! "$email" =~ @corf\.ai$ && "$contractor_ok" -ne 1 ]]; then
    echo "invalid Corfai email domain: $email" >&2
    echo "Expected @corfai.com or @corf.ai, unless Adam approved --contractor-ok." >&2
    exit 1
  fi
fi

ssh_dir="$home_dir/.ssh"
ssh_key="$ssh_dir/id_ed25519_corfai_cap"
root_dir="$home_dir/corfai-cap-root"

run() {
  if [[ "$dry_run" -eq 1 ]]; then
    printf 'dry-run: %q' "$1"
    shift || true
    for arg in "$@"; do
      printf ' %q' "$arg"
    done
    printf '\n'
  else
    shift || true
    "$@"
  fi
}

have() {
  command -v "$1" >/dev/null 2>&1
}

echo "Corfai CAP bootstrap"
echo "home: $home_dir"
[[ -n "$email" ]] && echo "email: $email"

if ! have git; then
  echo "git missing; Apple Command Line Tools may prompt for install."
  run "xcode-select" xcode-select --install
fi

if ! have brew; then
  echo "Homebrew missing; install from https://brew.sh if prompted."
else
  echo "brew: present"
fi

for tool in git gh node npm; do
  if have "$tool"; then
    echo "$tool: present"
  else
    echo "$tool: missing"
  fi
done

if have npm; then
  run "npm" npm install -g @eve-horizon/cli@latest @corfai/cim-cli@latest @anthropic-ai/claude-code@latest
else
  echo "npm missing; Eve CLI, @corfai/cim-cli, and Claude Code install skipped."
fi

if [[ ! -f "$ssh_key" ]]; then
  echo "SSH key target: $ssh_key"
  if [[ "$dry_run" -eq 1 ]]; then
    echo "dry-run: would create SSH key and public key at $ssh_key.pub"
    echo "dry-run: fingerprint would be available after key generation"
  else
    mkdir -p "$ssh_dir"
    ssh-keygen -t ed25519 -f "$ssh_key" -N "" -C "${email:-corfai-cap-user}"
  fi
else
  echo "SSH key exists: $ssh_key"
  ssh-keygen -lf "$ssh_key.pub" 2>/dev/null || true
fi

if have gh; then
  run "gh auth login" gh auth login
  if [[ -f "$ssh_key.pub" ]]; then
    run "gh ssh-key add" gh ssh-key add "$ssh_key.pub" --title "Corfai CAP $(hostname)"
  else
    echo "GitHub SSH key add waits until $ssh_key.pub exists."
  fi
else
  echo "gh missing; install GitHub CLI before authentication."
fi

if [[ -d "$root_dir/.git" ]]; then
  echo "root repo already cloned: $root_dir"
else
  run "git clone" git clone git@github.com:corfai/corfai-cap-root.git "$root_dir"
fi

cat <<EOF

Next steps:
  cd "$root_dir"
  claude                # start Claude Code in this repo
  # then, inside Claude, run:  /bootstrap
  # (see GETTING-STARTED.md for the full first-CIM walkthrough)
EOF
