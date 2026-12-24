#!/bin/sh
# Reinstalls Tailscale's official package if a UniFi firmware update removed it.
# Lives in /data so it survives firmware updates. Run at boot by tailscale-ensure.service.
# Safe to run by hand at any time. Exits non-zero on failure so systemd retries it.
set -eu

DATA=/data/tailscale
UNIT=/etc/systemd/system/tailscale-ensure.service

# Put back a file from its copy in /data, but only if it's missing or empty.
restore() {
  if [ ! -s "$2" ] && [ -s "$DATA/$1" ]; then
    mkdir -p "$(dirname "$2")"
    install -m 0644 "$DATA/$1" "$2"
    echo "Restored $2"
  fi
}

# "dpkg -s" also succeeds for half-installed and removed packages, so check the exact status.
installed() {
  [ "$(dpkg-query -W -f='${Status}' tailscale 2>/dev/null)" = "install ok installed" ]
}

restore tailscale-archive-keyring.gpg /usr/share/keyrings/tailscale-archive-keyring.gpg
restore tailscale.list /etc/apt/sources.list.d/tailscale.list
# Must be in place before the install, so tailscaled starts with its state file in /data.
restore tailscaled.default /etc/default/tailscaled
restore tailscale-ensure.service "$UNIT"

if ! installed; then
  # A failure in an unrelated repository shouldn't block this. The install below decides.
  apt-get update || echo "apt-get update reported errors, trying the install anyway" >&2
  # Keep our edited /etc/default/tailscaled: dpkg would otherwise ask, and nobody can answer at boot.
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    -o DPkg::Lock::Timeout=300 \
    -o Dpkg::Options::=--force-confdef \
    -o Dpkg::Options::=--force-confold \
    tailscale
fi

systemctl daemon-reload
if [ -s "$UNIT" ]; then
  systemctl enable tailscale-ensure.service
fi
systemctl enable --now tailscaled
