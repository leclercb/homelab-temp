# Homelab

Ansible setup for a home server. A fresh Debian install becomes a Docker
host running a set of **stacks**, each one an app with its own config,
declared in this repo.

The repo is the source of truth. To change anything, edit it here and re-run
the playbook. Don't change files on the server by hand: the next run puts
the repo's version back.

| Stack | What it does | URL |
|---|---|---|
| **blocky** | DNS for the home network: answers the local domain, blocks ads | — |
| **caddy** | HTTPS in front of every web app, with its own certificate authority | `http://ca.<domain>` (root certificate) |
| **home-assistant** | Home automation | `https://ha.<domain>` |
| **dockhand** | Web UI for containers: status, logs, updates | `https://dockhand.<domain>` |
| **homepage** | Dashboard linking every app | `https://homepage.<domain>` |
| **gatus** | Status page: is everything up? | `https://status.<domain>` |

`<domain>` is `base_domain` in
[`ansible/inventory/group_vars/all/main.yml`](ansible/inventory/group_vars/all/main.yml),
`home.arpa` by default.

## How it fits together

```
 Phone / PC ──DNS──▶ Blocky (:53)     *.home.arpa → the server, the rest → internet
     │
     └──HTTPS──▶ Caddy (:443) ──▶ 127.0.0.1:<port> ──▶ Home Assistant, Dockhand, …
```

- Only Blocky (53), Caddy (80/443), Home Assistant (8123, needed for device
  discovery) and SSH (22) listen on the network. Every other app listens on
  the server's loopback and is reached through Caddy.
- On the server, a stack lives in two places: `/opt/stacks/<stack>/` (the
  generated `docker-compose.yml` + backup scripts) and
  `/opt/docker-data/<stack>/` (its data).
- **Never open a port on your internet router towards this server.** Nothing
  here is meant to face the internet. For remote access, see
  [Next steps](#next-steps).

## Repo layout

```
ansible/
├── ansible.cfg
├── inventory/
│   ├── hosts.yml                     ← servers, and which stacks each runs
│   └── group_vars/all/
│       ├── main.yml                  ← your settings (domain, network, user, apps)
│       ├── secrets.example.yml       ← template for secrets.yml
│       └── secrets.yml               ← your passwords (gitignored, never committed)
├── playbooks/server.yml              ← the one playbook
├── roles/
│   ├── base_host/                    ← OS: packages, SSH, user, updates
│   ├── docker_setup/                 ← Docker CE
│   ├── apt_upgrade/                  ← opt-in OS upgrade
│   └── stacks/                       ← deploys stacks (+ backup, packages)
│       └── stack_schema.yml          ← every key a stack.yml.j2 accepts
└── stacks/<name>/
    ├── docker-compose.yml.j2         ← the containers
    ├── stack.yml.j2                  ← files to ship, folders, backup (optional)
    └── data/                         ← config files listed in stack.yml.j2
scripts/lint.sh                       ← run before every deploy
```

---

## 1. Install Debian on the server

1. Download the **Debian 13 "netinst" ISO** (amd64) from
   <https://www.debian.org/distrib/netinst> and write it to a USB stick
   with [Rufus](https://rufus.ie) (default options).
2. Boot the M910q from the stick (F12 at power-on for the boot menu) and
   pick **Install** (the text installer is fine).
3. In the installer:
   - **Hostname**: `homelab`, or the name you put in `hosts.yml`.
     **Domain**: leave empty.
   - **Root password: leave it EMPTY.** Debian then gives your user `sudo`
     instead, which is what Ansible needs.
   - **User**: create your user (this is `admin_user`) with a password.
   - **Partitioning**: *Guided – use entire disk*, *All files in one partition*.
   - **Software selection**: untick *Debian desktop environment* and
     *GNOME*. Tick only **SSH server** and **standard system utilities**.
   - **GRUB**: install on the disk.
4. Reboot, remove the stick, and log in once at the console to check it works.
   `ip -4 addr` shows its IP address.
5. In your internet router's admin page, give the server a **fixed IP**
   (usually called "DHCP reservation" or "static lease") so it never
   changes. Put that IP in `ansible/inventory/hosts.yml`.

## 2. Prepare your Windows PC (WSL)

Ansible doesn't run on Windows itself; it runs in WSL (Linux inside Windows).

1. In PowerShell **as Administrator**: `wsl --install -d Ubuntu`, reboot,
   then open *Ubuntu* from the Start menu and create a Linux user.
2. In the Ubuntu window:

   ```bash
   sudo apt update && sudo apt install -y git pipx
   pipx ensurepath && exec bash
   pipx install --include-deps ansible
   pipx install ansible-lint
   pipx install yamllint
   ```

3. Clone this repo **inside the Linux home folder** (`~`), not under
   `/mnt/c/...`. Ansible ignores `ansible.cfg` in Windows folders (they look
   world-writable to Linux), and nothing works.

   ```bash
   cd ~ && git clone <this repo's URL> homelab && cd homelab
   ```

   To edit files with VS Code: install the *WSL* extension, then run
   `code .` from that folder.

4. Create an SSH key and copy it to the server (asks for the server
   password once):

   ```bash
   ssh-keygen -t ed25519          # Enter for all questions (or set a passphrase)
   ssh-copy-id <your-user>@<server-ip>
   ssh <your-user>@<server-ip>    # must log in without a password; `exit`
   cat ~/.ssh/id_ed25519.pub      # the public key, for admin_ssh_keys below
   ```

## 3. Configure

Everything to edit is marked `CHANGE ME`.

1. **`ansible/inventory/hosts.yml`**: the server's IP (and its name, if not
   `homelab`).
2. **`ansible/inventory/group_vars/all/main.yml`**:
   - `admin_user`: the user created in the installer;
   - `admin_ssh_keys`: paste the output of `cat ~/.ssh/id_ed25519.pub`;
   - `lan_cidr` / `router_ip`: your network (`ipconfig` on Windows: an IPv4
     address of 192.168.1.x means `192.168.1.0/24`);
   - `base_domain`: the local domain (read the comment above it for what to
     avoid);
   - `timezone`.
3. **Secrets.** This repo is public, so real passwords live in a file git
   ignores:

   ```bash
   cd ansible/inventory/group_vars/all
   cp secrets.example.yml secrets.yml
   openssl rand -base64 24 | tr -d '/+='   # one per password
   ```

   Put the generated values in `secrets.yml`, and keep a copy of the file
   in your password manager: it exists only on your PC.
   Before every commit, `git status` must never list `secrets.yml`.

## 4. Deploy

```bash
cd ~/homelab
./scripts/lint.sh                                   # catches mistakes before they reach the server
cd ansible
ansible-playbook playbooks/server.yml -K            # first run only: -K asks for your sudo password
```

After the first run, sudo no longer asks for a password, so drop `-K`.
Re-run the same command after every change: it's safe to repeat, and only
changes what differs.

At the end, SSH accepts keys only (no passwords, no root), and only from
your home network. Keep your SSH key safe. To log in from another PC, add
its public key to `admin_ssh_keys` and re-run.

## 5. Point your network at Blocky (DNS)

The `*.home.arpa` names exist only in Blocky, so your devices must use
the server as their DNS server.

- **Best:** in your internet router's DHCP settings, set the **DNS server**
  to the server's IP. Every device picks it up on its next reconnect, and
  gets ad-blocking too.
- **If the router doesn't allow it** (some ISP boxes don't): set the DNS by
  hand on each device you use with the server. On Windows:
  *Settings → Network → (your connection) → DNS server assignment → Edit*,
  with the server's IP. On phones, it's under the Wi-Fi network's settings.

