# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

Appmotel is a no-frills PaaS system using Systemd, Traefik (reverse proxy), and GitHub for app deployment and management.

## Running from Operator Account (apps user)

`appmo` auto-elevates: it re-execs itself as `sudo -u appmotel /home/appmotel/.local/bin/appmo` (exact path, no `env` in front), since app files and `systemctl --user` services are owned by `appmotel`. Allowed are members of the group `appmotel-users` (a sudoers rule for exactly that file, created by `sudo bash install.sh`), operators (group `appmotel-ops` plus `OPERATOR_USERS`, any command as appmotel), and root. After the switch, `appmo` logs `user=<SUDO_USER> cmd=...` to syslog (`journalctl -t appmo`). Do not prefix `sudo -u appmotel`:

```bash
appmo add myapp user/repo main
appmo list
appmo status myapp
```

A few user-specific commands (e.g. `appmo skill`) are exempt and always run as the invoking user rather than elevating. See `bin/appmo`'s `APPMO_LOCAL_COMMANDS` for the exempt list.

See `.claude/skills/appmotel/SKILL.md` for the complete 24x7 automation guide.

## Quick Reference Commands

```bash
# Development testing
sudo -u appmotel bash bin/reset-home.sh --force  # Reset appmotel home
sudo bash install.sh                             # System-level setup (root)
sudo -u appmotel bash install.sh                 # User-level setup

# Validate Bash scripts before committing (same checks as CI)
for f in install.sh install-aws.sh bin/appmo bin/appmotel-user bin/appmotel-fix-certs \
         bin/appmo-completion.bash bin/reset-home.sh tests/test-appmo.sh; do bash -n "$f"; done
shellcheck -S error install.sh install-aws.sh bin/appmo bin/appmotel-user \
  bin/appmotel-fix-certs bin/appmo-completion.bash bin/reset-home.sh tests/test-appmo.sh
bash tests/test-appmo.sh                         # Unit checks, no root

# Service management
sudo -u appmotel sudo systemctl status traefik-appmotel
sudo -u appmotel systemctl --user status appmotel-autopull.timer

# App testing
appmo add flask-test https://github.com/dirkpetersen/appmotel main examples/flask-hello
appmo status flask-test
```

## Code Language and Style

**Primary Language:** Bash (version <= 4.4.20). Use Go only where Bash would be unmaintainable.

**Required Strict Mode Preamble:**
```bash
#!/usr/bin/env bash
set -o errexit -o nounset -o pipefail
IFS=$'\n\t'
```

**Key Rules:** `[[ ]]` for conditionals, `local` for function variables, `snake_case` for functions/variables, `UPPERCASE` for exported constants, manual `while`/`case` for arg parsing (not getopt). All scripts must be idempotent.

See `.claude/skills/bash/SKILL.md` for full coding standards (associative arrays, namerefs, performance tips).

## Architecture

### Key Files

| File | Purpose |
|------|---------|
| `install.sh` | Main installer (root + user-level setup) |
| `install-aws.sh` | EC2 deployment with Route53 DNS (wraps install.sh) |
| `bin/appmo` | CLI tool for managing apps (~6400 lines); commands are `cmd_<name>` functions, dispatched by the `case` block at the end of the file |
| `bin/appmo-completion.bash` | Shell completion for appmo (static command list) |
| `bin/appmotel-fix-certs` | Root helper, installed to `/usr/local/bin`, that makes `/etc/letsencrypt` readable via the `ssl-cert` group; `appmotel` may run it via sudoers |
| `templates/appmotel-autopull.*` | Systemd units for 2-minute git polling |
| `templates/github-workflow.yml` | Example SSH deploy workflow for app repos (not used by this repo) |
| `.github/workflows/issue-auto-fix.yml` | Runs Claude Code (Bedrock) on each new issue and opens a `fix/issue-N` PR |
| `examples/flask-hello/`, `examples/express-hello/`, `examples/zensical-wiki/` | Reference apps for testing |

To add a CLI command: write `cmd_<name>`, add it to the dispatch `case` in `bin/appmo`, add it to `usage` and to `commands=` in `bin/appmo-completion.bash`, and add it to `APPMO_LOCAL_COMMANDS` only if it must not elevate to `appmotel`. `main()` has more lists that are easy to miss:

- Per-app commands must be in the `is_isolated` `case`, or they run as `appmotel` instead of the app user and do not find an isolated app's files. If the command can change the app's port or rate limits, also add it to the `sync_isolated_traefik` list there.
- Admin-only commands go in the list that is refused when `APPMO_ROLE=app`.
- Commands that add or remove apps go in the final `refresh_app_list` list.

