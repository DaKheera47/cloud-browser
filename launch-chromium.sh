#!/bin/bash
set -euo pipefail

# Replace the LinuxServer wrapper, which passes --no-sandbox. Keep the
# profile explicit and let Chromium select its namespace sandbox.
profile_dir="$HOME/.config/chromium"
if ! pgrep -x chromium >/dev/null; then
  rm -f -- "$profile_dir"/Singleton{Cookie,Lock,Socket}
fi

exec /usr/lib/chromium/chromium \
  --password-store=basic \
  --start-maximized \
  --user-data-dir="$profile_dir" \
  "$@"