Test it: `nslookup ha.home.arpa` from Windows should answer with the
server's IP.

If the server is down, devices using it as their only DNS lose internet
too. Add your router (or `1.1.1.1`) as the *secondary* DNS so they fall back
to it.

## 6. Trust the certificates

Caddy signs every `https://…` certificate with its own certificate
authority (CA). Each device must trust that CA **once**. Until then,
browsers show a certificate warning.

Download it from **`http://ca.home.arpa`** (plain `http`) on each device,
then:

- **Windows**: double-click the `.crt` → *Install Certificate* → *Local
  Machine* → *Place all certificates in the following store* → **Trusted
  Root Certification Authorities**. Restart the browser. (Firefox: turn on
  `security.enterprise_roots.enabled` in `about:config` if it still warns.)
- **iPhone/iPad**: open the link in Safari → *Allow* → *Settings → Profile
  Downloaded → Install*, then *Settings → General → About → Certificate
  Trust Settings* → enable it.
- **Android**: *Settings → Security → More security settings → Install from
  storage → CA certificate* → pick the downloaded file. (The menu path
  varies by brand; search settings for "CA certificate".)
- **macOS**: double-click → Keychain *System* → open it → *Trust → Always
  Trust*.

The CA is valid for 10 years. It lives in Caddy's data, which is backed up
every night. **If that is lost, every device needs the new one**, so keep
backups (below).

## 7. First steps in the apps

- **Home Assistant**: open `https://ha.home.arpa` and create the owner
  account. In the mobile app, use the same URL (the phone must use Blocky
  and trust the CA).
- **Dockhand**: open `https://dockhand.home.arpa` and create the admin
  account.
- **Homepage** and **Gatus** need no setup.

---

## Day-to-day

All commands run from `~/homelab/ansible`.

| I want to… | Command |
|---|---|
| Apply my changes | `ansible-playbook playbooks/server.yml` |
| See what would change, without changing anything | `ansible-playbook playbooks/server.yml --check --diff` |
| Redeploy only some stacks (faster) | `ansible-playbook playbooks/server.yml --tags home-assistant,caddy` |
| Update apps to their newest image | `ansible-playbook playbooks/server.yml -e stack_pull=all` (or `=home-assistant`) |
| Update Debian (reboots if the kernel changed) | `ansible-playbook playbooks/server.yml -e apt_upgrade=true` |
| Look at a stack on the server | `ssh <user>@<server-ip>`, then `cd /opt/stacks/<stack> && docker compose logs -f` |

