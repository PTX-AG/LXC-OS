# LXC-OS for Proxmox VE

Create a Debian or Ubuntu LXC container from the Proxmox host shell. The interactive wizard finds templates and storage, collects network and access settings, then creates the container and configures the guest.

## Run on a Proxmox host

Use a root Bash shell on an amd64 Proxmox VE 8.0–8.9 or 9.x host. You need curl, whiptail, a network bridge, and accessible storage for templates and container disks. The guest needs working DNS and internet access for package installation.

```bash
bash -c "$(curl -fsSL 'https://raw.githubusercontent.com/PTX-AG/LXC-OS/main/lxc-os.sh')"
```

The bootstrap downloads the installer and four helper files from the `main` branch of [PTX-AG/LXC-OS](https://github.com/PTX-AG/LXC-OS) into a private temporary directory. To run from a local copy, keep the files together and run `bash ./lxc-create.sh` from the checkout.

## Create your first container

1. Choose **Advanced Install** to review each setting. Use the arrow keys to navigate, Space to select checklist items, Tab to move between buttons and Enter to confirm.
2. Select public SSH keys and optionally create a non-root user in the sudo group. Choose whether to install keys for root. SSH hardening requires a non-root user with a verified key and disables root and password login. If you decline a user password, password-based sudo may be unavailable.
3. Choose a template and container ID. If the ID is taken, the wizard searches the same hundred and wraps around. For example, if 201 and 202 are taken, it suggests 203.
4. Set the hostname, disk, CPU, RAM, swap, timezone and network. Use DHCP or static IPv4 and select an IPv6 mode. RAM presets range from 512 MB to 32 GB, with custom sizes in MiB.
5. Select template storage and container disk storage separately. A typical setup uses `local` for the archive and a ZFS pool for the disk. Select a row in **Confirm Settings** to edit it, then choose **Create**.
6. After startup, choose optional software. Docker includes Compose. Full Stack adds Docker, Node.js, PHP-FPM, Python and NGINX. NGINX is also available separately.

## Operating notes

- Unprivileged containers default to nesting enabled for compatibility with newer systemd releases and Docker. Privileged containers default to nesting disabled.
- Template storage needs `vztmpl` content and disk storage needs `rootdir`. Offline pools are skipped. If a healthy pool responds slowly, set `export LXC_STORAGE_PROBE_TIMEOUT=10` before starting. The default is three seconds per probe.
- Guest setup configures UFW to deny unsolicited incoming connections while allowing SSH and TCP ports 80 and 443. It also enables fail2ban for SSH.
- Use a terminal at least 52 columns wide and 16 rows tall. On Yes/No screens, use Left or Right and Enter. Back returns directly to the previous step. Where shown, press B to go back or Ctrl+C to cancel.
- The host build log is written to `/tmp/create-lxc-<session>.log` by default. To check a new container, replace 203 with its actual ID in the commands below.

```bash
pct status 203
pct config 203
pct exec 203 -- hostname -I
```

## License

MIT. See [LICENSE](LICENSE). Includes code adapted from [Community Scripts for Proxmox VE](https://github.com/community-scripts/ProxmoxVE).