### Testing

There is no full test suite. CI (`.github/workflows/test.yml`) runs `bash -n`, `shellcheck -S error` and `tests/test-appmo.sh` on every push and PR; run the same locally. `bash tests/test-appmo.sh` (no root needed) covers input validation (Traefik values, `.env` get/set, `appmotel-user` names, sudoers) and operations (backups, rollback, jobs, crash loops, Procfile units, logs, certs, deploy keys). It cannot source `bin/appmo` (that would elevate), so it loads single functions by name: when a tested function calls a new helper, add the helper to the `for fn in ...` list at the top. This needs `fn() {` and the closing `}` at column 0. There is no per-test filter: to run one check, copy its lines into a scratch script that sources the functions it needs from `bin/appmo` (the script's own `sed -n "/^fn() {/,/^}/p"` pattern). Functional tests are manual, on a host with appmotel installed: deploy the example apps and follow `docs/TESTING.md` (clean install, idempotency re-run, per-runtime deploys, CLI commands).

### Directory Structure (appmotel user)

```
/home/appmotel/
├── .config/appmotel/
│   ├── .env                    # Main config (BASE_DOMAIN, TLS, AWS creds)
│   └── <app>/                  # Per-app: metadata.conf, .env, .auto-debug-cooldown
├── .config/traefik/
│   ├── traefik.yaml            # Static config (entrypoints, ACME resolver)
│   └── dynamic/                # Per-app routing YAML (auto-watched by Traefik)
├── .config/systemd/user/       # User services (appmotel-<app>.service)
├── .local/bin/                 # traefik, appmo binaries
└── .local/share/
    ├── appmotel/<app>/repo/    # App git repos (.env symlinked to config dir)
    ├── appmotel-backups/       # App backups (tar.gz, BACKUP_RETENTION=5 default)
    └── traefik/acme.json       # ACME certificates (mode 600)

Port range for app assignments: 10001–59999 (auto-assigned if not set in app `.env`).
```

### Key Safety Functions in bin/appmo

| Function | Purpose |
|----------|---------|
| `safe_rm_rf <path> <ctx>` | Delete only within allowed dirs; rejects symlinks, empty paths, critical dirs |
| `safe_source_env <file>` | Source `.env` after rejecting `$(...)`, backticks, semicolons, pipes |
| `safe_source_metadata <file>` | Source `metadata.conf` using a whitelist of allowed keys |

### App Runtime Detection

Dependency setup and the start command are decided separately. This is the order in `cmd_add`; for single apps that are not Zensical, `cmd_update` and `restore_app_deps` call the Python, Node.js and Go setup functions one after the other instead of stopping at the first match:

1. **Components** — if `detect_components` finds more than one component folder (`frontend`, `backend`, ...), each gets its own setup and unit (`docs/MULTI-COMPONENT.md`). The rest of this list is for single apps.
2. **Setup** (first match): Zensical (`is_zensical_site`: `zensical.toml` and no `start.sh`/`app.py`/`main.py`/`Procfile`; runs `zensical build --clean` on every add/update/restore) → `go.mod` (`go build` into `bin/`) → `requirements.txt`/`pyproject.toml` (`.venv`; `requirements.txt` wins; a `pyproject.toml` counts only with a `[project]` table, and the project itself is installed only if it has a `[build-system]` or dynamic dependencies) → `package.json`. Then the app's install script, if any.
3. **Procfile** — if present, it replaces the start command detection: one systemd service `appmotel-<app>-<process>` per process; only `web` is exposed via Traefik. The names go into metadata `PROCESSES` (not `SERVICES`, which means component folders: `is_multi_component`); `get_all_services` returns them, and for apps added before `PROCESSES` existed reads the Procfile
4. **Start command** (`detect_app_type`, first match): `start.sh` → Zensical (static server `.venv/bin/appmotel-static-server`) → Go binary → Python file (`app.py`, `main.py`, `<repo>.py`, `*<repo>*.py`, or the only `.py` file) → `npm start` → the single executable in `bin/`

For subfolder deploys (`appmo add app repo/tree/main/subdir`), dependency files are searched upward to the repo root. The `.env` template (`.env.default`, `.env.example`, ...) is taken from the subfolder only (`setup_app_env_file`); the appmotel repo's own root `.env.default` is the global config template and must never become an app `.env`.

### appmo CLI Commands

```bash
appmo add [--isolated] <app> <url|user/repo> [branch]  # Deploy (supports GitHub tree URLs for subfolders)
appmo isolate <app>         # Move an existing app to its own user a-<app>
appmo remove|rm <app>       # Remove app (backs up .env)
appmo list|ls               # List all apps
appmo status [app]          # Show status
appmo start|stop|restart    # Service control
appmo update <app>          # Pull and redeploy
appmo check [app]           # Check for updates (no deploy)
appmo autopull              # Check all apps + auto-debug error scan
appmo logs <app> [lines] [--since T] [--grep RE] [--follow]  # Logs incl. scheduled jobs
appmo top [app...]          # Memory, CPU time, restarts, disk per app
appmo certs                 # TLS certificates (tls-config.yaml + acme.json) and expiry; admin only
appmo rollback <app> [id]   # Restore newest backup of another commit, back up current state first, pin
appmo unpin <app>           # Remove the rollback pin (appmo update also removes it)
appmo backup-verify <app> [id]  # Archive, git fsck, COMMIT, settings, units, route; restores nothing
appmo env <app>             # Edit app .env (vim, mouse off)
appmo env <app> get|set KEY [VALUE]  # One value; set reads stdin without VALUE; audit log hides the value
appmo env <app> set < lines # Many KEY=VALUE lines from stdin, all or none
appmo env <app> unset KEY...
appmo exec <app> <cmd>      # Run command in app env
appmo backup|restore|backups  # Backup management
appmo deploy-key <app> [url]  # Read-only per-repo SSH key (~/.ssh/deploy_<app>), pinned via core.sshCommand; add picks it up
appmo self-update           # Update CLI, Traefik, configs, propagate domain changes
appmo skill                 # Install the appmotel skill into the caller's ~/.claude/skills (never elevates)
```

### Global `.env` Settings (`~/.config/appmotel/.env`)

- `BASE_DOMAIN=dev-ai.example.edu` — Primary domain for all apps (`app.BASE_DOMAIN`)
- `ROOT_APP=myapp` — This app is served at `BASE_DOMAIN` itself, not at `<app>.BASE_DOMAIN`. If unset and there is no wildcard certificate (`has_wildcard_cert`), `cmd_add` gives it to the first app of the server (`choose_default_root_app`, saved only after a good deploy) and `forget_root_app` clears it when the last app is removed. `ROOT_APP=""` turns the default off, so test with `-v`, not only `-n`. Always get an app's host name from `app_host <app> <base_domain>`. Applied by `appmo self-update`, which also refreshes the copy of the global settings that isolated apps' users have (`write_app_user_globals`)
- `OPERATOR_USERS=apps` — Who may control the appmotel user via sudoers (users, `%groups`, or `ALL` for every user). The group `appmotel-ops` (created by `sudo bash install.sh`) is always added. Applied by `sudo bash install.sh`; unset keeps an existing `ALL` grant, else `apps`
- `APPMOTEL_BIND_IP=192.0.2.40` — Optional: Traefik listens on this IP only for ports 80/443 (second NIC). Unset keeps an IP that `traefik.yaml` already binds to (`resolve_bind_ip` in `install.sh`); empty means all addresses. Not named `TRAEFIK_*`, because Traefik reads such env vars as its own config
- `REDIRECT_BASE_DOMAIN=old.example.edu` — Optional: 308 permanent redirect from old domain to `BASE_DOMAIN`. When set, `appmo self-update` generates a single Traefik catch-all config that redirects `*.old.example.edu` → `*.BASE_DOMAIN`
- `NOTIFY_WEBHOOK_URL=https://hooks.slack.com/...` — Optional: `notify` posts `{"text": ...}` for deploys, failed updates, rollbacks, crash loops, expiring certs. An app's own `NOTIFY_WEBHOOK_URL` wins; in app role (isolated) only the app's own is used, the global `.env` is unreadable there
- `TLS_EXPIRY_WARN_DAYS=14` — `check_tls_expiry` (autopull, daily) warns for the tls-config.yaml cert and each Let's Encrypt cert in `acme.json`

### Optional App `.env` Settings

- `MEMORY_LIMIT=512M`, `CPU_QUOTA=100%` — Resource limits
- `RATE_LIMIT_AVG=100`, `RATE_LIMIT_BURST=50` — Rate limiting
- `HEALTH_CHECK_PATH=/health` — Health check endpoint
- `AUTO_DEBUG=no` — Disable auto-debug error detection for this app
- `BACKUP_RETENTION=5` — Number of backups to keep per app (default: 5)
- `RESTART_LIMIT=5`, `RESTART_WINDOW=300` — Opt-in: systemd stops restarting after N starts in the window. Written as a drop-in `<unit>.service.d/restart-limit.conf` by `apply_restart_limit` (add, update, start, restart, restore), not into the unit file, because unit files are only written by `appmo add`
- `JOB_TIMEOUT=1h` — `TimeoutStartSec` of scheduled jobs
- `NOTIFY_WEBHOOK_URL` — Per-app webhook (see global settings)

### Scheduled jobs, rollback pins, crash loops

- **Jobs:** `appmo-schedule` in the app folder, lines `<OnCalendar> | <command>` (`schedule_parse_line` restricts the calendar's characters; `systemd-analyze calendar` validates it). `sync_scheduled_jobs` (add, update, restore) writes `appmotel-<app>.job-<n>.{service,timer}`, the command into `<config>/<app>/jobs/job-<n>.sh`, and the unit names into `<config>/<app>/jobs.list`. The dot cannot occur in app, component or Procfile names, so job units never collide with app units (`appmotel-<app>-job-1` would be app `<app>-job-1`'s unit). Everything that removes or toggles jobs reads `jobs.list`, not a glob. `restore_backup` removes the current jobs *before* the config restore replaces `jobs.list`, and rebuilds them even when the restore fails.
- **Rollback pin:** `<config>/<app>/pinned` (COMMIT, BACKUP, SINCE). Autopull skips pinned apps (still runs `check_crash_loop` and `check_app_errors`); a successful `cmd_update` deletes it; `cmd_isolate` refuses a pinned app. `create_backup` writes `COMMIT` (deployed HEAD) into each backup; `rollback_target` picks the newest backup (`sort -rV`) whose COMMIT differs from HEAD, skipping backups marked `ROLLBACK_SAFETY`. `cmd_rollback` holds `.autopull.lock` (fd 8) for the whole restore, makes that safety backup with `create_backup <app> keep-all` (no pruning, which could delete the target), and writes the pin after the restore whether it succeeded or not (the restore replaces the config dir). Backup ids get a `-N` suffix when two are made in one second. `restore_backup` reinstalls deps via `restore_app_deps` (same folder rules as `cmd_update`: backups leave out `.venv`/`node_modules` at any depth) and runs `reset-failed` before each start.
- **Crash loop:** `check_crash_loop` (autopull) compares `NRestarts` with `<data>/<app>/.restart-counts` from the previous run (not in backups). The hourly stamp `.crash-loop-reported` only expires; a quiet run does not clear it. A failed unit with `NRestarts > 0` means the start limit ended the restarts: systemd then reports `Result=exit-code`, not `start-limit-hit`. Read unit state with `unit_props` (an associative array; `systemctl show --value` with several properties prints them in systemd's order).

### Traefik & TLS

Per-app dynamic configs are auto-generated in `~/.config/traefik/dynamic/`. Wildcard certs (`*.BASE_DOMAIN`) are supported via pre-existing certs or DNS-01 challenge with Route53.

**CRITICAL Traefik v3:** TLS stores MUST be in dynamic config, not static. When using pre-existing wildcard certs, use bare `tls: {}` (not `certResolver`).

See `.claude/skills/traefik/SKILL.md` for configuration details.

## Systemd Architecture

| Tier | User | Capabilities |
|------|------|--------------|
| 1 | `apps` (operator) | Full control over appmotel user via sudoers |
| 2 | `appmotel` (service) | User services + limited sudo for Traefik only |
| 3 | Root | Traefik service management only |

```bash
sudo -u appmotel sudo systemctl restart traefik-appmotel  # Traefik (system service)
sudo -u appmotel systemctl --user restart appmotel-myapp   # Apps (user service)
```

### Isolated apps (`appmo add --isolated`, `appmo isolate`)

User-facing docs: `docs/ISOLATED-APPS.md`.

An isolated app runs as its own user `a-<app>` (group `appmotel-apps`, home mode 700). The root helper `bin/appmotel-user` (installed to `/usr/local/bin`) creates and deletes these users and writes `/etc/sudoers.d/appmotel-a-<app>` so that `appmotel` may run anything as that user. The app user has no sudo rights; the operator sudoers rules exclude `!%appmotel-apps`.

- `bin/appmo` has two roles. Run as `appmotel` it is in **admin** role. Run as an `a-*` user it is in **app** role (`APPMO_ROLE=app`): all per-app paths (`APPS_CONFIG_DIR`, `APPS_DATA_DIR`, `SYSTEMD_USER_DIR`, `BACKUPS_DIR`) point into that user's home, it never elevates, and it does not write Traefik config.
- In admin role, an isolated app has only `~/.config/appmotel/<app>/isolated.conf` (user, port). `main()` sends per-app commands to `run_appmo_as_app`, which runs `appmo` as the app user, then `sync_isolated_traefik` rebuilds the route. Values read from the app user's files are untrusted; `create_traefik_config` validates them.
- `secure_appmotel_files` (same code in `install.sh` and `bin/appmo`, also run by autopull) removes group/other access from everything in `/home/appmotel` except `~/.local/bin`. `/home/appmotel` is world-traversable (751) for the `/usr/local/bin/appmo` symlink, so these modes are what keeps app users out.
- `install_app_port_firewall` (root part of `install.sh`) installs `appmotel-firewall.service`, which loads `/etc/appmotel/app-ports.nft`: new TCP connections to 10001-59999 are dropped unless they come in on `lo` (Traefik uses `http://localhost:<port>`). Keep `ct state new` in that rule: the ephemeral port range overlaps, and replies to outgoing connections must pass.
- `install_journal_access` (root part of `install.sh`) writes `/etc/tmpfiles.d/appmotel-journal.conf`, a read ACL on `/var/log/journal` for `appmotel-ops` and the user `appmotel`. A group cannot join `systemd-journal`, and an ACL also covers members added later. `appmotel` needs it because it is a system user (uid < 1000): journald writes its user services' logs into the system journal, so without the ACL `appmo logs` and auto-debug read nothing for non-isolated apps (isolated `a-*` users have uids ≥ 1000 and their own journal files). Skipped with a WARN if the journal is volatile.
- The same table has an `output` chain: uids in `@app_uids` (isolated app users) may open new connections to 10001-59999 on `lo` only when `uid . port` is in `@own_ports`. `appmotel-user firewall` (root, also `ExecStartPost` of the unit, and after create/delete) writes both sets into `/etc/appmotel/app-users.nft` from the members of `appmotel-apps` and appmotel's `isolated.conf`; `sync_isolated_traefik` calls it when the port changes and refuses a port of another app. Normal apps (uid `appmotel`) are not restricted.
- `check_acme_cert` (autopull, admin role): with `USE_LETSENCRYPT=yes`, if Traefik still serves `TRAEFIK DEFAULT CERT` for the first app that has a route 10 minutes after it started, restart Traefik (stamp `~/.local/share/appmotel/.acme-restart`, once an hour). `appmo env <app> set|unset` hold a `flock` on `<app>/.env.lock` (agents call in parallel). Traefik does not retry a failed ACME order by itself.
- `~/.local/bin/.appmo-apps` (644, written by `refresh_app_list` after add/isolate/remove/autopull/self-update) is the app-name list for tab completion; the config dir is 700.

## AWS Deployment

`install-aws.sh` automates EC2 deployment with Route53 DNS. On AWS, `install.sh` automatically configures **dnsmasq** for local DNS resolution (hairpin NAT workaround) so the server can reach its own apps via `*.BASE_DOMAIN`.

## Auto-Debug (Error Detection)

During each autopull cycle, appmotel scans app logs for errors. If `claude` (Claude Code CLI) and `gh` (GitHub CLI) are installed, it automatically analyzes errors and files GitHub issues. See **[docs/AUTO-DEBUG.md](docs/AUTO-DEBUG.md)** for full details, prerequisites, and configuration.

## Docs Site

`docs/` and `zensical.toml` are published to GitHub Pages by `.github/workflows/docs.yml` (`pip install zensical && zensical build --clean`, pushed to `gh-pages` on push to main). CI overwrites `docs/index.md` and `docs/examples.md` from `README.md` and `examples/README.md`, so edit the READMEs, not those copies.

## Additional Documentation

- **[docs/AUTO-DEBUG.md](docs/AUTO-DEBUG.md)** — Automated error detection and GitHub issue filing
- **[docs/MULTI-COMPONENT.md](docs/MULTI-COMPONENT.md)** — Multi-component app deployment
- **[docs/ISOLATED-APPS.md](docs/ISOLATED-APPS.md)** — Apps that run as their own Linux user
- **[docs/TLS-CERTIFICATES.md](docs/TLS-CERTIFICATES.md)** — TLS certificate setup
- **[docs/ENV-MANAGEMENT.md](docs/ENV-MANAGEMENT.md)** — Environment variable and .env file management
- **[docs/DEV-SETUP.md](docs/DEV-SETUP.md)** — Development environment setup and permission model
- **[docs/IMPLEMENTATION.md](docs/IMPLEMENTATION.md)** — Architecture and design decisions
- **[docs/TESTING.md](docs/TESTING.md)** — Comprehensive testing procedures
