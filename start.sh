#!/bin/bash
set -euo pipefail

for ((attempt = 0; attempt < 60; attempt++)); do
  if ip route show exact 192.0.2.1/32 | grep -q '^blackhole '; then
    exec /init
  fi
  sleep 1
done

echo 'Egress firewall is not ready; refusing to launch the browser.' >&2
exit 1
