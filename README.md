# instabox-debloat

Strip an Omarchy/Arch Linux install down to a headless CLI box: core tools, SSH, Docker, ext4 utilities. Everything GUI, Hyprland, Omarchy, and desktop-related is removed.

Written for Instabox hypervisor VMs, but works on any Arch box you are willing to wipe the desktop from.

## What it does

Runs in 7 steps:

1. **Stop services** — `sddm`, `bluetooth`, `cups`, `avahi-daemon`, `power-profiles-daemon` stopped and disabled.
2. **Mark all packages as deps** — every explicit package is flipped to `--asdeps` so orphan cleanup can find everything.
3. **Whitelist core** — a fixed list of CLI/SSH/Docker/ext4 packages is re-marked `--asexplicit`. Bootloader packages (`limine`, `mkinitcpio`, `dosfstools`, `efibootmgr`) are kept only if `/boot` is non-empty.
4. **Remove bloat** — Omarchy packages force-removed, the `[omarchy]` pacman repo dropped, the Omarchy desktop session unit disabled, then `pacman -Qdttq` orphan purge looped until empty. `-Qdtt` (not `-Qdt`) matters: it also removes packages that are only *optionally* required, which otherwise leaves `base-devel` and its whole toolchain (`gcc`, `binutils`, `make`, `autoconf`, `automake`, `fakeroot`, `pkgconf`) installed as dead weight.
5. **Wipe home + configs** — deletes AI-agent dirs, X11 dotfiles, desktop configs, `.local/share` desktop data, `.cache`, Omarchy shell hooks in `/etc/profile.d`, Omarchy template leftovers (`/etc/pam.d/omarchy-lock-password`, chromium policy, preboot hook, `/usr/local/sbin/instabox-omarchy-*`, `/var/lib/omarchy`), and resets `.bashrc`/`.bash_profile` to a minimal prompt (blue `user@host`, green path). Keeps `AGENTS.md`, `MACHINE.md`, `README.md`, `.ssh`, `.bash*`.
6. **Upgrade** — refreshes `archlinux-keyring`, runs `pacman -Syu`, trims locales (keeps `en`/`C`), man/info/doc/help pages, rewrites stock Arch `/etc/os-release` (in case the `filesystem` package was an Omarchy build).
7. **Headless** — sets `multi-user.target` as default, enables `sshd` and `docker`, adds the login user to the `docker` group (the image does not, so without this only root can reach `/var/run/docker.sock`), clears the pacman cache (`yes | pacman -Scc`, since `--noconfirm` alone leaves the first prompt unanswered on pacman 7.1.0), prints remaining package count and root disk usage.

## Requirements

- Arch Linux (pacman), x86_64.
- Root shell **with the user's `$HOME`**, i.e. `sudo -E bash`, not plain `sudo bash` or a root login. The script aborts if `$HOME` is `/root`.
- Confirmation prompt reads from `/dev/tty`, so it still works when piped from `curl`.

## Usage

One-liner (review it first — this deletes things):

```bash
curl -fsSL https://raw.githubusercontent.com/aryareal1/instabox-debloat/master/debloat.sh | sudo -E bash
```

`sudo -E` is required: it preserves `$HOME` and `$SUDO_USER` so the script cleans the right home directory and fixes file ownership.

Or clone and run:

```bash
git clone https://github.com/aryareal1/instabox-debloat.git
cd instabox-debloat
sudo -E bash debloat.sh
```

You will be asked to confirm before anything changes. Answer `y` to proceed, anything else aborts with no changes.

After it finishes, reboot:

```bash
sudo reboot
```

## Results

Measured on a fresh Instabox `omarchy` box (Arch, 24 GiB root):

| Metric | Before | After |
| --- | --- | --- |
| Installed packages | 882 | 177 |
| Root disk used | 8.0 GB | 1.3 GB |
| Failed systemd units | 0 | 0 |

`docker run hello-world`, `sshd -t`, `pacman -Sy` all pass after the run, and the login user can run `docker ps` without `sudo`.

## Warning

This is destructive and irreversible:

- Removes the desktop environment, display manager, and GUI apps.
- Deletes `~/Documents`, `~/Downloads`, `~/Pictures`, `~/Videos`, `~/Music`, `~/Projects`, `~/Work`, and all shell/desktop configs not in the keep list.
- Purges all packages not in the whitelist, including compilers, `base-devel`, and btrfs/snapper tooling.
- Removes man pages, non-English locales, and `/var/cache/pacman/pkg`.
- Drops the `[omarchy]` pacman repository and its session unit.
- Replaces `/etc/os-release`.

Do not run it on a machine you use as a desktop or that you cannot rebuild.

## Kept packages

```
base archlinux-keyring sudo vim git curl wget rsync tmux btop fastfetch
jq unzip zip tar less which bash-completion ca-certificates
e2fsprogs
iproute2 iputils openssh ufw ufw-docker iptables
docker docker-compose docker-buildx
```

Plus bootloader packages when `/boot` is non-empty: `limine limine-mkinitcpio-hook mkinitcpio dosfstools efibootmgr`.

## License

No license specified.
