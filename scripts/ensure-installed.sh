#!/bin/sh
# Reinstalls Tailscale's official package if a UniFi firmware update removed it.
# Lives in /data so it survives firmware updates. Run at boot by tailscale-ensure.service.
mkdir -p /usr/share/keyrings
cp -n /data/tailscale/tailscale-archive-keyring.gpg /usr/share/keyrings/
dpkg -s tailscale >/dev/null 2>&1 || { apt-get update && apt-get install -y tailscale; }
systemctl enable --now tailscaled