**Updates are never automatic**, except Debian security patches
(`unattended-upgrades`, daily, no reboot). Apps change only when you run
`stack_pull`, so an update can't break something while you're not looking.
Dockhand shows which containers have a newer image available. Use it to
see, then update with `stack_pull` so the whole stack moves together.

## Backups

Stacks with a `backup:` block in their `stack.yml.j2` (caddy, dockhand,
home-assistant) are backed up **every night at 04:00**. The stack is
stopped for a few seconds, its data is archived, and the stack is started
again.

- Archives: `/var/backups/stacks/<stack>.tar` on the server, latest only.
- Run one now: `sudo systemctl start homelab-<stack>-backup`
- Logs: `journalctl -u homelab-<stack>-backup`

**These archives are on the same disk as the data**, so they protect
against mistakes (a bad update, a deleted automation), not against the disk
dying. Copy `/var/backups/stacks/` off the server regularly. For example,
from WSL:

```bash
mkdir -p ~/homelab-backups/$(date +%F)
ssh <user>@<server-ip> 'sudo tar -C /var/backups -cf - stacks' | tar -C ~/homelab-backups/$(date +%F) -xf -
```

Or set `backup_dest_root` in `main.yml` to a mounted USB disk.

**Restore** happens automatically the first time a stack is deployed on a
server where it has never run before. After reinstalling Debian, copy the
`.tar` files back into `/var/backups/stacks/` **before** running the
playbook, and each stack starts from its last backup.

To restore over an existing install (e.g. to roll back a mistake), on the
server:

```bash
cd /opt/stacks/<stack>
sudo ./restore.sh && sudo docker compose up -d
```

## Add a stack

1. Create `ansible/stacks/<name>/docker-compose.yml.j2`. Use
   `{{ stack_data_dir }}` (= `/opt/docker-data/<name>`) for the app's data,
   and publish its port on `127.0.0.1` only:

   ```yaml
   services:
     myapp:
       image: example/myapp:1      # pin at least the major version
       container_name: myapp
       volumes:
         - {{ stack_data_dir }}/data:/data
       ports:
         - 127.0.0.1:{{ published_ports.myapp }}:80
       restart: unless-stopped
   ```

2. Optional: `ansible/stacks/<name>/stack.yml.j2` for folders to create,
   config files to ship from `data/`, and backups (copy one of the existing
   stacks). Every key is documented in
   [`roles/stacks/stack_schema.yml`](ansible/roles/stacks/stack_schema.yml);
   a typo fails the run with the stack's name.

   ```yaml
   volumes:
     - "{{ stack_data_dir }}/data"
   backup:
     paths:
       - "{{ stack_data_dir }}/data"
   ```

3. If it has a web UI, add it to `web_services` in `main.yml` with a free
   port. Caddy, Homepage and Gatus pick it up on the next run.
4. Passwords go in `secrets.example.yml` (dummy value) **and**
   `secrets.yml` (real value), used as `{{ stack_secrets.<name>.<key> }}`.
5. Add `- { name: <name> }` under `stacks:` in `hosts.yml`, then deploy.

## Remove a stack

Don't delete its line in `hosts.yml`. Mark it disabled instead:

```yaml
- { name: dockhand, enabled: false }
```

The next run stops its containers and deletes `/opt/stacks/<name>` and
`/opt/docker-data/<name>`. The backup archive is kept, so setting it back to
`true` restores the stack as it was. Once it's gone you can remove the line
(and the folder in `stacks/`). Deleting the line straight away would leave
the containers running.

## Troubleshooting

- **`ansible.cfg` ignored / "no inventory"**: the repo is under `/mnt/c`.
  Clone it into `~` in WSL.
- **`Permission denied (publickey)`**: your key isn't in `admin_ssh_keys`,
  or you're not on the home network.
- **A name doesn't resolve**: the device isn't using Blocky as DNS
  (`nslookup ha.home.arpa <server-ip>` works but `nslookup ha.home.arpa`
  doesn't), see step 5.
- **Certificate warning**: the CA isn't installed on that device, see step 6.
- **An app is down**: `https://status.home.arpa` shows what fails;
  `docker compose logs` in `/opt/stacks/<stack>` shows why.

## Next steps

Not set up yet, worth considering later:

- **Remote access**: Tailscale (simplest) or WireGuard, rather than opening
  ports on the router.
- **Off-site backups**: an external disk or a cloud copy of
  `/var/backups/stacks/`.
- **Alerts**: Gatus can notify by email, Telegram, Discord or ntfy (see
  the comment in `stacks/gatus/data/config.yaml.j2`).
- **Zigbee/Z-Wave**: plug in a USB dongle and uncomment `devices:` in
  `stacks/home-assistant/docker-compose.yml.j2`, or add Mosquitto +
  Zigbee2MQTT as stacks.
