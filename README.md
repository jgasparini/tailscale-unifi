# Tailscale on a UniFi Dream Router

Run Tailscale on a UniFi Dream Router (UDR) using **Tailscale's official Debian package**, with no community install script, and keep it working across UniFi firmware updates.

The example set-up advertises only the router's own address. A remote device can then reach the UniFi management interface and nothing else on the home network. It also shows how to let one service, such as an automation bot, reach the router's web interface and nothing more. If you'd rather have full remote access to your LAN, the same steps work with a wider route (see [Step 6](#step-6-connect-the-router-to-your-tailnet)).

> **Not officially supported.** Tailscale publishes no UniFi package or guide, and Ubiquiti has no native Tailscale option. You're installing a standard Linux package on a device Ubiquiti treats as a closed appliance. Use at your own risk.

## What's in this repo

| File | Purpose |
|---|---|
| [`scripts/ensure-installed.sh`](scripts/ensure-installed.sh) | Reinstalls Tailscale at boot if a firmware update removed it |
| [`systemd/tailscale-ensure.service`](systemd/tailscale-ensure.service) | Runs that script at every boot |
| [`examples/policy.hujson`](examples/policy.hujson) | Example Tailscale access policy |

## Before you start

**Things to be aware of**

- **Firmware updates wipe installed packages.** UniFi OS keeps only `/data` and `/etc` across updates. Step 5 deals with this, but check after every update.
- **The router is your whole network.** If something goes wrong you may lose internet access until it's fixed. Do this when an outage won't matter, and with physical access to the router.
- **Never run `apt upgrade` on the router.** Install only the Tailscale package so Ubiquiti's own packages stay untouched.

**What you need**

- Admin access to the UniFi console and to the Tailscale account (Owner or Admin role).
- A computer on the home network with an SSH client.
- The router's LAN IP address, shown in UniFi Network under Settings → Networks.

**Values used below.** Replace these with your own wherever they appear.

| Placeholder | Meaning |
|---|---|
| `192.168.1.1` | The UDR's LAN IP address |
| `trixie` | Debian release name of your UniFi OS (see Step 3) |
| `tag:udr` | Tailscale tag applied to the router |
| `tag:grok-bot` | Tailscale tag for the one service allowed to reach the router |

## Step 1: Set up the Tailscale access policy

Do this first. Step 6 applies tags to the router, and Tailscale rejects any tag that isn't already defined in the policy file.

1. Go to <https://login.tailscale.com/admin/acls>. This is the **Access controls** tab of the admin console. If a visual editor opens, switch to the **JSON editor** view.
2. Look at what's already there. An untouched file is mostly comments plus one rule that lets everything reach everything. Depending on when the tailnet was created, it looks like one of these:
   ```
   "grants": [ { "src": ["*"], "dst": ["*"], "ip": ["*"] } ]
   ```
   ```
   "acls": [ { "action": "accept", "src": ["*"], "dst": ["*:*"] } ]
   ```
3. If the file is still the default, replace all of it with [`examples/policy.hujson`](examples/policy.hujson). If it's been customised, don't paste over it. Instead, add the `tagOwners` block (or add the two tags to an existing one), delete the allow-everything rule, and add the two grants in whichever style the file already uses.
4. Click **Save**. Tailscale checks the file before applying it, and if anything's wrong it names the line.

**Why this matters:** under the default rule, tagged machines can reach everything too, so a bot on your tailnet could reach every device you own. With this policy, people's own devices keep full access, the router gets no rights of its own to reach anything, and the bot can reach only the router's web interface on port 443.

## Step 2: Turn on SSH on the router

1. In the UniFi console, open the console settings (Control Plane → Console on recent versions) and switch on **SSH**.
2. Set a strong root password and keep it in your password manager.
3. From a computer on the home network:
   ```sh
   ssh root@192.168.1.1
   ```

Every command from here on runs on the router as root, so none of them need `sudo`.

## Step 3: Check the router's Debian version

```sh
cat /etc/os-release
```

Note the `VERSION_CODENAME` line. This guide uses `trixie` (Debian 13), which is what current UniFi OS runs. If yours shows something else, such as `bookworm`, use that name in Step 4. Tailscale's [package page](https://pkgs.tailscale.com/stable/) lists every release it supports.

## Step 4: Install Tailscale from the official repository

