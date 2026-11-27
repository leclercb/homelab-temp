---
name: add-stack
description: Add a new Docker stack (an app or service) to the homelab server, with its compose file, config, backup, secrets and web route. Use when the user asks to add, install, deploy or set up a new app or stack.
---

# Add a stack

A stack is `ansible/stacks/<name>/`, listed on a server in
`ansible/inventory/hosts.yml`. README "Add a stack" is the short version for
humans; this is the full checklist. Copy the closest existing stack:

| Shape | Copy from |
|---|---|
| Web app with a database (Postgres) | `dockhand` |
| Web app, files only | `homepage` |
| Needs the real LAN (discovery, DNS) | `home-assistant`, `blocky` |

## 1. Decide, ask if unclear

- **Does it keep data worth saving?** Then it gets a `backup:` block. A
  database goes in `backup.databases.postgres` (dumped, not copied).
- **Does it have a web UI?** Then it gets a subdomain:
  `https://<subdomain>.<base_domain>`.
- **Does it need ports on the LAN** (not through Caddy), or host
  networking? Avoid both unless the app can't work without them
  (device discovery, DNS).
- **Is it worth it on this hardware?** One small server: say so if the app
  is heavy (AI models, transcoding without a GPU).

## 2. Write the stack

`ansible/stacks/<name>/docker-compose.yml.j2`:

```yaml
services:
  <name>:
    image: <image>:<major tag>                  # see "Image tags" below
    container_name: <name>
    volumes:
      - {{ stack_data_dir }}/data:/data          # /opt/docker-data/<name>/data
    ports:
      - 127.0.0.1:{{ published_ports['<name>'] }}:<container port>   # Caddy only
    restart: unless-stopped
```

- **Image tags**: a major tag when the image publishes one (`:2`, `:v3`),
  so updates never cross a breaking version. Databases always pinned to a
  major (`postgres:17-alpine`), never `:latest`. An exact version only
  when nothing else is safe, with a comment saying to bump it by hand.
- **Ports**: bound to `127.0.0.1`. Caddy is the only way in from the LAN.
- A `healthcheck:` when the image has a tool for it.
- Sidecars are named `<name>-<role>` (`<name>-postgres`).

`ansible/stacks/<name>/stack.yml.j2` (optional). Every key is documented
in `ansible/roles/stacks/stack_schema.yml`: read it, don't guess. Modes
are quoted (`"0644"`).

```yaml
---
volumes:
  - "{{ stack_data_dir }}/data"
backup:
  paths:
    - "{{ stack_data_dir }}/data"
files:
  - src: config.yml.j2                 # from ansible/stacks/<name>/data/
    dest: "{{ stack_data_dir }}/config.yml"
    owner: root
    group: root
    mode: "0644"
```

Config files the app edits itself get `force: false`, so Ansible writes
them once and never overwrites them.

## 3. Secrets

The repo is public. Never write a real secret into a committed file, and
don't read `secrets.yml`.

- Use `{{ stack_secrets.<name>.<key> }}` in the templates.
- Add the key with a dummy value to
  `ansible/inventory/group_vars/all/secrets.example.yml`.
- Tell the user to add the real value to their `secrets.yml`, with
  `openssl rand -base64 24 | tr -d '/+='` to generate it.

## 4. Wire it in

- `ansible/inventory/hosts.yml`: `- { name: <name> }` under the server's
  `stacks:`, after blocky and caddy.
- Web UI: one line in `web_services` in
  `ansible/inventory/group_vars/all/main.yml` with a port no other entry
  uses. Caddy, Homepage and Gatus pick it up from there:

  ```yaml
  - { name: <Display Name>, subdomain: <sub>, stack: <name>, container: <name>, port: <port>, icon: sh-<name> }
  ```

  Icons: <https://dashboardicons.com>, prefixed `sh-`.
- `README.md`: the stacks table at the top.

## 5. Check

```bash
./scripts/lint.sh
```

Then render the templates once locally to catch Jinja errors, with
nothing touching the server. Use a throwaway playbook in a temp dir:

- `hosts: servers`, `connection: local`, `gather_facts: false`;
- copy the `set_fact` pre_tasks of `playbooks/server.yml` (`stack_host`,
  `deployed_web_services`);
- `set_fact` `stack_name`, `stack_data_dir` and `stack_dir`;
- write `lookup('template', …)` of the compose file, `stack.yml.j2` and
  each `.j2` file to the temp dir;
- pass dummy secrets with `-e '{"stack_secrets": {…}}'`.

Then check every output parses as YAML.

## 6. Deploy, after the user says so

```bash
cd ansible
ansible-playbook playbooks/server.yml --tags <name>
ansible-playbook playbooks/server.yml --tags caddy,homepage,gatus   # if it has a web UI
```

Then tell the user what's left: secrets to add to `secrets.yml`, the
app's own first-run setup, and the URL to open.