```sh
mkdir -p --mode=0755 /usr/share/keyrings
curl -fsSL https://pkgs.tailscale.com/stable/debian/trixie.noarmor.gpg \
  -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl -fsSL https://pkgs.tailscale.com/stable/debian/trixie.tailscale-keyring.list \
  -o /etc/apt/sources.list.d/tailscale.list
apt-get update && apt-get install -y tailscale
```

The two downloads add Tailscale's signing key and repository, so the package can be checked as coming from Tailscale. The last line installs the Tailscale package and nothing else.

## Step 5: Make it survive firmware updates

A firmware update removes the package and anything else outside `/data` and `/etc`. These steps keep Tailscale's identity in `/data`, along with copies of the files needed to reinstall it, and add a boot job that reinstalls the package if it's missing.

**5a. Keep Tailscale's state and set-up files in `/data`**

```sh
mkdir -p /data/tailscale
sed -i 's|^FLAGS=.*|FLAGS="--state=/data/tailscale/tailscaled.state"|' /etc/default/tailscaled
cp /usr/share/keyrings/tailscale-archive-keyring.gpg /etc/apt/sources.list.d/tailscale.list /data/tailscale/
cp /etc/default/tailscaled /data/tailscale/tailscaled.default
systemctl enable tailscaled
systemctl restart tailscaled
```

With the state file in `/data`, the router rejoins your tailnet as the same machine after a reinstall, without logging in again. The restart matters: installing the package already started Tailscale, and it only picks up the new location when it restarts.

If you change `/etc/default/tailscaled` later, copy it to `/data/tailscale/tailscaled.default` again.

**5b. Add the reinstall script and boot job**

```sh
curl -fsSL https://raw.githubusercontent.com/jgasparini/tailscale-unifi/main/scripts/ensure-installed.sh \
  -o /data/tailscale/ensure-installed.sh
chmod +x /data/tailscale/ensure-installed.sh

curl -fsSL https://raw.githubusercontent.com/jgasparini/tailscale-unifi/main/systemd/tailscale-ensure.service \
  -o /data/tailscale/tailscale-ensure.service
cp /data/tailscale/tailscale-ensure.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable tailscale-ensure.service
```

Read both files before you install them. They're short. If you'd rather not download them, copy their contents from this repo by hand to the same paths.

If the internet connection isn't up when the router boots, the job tries again every minute, up to 30 times.

> **Caveat:** the community reports that `/etc` survives UniFi firmware updates, but Ubiquiti doesn't document it. If the boot job itself is wiped, nothing runs at boot, but running the script once by hand puts everything back. Check after the first update (see [After every firmware update](#after-every-firmware-update)).

### If you set this up before the restart was added to Step 5a

Earlier versions of this guide left Tailscale's identity in `/var/lib/tailscale`, so the router would be logged out at its next reboot. Check **before rebooting**:

```sh
ls -l /data/tailscale/tailscaled.state
```

If that file is missing, connect over the home network (not over Tailscale, which this interrupts) and move the identity across:

```sh
grep '^FLAGS=' /etc/default/tailscaled   # must show --state=/data/tailscale/tailscaled.state
systemctl stop tailscaled
cp -p /var/lib/tailscale/tailscaled.state /data/tailscale/
systemctl start tailscaled
tailscale status
```

If the `grep` shows anything else, run the `sed` line from Step 5a first. Either way, then repeat the `cp` lines from Step 5a and all of Step 5b to get the current script and boot job.

## Step 6: Connect the router to your tailnet

1. Start Tailscale, advertising only the router's own address:
   ```sh
   /usr/bin/tailscale up --advertise-routes=192.168.1.1/32 --advertise-tags=tag:udr
   ```
   The full path `/usr/bin/tailscale` avoids a clash if an older install left an alias behind (see [Troubleshooting](#troubleshooting)). For full remote access to the home network, advertise the whole subnet instead, for example `192.168.1.0/24`, adding each VLAN you want reachable with commas between them. The access policy then decides who can reach what.
2. Open the login link it prints and sign in.
3. In the admin console, go to **Machines** and open the router's entry. Under **Edit route settings**, approve the advertised route.
4. From the same menu, choose **Disable key expiry**. Without this, the router drops off your tailnet every 180 days until someone logs it in again.

## Step 7: Test it

1. On the router, run `tailscale status` and check it shows as connected. Then run `ls -l /data/tailscale/tailscaled.state`. If the file is missing, the router will be logged out at its next reboot, so follow [these steps](#if-you-set-this-up-before-the-restart-was-added-to-step-5a) to move it across.
2. On a phone, turn Wi-Fi off and Tailscale on, then browse to `https://192.168.1.1`. If the UniFi login page loads, it's working.

## Giving one service restricted access

Use this when something automated, such as a bot that manages the network, needs to reach the router.

1. In UniFi, create a dedicated local user or API key for the service, with the lowest role that still does the job. Don't reuse your own account. A separate credential can be revoked on its own.
2. Install Tailscale on the machine that runs the service and tag it:
   ```sh
   tailscale up --advertise-tags=tag:grok-bot --accept-routes
   ```
   The policy from Step 1 then lets it reach the router's web interface on port 443 and nothing else. Linux machines ignore advertised routes unless you add `--accept-routes`, so without it the bot can't reach `192.168.1.1` over Tailscale. The flag accepts every route advertised on your tailnet, not just this one.
3. From that machine, run `curl -kI https://192.168.1.1` and check you get a response.

A service hosted entirely in someone else's cloud can't join your tailnet. It has to run on a machine you control that has Tailscale installed.

## After every firmware update

1. SSH in and run `tailscale status`.
2. If Tailscale is missing, run `/data/tailscale/ensure-installed.sh`.
3. Check that `/etc/systemd/system/tailscale-ensure.service` still exists. If it's gone, run the same script, which puts it back.

If you end up fixing it by hand after every update, consider the community [SierraSoftworks/tailscale-unifi](https://github.com/SierraSoftworks/tailscale-unifi) script instead. It installs the same official Tailscale package but handles the reinstall through its own boot hook.

## Troubleshooting

| Symptom | Likely cause | Fix |
|---|---|---|
| `-bash: /mnt/data/tailscale/tailscale: No such file or directory` | An alias or PATH entry left over from an old community install (UniFi OS 1.x era) | Use `/usr/bin/tailscale`. Run `unalias tailscale; hash -r` to clear it for the session. Find the leftover line with `grep -rs "mnt/data/tailscale" /root /etc/profile /etc/profile.d /etc/bash.bashrc` and delete it. Check `ls /data/on_boot.d` and `systemctl list-unit-files \| grep -i tailscale` for old boot scripts or services, and review them before removing anything. |
| `tailscale up` rejects the tags | Tags not yet defined in the policy file | Complete Step 1, then repeat Step 6. |
| Connected, but `https://192.168.1.1` doesn't load remotely | Route not approved | Approve it under the router's Edit route settings in the admin console. |
| The bot can't reach `https://192.168.1.1`, but your phone can | The bot's machine is ignoring advertised routes (the Linux default) | Run `tailscale set --accept-routes` on that machine. |
| Router logged out after a reboot | Tailscale's identity wasn't stored in `/data` | Run `systemctl restart tailscaled` and check that `systemctl status tailscaled` shows `--state=/data/tailscale/tailscaled.state`. If not, repeat Step 5a. Then repeat Step 6. |
| Router dropped off the tailnet after a few months | Key expiry still on | Log in again with `tailscale up`, then disable key expiry. |
| Tailscale gone after a firmware update | Package removed by the update | Run `/data/tailscale/ensure-installed.sh`. If it fails, `journalctl -u tailscale-ensure` shows what happened at boot. |

## Removing it

```sh
systemctl disable --now tailscale-ensure.service
rm /etc/systemd/system/tailscale-ensure.service
systemctl daemon-reload
/usr/bin/tailscale logout
apt-get purge -y tailscale
rm /etc/apt/sources.list.d/tailscale.list /usr/share/keyrings/tailscale-archive-keyring.gpg
rm -r /data/tailscale
```

Then remove the router from the Machines list in the Tailscale admin console, and switch SSH off again in the UniFi console if you no longer need it.

## References

- [Tailscale stable packages](https://pkgs.tailscale.com/stable/) (official)
- [Tailscale subnet routers](https://tailscale.com/docs/features/subnet-routers)
- [SierraSoftworks/tailscale-unifi](https://github.com/SierraSoftworks/tailscale-unifi) (community alternative)

## Licence

[MIT](LICENSE)
