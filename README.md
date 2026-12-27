# Appmotel

> A no-frills PaaS (Platform as a Service) system using ubiquitous components like systemd, GitHub, and Traefik.

[![License](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Bash](https://img.shields.io/badge/bash-4.4%2B-green.svg)](https://www.gnu.org/software/bash/)
[![Traefik](https://img.shields.io/badge/traefik-3.0%2B-blue.svg)](https://traefik.io/)

## Overview

Appmotel is a minimalist PaaS that makes deploying and managing web applications as simple as a single command. Deploy Python, Node.js, and Go applications with automatic HTTPS, health checks, rate limiting, and seamless updates—all managed through systemd user services and Traefik reverse proxy.

<img width="820" height="184" alt="image" src="https://github.com/user-attachments/assets/f1996bd3-bf33-4619-9cb4-25eaace8ad04" />

**Key Philosophy:**
- Use battle-tested, ubiquitous tools (systemd, Traefik, GitHub)
- No complex orchestration or containers required
- Simple, transparent operation
- Easily auditable Bash scripts

## ⚠️ Sysadmins: read this first, app isolation

**By default, all apps run as the same Linux user, `appmotel`.** Every app can read the files of every other app, including their `.env` files with passwords and API keys. If one app has a security hole, an attacker can read the secrets of all apps on the server.

Use **isolated apps** for any app that holds secrets, or that you do not fully trust:

```bash
appmo add --isolated myapp user/repo      # new app, runs as its own user a-myapp
appmo isolate myapp                       # move an existing app to its own user
```

An isolated app runs as its own Linux user `a-<app>`. It cannot read appmotel's files, the files of other apps, or the TLS keys, and it has no `sudo` rights. `appmotel` and the operator still control it with the same `appmo` commands. On the server, an isolated app can connect only to its own app port, not to the ports of other apps.

Read **[Isolated Apps](docs/ISOLATED-APPS.md)** before you use it: it explains what is protected, what is not, and how to upgrade an existing server.

## Features

### 🚀 Core Features
- **One-Command Deploy**: `appmo add myapp https://github.com/user/repo main`
- **Subfolder Deploy**: Deploy from repository subfolders using GitHub tree URLs
- **Multi-Component Apps**: Auto-detects and deploys frontend + backend as unified app
- **Automatic HTTPS**: Let's Encrypt integration via Traefik with wildcard certificate support
- **Zero-Downtime Updates**: Automatic backup and rollback on failure
- **Multi-Process Apps**: Procfile support for apps requiring multiple processes
- **Auto-Deploy**: Automatic git polling and deployment every 2 minutes

### 🛡️ Security & Reliability
- **Rate Limiting**: Configurable request rate limiting per app (default: 100 req/sec)
- **Health Checks**: Automatic health monitoring with 30-second intervals
- **Resource Limits**: CPU and memory limits per app (default: 512M memory, 100% CPU)
- **Automatic Backups**: Every update creates a timestamped backup
- **SSL/TLS**: Automatic HTTPS with Let's Encrypt or existing wildcard certificates
- **Isolated Apps**: `appmo add --isolated` runs an app as its own Linux user (see [Isolated Apps](docs/ISOLATED-APPS.md))

### 🎯 Developer Experience
- **Simple CLI**: Intuitive `appmo` command (also installed as `appmotel`) with shell completion
- **Environment Variables**: `.env` file support with proper quote handling
- **Real-Time Logs**: `appmo logs <app>` shows live application logs
- **Exec Commands**: Run commands in app environment with `appmo exec`
- **Backup/Restore**: One-command backup and restore functionality

### 🔧 Supported Platforms
- **Python**: Virtual environment setup with `requirements.txt` or `pyproject.toml`; a Python version asked for with `PYTHON_VERSION` (app `.env`), `.python-version` or `requires-python` is installed with [uv](https://docs.astral.sh/uv/)
- **Node.js**: Auto-builds Next.js static export and Vite+TypeScript apps
- **Go**: Automatic build with `go.mod` (supports `cmd/` directory structure)
- **Multi-Component**: Frontend/backend in `{component}/` or `src/{component}/` directories
- **Multi-Process**: Procfile support (web, worker, etc.)

## Quick Start

### Prerequisites
- Ubuntu 26.04 LTS (or similar Linux distribution)
- Root access for initial setup
- Domain name with DNS configured (see [DNS Configuration](#dns-configuration) below)

### Installation

**Step 1: System-level setup (as root)**

Run this once to create the `appmotel` user, configure systemd services, and set up permissions:

```bash
curl -fsSL "https://raw.githubusercontent.com/dirkpetersen/appmotel/main/install.sh?$(date +%s)" | sudo bash
```

**Step 2: User-level setup (as appmotel user)**

Switch to the `appmotel` user and run the installation to download Traefik, install the CLI tool, and configure everything:

```bash
sudo su - appmotel
curl -fsSL "https://raw.githubusercontent.com/dirkpetersen/appmotel/main/install.sh?$(date +%s)" | bash
```

This installs everything under `/home/appmotel` and starts the necessary services.

> **Alternative:** If you have the repository cloned locally, you can run `sudo bash install.sh` (Step 1) and `bash install.sh` (Step 2) from the repo directory instead.

**Step 3: Allow people to use `appmo` (as root)**

Step 1 prints these commands at its end, and which app will get `https://BASE_DOMAIN` (see [An app at the base domain itself](#an-app-at-the-base-domain-itself)).

> 👉 Which group is right for a person? See the table **[Users and operators: who is who](#users-and-operators-who-is-who)**.

Step 1 creates two groups: `appmotel-users` for people who deploy apps, and `appmotel-ops` for the admins of appmotel itself. Members of `appmotel-users` may run the `appmo` command, and nothing else, as the `appmotel` user. They type `appmo ...` directly; `sudo -u appmotel` is not needed. Add each person once:

```bash
sudo usermod -aG appmotel-users joe
```

Joe must log in again, so that the new group is active. Then Joe can run:

```bash
appmo list
appmo add --isolated myapp joe/myrepo main
```

To remove the access again: `sudo gpasswd -d joe appmotel-users`.

An admin of appmotel goes into the operator group instead:

```bash
sudo usermod -aG appmotel-ops alice
```

> ⚠️ A member controls **all** apps, not only the apps that this person added. For example, `appmo exec` runs any command in any app, and `appmo env` shows its secrets. Add only people that you trust with every app on this server. Members get no root rights, and no shell as `appmotel`.

**Who did what:** every `appmo` command of a member is written to syslog with the real user name. Two records are kept:

```bash
journalctl -t appmo                      # from appmo:  user=joe as=appmotel cmd=appmo add --isolated myapp ...
journalctl _COMM=sudo | grep appmo       # from sudo:   joe : ... USER=appmotel ; COMMAND=/home/appmotel/.local/bin/appmo add ...
```

On systems that write syslog files, the same lines are in `/var/log/auth.log` (Debian, Ubuntu) or `/var/log/secure` (RHEL).

#### Users and operators: who is who

Think of appmotel as a building with many apartments, where each app is an apartment.

- **Users** (the group `appmotel-users`) are like the front-desk staff. They use one tool, the `appmo` command, to move apps in and out, restart them and look at them. They cannot do anything else as appmotel. Every action is written to a log with their name.
- **Operators** (the group `appmotel-ops`, and the user `apps`) are the caretakers. They have the master key: they can do anything as appmotel, also without `appmo`. For example, they can open a shell as appmotel, change the Traefik settings by hand or read the TLS keys. Only their `appmo` commands are logged in detail.
- Operators can also read the whole system journal (`journalctl`, `journalctl -t appmo`). `install.sh` gives the group `appmotel-ops` a read ACL on `/var/log/journal`, so new members need no extra group. This needs a persistent journal (`/var/log/journal` must exist; Ubuntu has it). Users in `appmotel-users` see only their own journal; they use `appmo logs <app>` for app logs.
- **Root** is the owner of the building and can do everything.

| | User | Operator |
|---|---|---|
| Add, update, restart, remove apps | yes | yes |
| See and change the settings of every app | yes (`appmo exec`, `appmo env`) | yes |
| Work as appmotel without `appmo` (shell, Traefik, TLS keys) | no | yes |
| Everything logged with the person's name | yes | only `appmo` commands |
| How to add a person | `sudo usermod -aG appmotel-users joe` | `sudo usermod -aG appmotel-ops alice` |
| How to remove a person | `sudo gpasswd -d joe appmotel-users` | `sudo gpasswd -d alice appmotel-ops` |

After a change, the person must log in again.

Important: a user can still reach **every** app, not only their own apps. appmotel has no "my apps only" right. So both roles are for people you trust. Make developers users, and make only the admins of appmotel itself operators.

Being a user does not make anyone an operator. A person in both groups is an operator.

More operators without the group: `OPERATOR_USERS` in `/home/appmotel/.config/appmotel/.env` (default `apps`) takes user names and other `%groups`, then run `sudo bash install.sh`. `appmotel-ops` is always added. `OPERATOR_USERS="ALL"` makes every account on the machine an operator; use it only where every login is trusted.

#### Upgrading an existing server

`appmo self-update` updates the `appmo` command, Traefik and the configs, but it cannot change the sudo rules or create groups, because it does not run as root. After an upgrade that changes rights (for example the groups `appmotel-users` and `appmotel-ops`), run both parts, from a checkout of the new version:

```bash
sudo bash install.sh        # part 1 (root): groups and sudo rules
appmo self-update           # part 2: the new appmo, Traefik and configs
```

The order does not matter. Until part 2 is done, operators keep working, but members of `appmotel-users` are refused: they need the new `appmo`.

### Deploy Your First App

```bash
# Add and deploy an app
appmo add myapp https://github.com/username/myrepo main

# Or deploy from a subfolder (GitHub tree URL)
appmo add myapp https://github.com/username/myrepo/tree/main/apps/myapp

# Check status
appmo status myapp

# View logs
appmo logs myapp

# Your app is now live at: https://myapp.apps.yourdomain.edu
# (first app without a wildcard certificate: https://apps.yourdomain.edu)
```

## Usage

### CLI Commands

```bash
# Application Management
appmo add <app-name> <url|user/repo> [branch] # Deploy a new app
appmo add <app-name> <github-tree-url>        # Deploy from subfolder
appmo add --isolated <app-name> <url>         # Deploy as its own Linux user a-<app-name>
appmo deploy-key <app-name> [url]             # Read-only SSH key for a private repo (see below)
appmo isolate <app-name>                      # Move an existing app to its own user
appmo remove <app-name>                       # Remove an app (alias: rm)
appmo list                                    # List all apps (alias: ls)
appmo status [app-name]                       # Show app status

# App Control
appmo start <app-name>                        # Start an app
appmo stop <app-name>                         # Stop an app
appmo restart <app-name>                      # Restart an app
appmo update <app-name>                       # Update app (auto-backup & rollback)
appmo rollback <app-name> [backup-id]         # Back to the version before the last update, pinned
appmo unpin <app-name>                        # Let autopull update a rolled-back app again

# Updates & Automation
appmo check [app-name]                        # Check for updates (no deploy)
appmo autopull                                # Check all apps for updates and deploy

# Environment Management
appmo env <app-name>                          # Edit app's .env file (vim, mouse off for copy and paste)
appmo env <app-name> get KEY                  # Print one value
appmo env <app-name> set KEY VALUE            # Set one value (then appmo restart <app-name>)
printf '%s' "$SECRET" | appmo env <app-name> set KEY   # Value from stdin: not in the logs
appmo env <app-name> set < secrets.env        # Many KEY=VALUE lines from stdin (all or none)
appmo env <app-name> unset KEY                # Remove a variable

# Monitoring & Debugging
appmo logs <app-name> [lines]                 # View application logs (and scheduled jobs)
appmo logs <app-name> --since "1h ago" --grep 'ERROR|Traceback'   # Search; --follow to watch
appmo top [app-name...]                       # Memory, CPU time, restarts, disk per app
appmo certs                                   # TLS certificates and when they expire
appmo exec <app-name> <command>               # Run command in app environment

# Backup & Restore
appmo backup <app-name>                       # Create backup
appmo restore <app-name> [backup-id]          # Restore from backup
appmo backups <app-name>                      # List available backups (with their commit)
appmo backup-verify <app-name> [backup-id]    # Check a backup can be restored (default: newest)

# System Maintenance
appmo self-update                             # Update appmo CLI, Traefik, and configs
```

`appmo rollback` restores the newest backup of a different commit, which is the version from before the last update. It brings back both the code and the `.env` from that time, and reinstalls the dependencies. It backs up the current state first, so `appmo restore <app> <id>` can undo it (`appmo backups` marks that backup "state before a rollback"; a second `appmo rollback` skips it and goes one version further back). It then **pins** the app: autopull leaves it alone, because it would otherwise deploy the bad commit again within two minutes. The app is pinned even if the restore fails, so that autopull does not deploy over a half-restored app. `appmo unpin` (next autopull) or `appmo update` (now) follows the branch again. `appmo status` shows the pin; `appmo isolate` refuses a pinned app, because the isolated copy is deployed from the branch.

`appmo backup-verify` restores nothing. It checks that the code archive reads to the end, extracts to an intact git repository (`git fsck`) of the recorded commit, that the settings parse, and that the unit files and the Traefik route are in the backup.

### Private Repositories (Deploy Keys)

A private repo needs credentials to clone and to pull every two minutes. Give each app its own **deploy key**: an SSH key that can read only that one repo. Do not give appmotel a personal key, which could read every repo of that account.

```bash
appmo deploy-key mywiki https://github.com/myorg/mywiki   # 1. creates the key, prints it
# 2. add the printed key on GitHub: repo > Settings > Deploy keys,
#    leave "Allow write access" unchecked (or: gh repo deploy-key add)
appmo deploy-key mywiki https://github.com/myorg/mywiki   # 3. checks access
appmo add mywiki https://github.com/myorg/mywiki          # 4. clones with the key
```

For an app that is already deployed, steps 1-3 are enough: `appmo deploy-key <app-name>` (no URL) switches the app to SSH once the key works, and autopull keeps pulling with it.

- The key is `~/.ssh/deploy_<app-name>` of the user the app runs as (appmotel, or `a-<app-name>` for isolated apps). The repo's own git config (`core.sshCommand`) uses only this key.
- GitLab and other hosts work the same way (`https://host/group/repo`).
- `appmo remove` deletes the key. Remove it from the repo's deploy keys too.

### Application Requirements

Each app repository must contain:

**1. `.env` file** - Environment variables and configuration
```bash
PORT=8000
APP_NAME="My Application"

# Optional: Resource limits
MEMORY_LIMIT=512M
CPU_QUOTA=100%

# Optional: Rate limiting
RATE_LIMIT_AVG=100
RATE_LIMIT_BURST=50
# DISABLE_RATE_LIMIT=true

# Optional: Health checks
HEALTH_CHECK_PATH=/health
```

**2. `install.sh`** - Installation/setup script (run on deploy and update)
```bash
#!/usr/bin/env bash
echo "Installing dependencies..."
# Your installation commands here
```

**3. Application entry point** - One of:
- Python: `app.py` or `requirements.txt`
- Node.js: `package.json` with `start` script
- Go: `go.mod` (builds to `bin/` directory, supports `cmd/` structure)
- Procfile: For multi-process apps

### Procfile Support

For applications requiring multiple processes:

**Procfile:**
```
web: python app.py
worker: celery -A tasks worker
scheduler: python scheduler.py
```

Each process gets its own systemd service:
- `appmotel-myapp-web`
- `appmotel-myapp-worker`
- `appmotel-myapp-scheduler`

The `web` process receives the main port and is accessible via HTTPS.

### Scheduled Jobs

For periodic tasks, add a file `appmo-schedule` to the app folder. Each line is a [systemd calendar expression](https://www.freedesktop.org/software/systemd/man/latest/systemd.time.html#Calendar%20Events), ` | `, and a command:

```
# <when> | <command>   (runs in the app folder, with the app's .env and venv)
daily | python3 cleanup.py
*-*-* 02:30:00 | ./bin/report --email
Mon..Fri 08:00 | curl -fsS http://localhost:$PORT/tasks/digest
*:0/15 | python3 sync.py
```

`appmo add`, `update`, `restore` and `rollback` turn each line into a systemd timer `appmotel-<app>.job-<n>`. Missed runs (server off) run at the next boot. A job has the app's `MEMORY_LIMIT` and `CPU_QUOTA`, and is stopped after `JOB_TIMEOUT` (default `1h`). Lines that do not parse are skipped with a warning; check an expression with `systemd-analyze calendar '<when>'`. `appmo status` lists the jobs with their next run, `appmo logs` includes their output, and `appmo stop` / `start` pause and resume them. Test a command first with `appmo exec <app> <command>`.

## Configuration

### System Configuration

Configure Appmotel via `.env` file in the project root:

```bash
# Base domain for applications
BASE_DOMAIN="apps.yourdomain.edu"

# Let's Encrypt settings
USE_LETSENCRYPT="yes"
LETSENCRYPT_EMAIL="admin@yourdomain.edu"
LETSENCRYPT_MODE="http"  # or "dns" for DNS-01 challenge

# AWS credentials (only for DNS-01 mode with Route53)
AWS_ACCESS_KEY_ID="your-key"
AWS_SECRET_ACCESS_KEY="your-secret"
AWS_REGION="us-west-2"
```

**How the TLS certificate is chosen:**

1. A wildcard certificate for exactly `*.BASE_DOMAIN` in `/etc/letsencrypt/live/` (for example one that a sysadmin issued with certbot) is used for all apps. Certificates for other domains are never used.
2. Otherwise, with `USE_LETSENCRYPT=yes`, Traefik gets certificates from Let's Encrypt. With `LETSENCRYPT_MODE="http"` (port 80) it gets one certificate for each app, and with `"dns"` (Route53) one wildcard certificate for all apps. See [TLS Certificates](docs/TLS-CERTIFICATES.md).

On a new install with no such wildcard certificate, `install.sh` sets `USE_LETSENCRYPT=yes` by itself when no other program uses port 80, and an active ufw or firewalld allows it. It cannot see outside firewalls (such as an AWS security group). If those block port 80, Traefik only logs failed Let's Encrypt attempts. `LETSENCRYPT_EMAIL` is optional; Let's Encrypt rejects `example.com` addresses.

#### An app at the base domain itself

Apps are served at `https://<app>.BASE_DOMAIN`. One app, the root app, can have `https://BASE_DOMAIN` instead.

**Default:** if there is no wildcard certificate for `*.BASE_DOMAIN` (from certbot, or Let's Encrypt with `LETSENCRYPT_MODE="dns"`), the first app you add becomes the root app. A server with one DNS name then works without more DNS records. `appmo add` saves the choice as `ROOT_APP`. An app that already exists is never moved, and a route for `BASE_DOMAIN` that you made by hand turns the default off. When you remove the last app, `ROOT_APP` is cleared, and the next first app gets the base domain.

With a wildcard certificate there is no root app unless you choose one. To choose it yourself, name it in `/home/appmotel/.config/appmotel/.env`:

```bash
ROOT_APP="myapp"
```

Then run `appmo self-update`, or `appmo add myapp ...` if the app does not exist yet.

- The app moves: it no longer answers at `https://myapp.BASE_DOMAIN`. All other apps keep their address.
- `BASE_DOMAIN` needs its own DNS record. A wildcard record `*.BASE_DOMAIN` does not cover it.
- A wildcard certificate from certbot must also name `BASE_DOMAIN` (`-d '*.apps.example.edu' -d apps.example.edu`). Let's Encrypt through Traefik does this by itself.
- Only the global `.env` counts. An app cannot take the base domain with its own `.env`.
- Remove any route for `BASE_DOMAIN` that you made by hand in `~/.config/traefik/dynamic/`, or Traefik has two routes for one address.
- For no root app, set `ROOT_APP=""` and run `appmo self-update`. This also turns the default off.

#### Servers with more than one network card

By default Traefik listens on ports 80 and 443 on **all** addresses of the server. If the server has a second network card, for example for a storage network, apps are then also reachable on that network. To listen on one address only, set it in `/home/appmotel/.config/appmotel/.env`:

```bash
APPMOTEL_BIND_IP="192.0.2.40"     # the IP of the primary network card
```

Then run `appmo self-update`. Traefik then listens only on `192.0.2.40:80` and `192.0.2.40:443`. Use an IPv4 address, or an IPv6 address in brackets (`[2001:db8::40]`). An empty value (`APPMOTEL_BIND_IP=""`) means all addresses again.

- **First install:** the installer cannot know which card is the primary one, so it does not guess. Give the IP to the user part of the install: `APPMOTEL_BIND_IP="192.0.2.40" bash install.sh`. It is saved in the `.env`. If the server has more than one IP and none is set, the installer warns and lists the addresses.
- **Upgrades never undo a hand edit:** if `traefik.yaml` was changed by hand to listen on one IP and the `.env` has no `APPMOTEL_BIND_IP`, `install.sh` and `appmo self-update` keep that IP and save it in the `.env`.
- Your DNS records for `BASE_DOMAIN` must point to that IP (or to a public IP that is forwarded to it).
- The app ports themselves are already closed to other networks: they only accept connections from the server itself (see [Security Considerations](#security-considerations)).

### Per-App Configuration

Apps can override defaults in their `.env` file:

```bash
# Resource Limits
MEMORY_LIMIT=1G          # Max memory (default: 512M)
CPU_QUOTA=200%           # CPU quota (default: 100%)

# Rate Limiting
RATE_LIMIT_AVG=200       # Requests/sec average (default: 100)
RATE_LIMIT_BURST=100     # Burst requests (default: 50)
DISABLE_RATE_LIMIT=true  # Disable rate limiting

# Health Checks
HEALTH_CHECK_PATH=/api/health  # Health endpoint (default: /health)

# Crash loops: stop restarting after 5 starts in RESTART_WINDOW seconds (default
# 300). Unset (default): restart every 10 s forever. appmo restart starts it again.
RESTART_LIMIT=5
RESTART_WINDOW=300

# Scheduled jobs (appmo-schedule): stop a job after this long (default 1h)
JOB_TIMEOUT=2h

# Backups to keep (default 5)
BACKUP_RETENTION=5

# Chat webhook for this app (default: the global NOTIFY_WEBHOOK_URL)
NOTIFY_WEBHOOK_URL=https://hooks.slack.com/services/...
```

`RESTART_LIMIT` and `RESTART_WINDOW` go into a systemd drop-in (`appmotel-<app>.service.d/restart-limit.conf`) that `appmo start`, `restart`, `update` and `restore` rewrite, so after a change run `appmo restart <app>`.

### Notifications

With `NOTIFY_WEBHOOK_URL` set, appmotel posts one line to that chat webhook (Slack format `{"text": ...}`, which Mattermost, Rocket.Chat and Google Chat accept too). It posts for a deploy (old → new commit), a failed update and its automatic rollback, an `appmo rollback`, a crash loop, and a TLS certificate that expires within `TLS_EXPIRY_WARN_DAYS` (default 14). Set it in `~/.config/appmotel/.env` for all apps, or in an app's `.env` for that app. An isolated app has to set its own, because its user cannot read appmotel's `.env`.

A **crash loop** is a service that restarted 3 or more times between two autopull runs (2 minutes), or that systemd stopped restarting because of `RESTART_LIMIT`. Autopull logs it as an error and notifies at most once an hour per app. `appmo status` shows a crashed or failed service and its restart count.

## DNS Configuration

Appmotel requires DNS to route traffic from your domain (e.g., `apps.yourdomain.edu`) to your deployed applications. Each app gets a unique subdomain like `myapp.apps.yourdomain.edu`.

### Configuration Options

Choose the DNS configuration method that best fits your environment:

#### Option 1: AWS Route53 Automatic DNS (Best for AWS)

**When to use:**
- You're deploying on AWS EC2
- Your domain is hosted in Route53
- You want fully automatic DNS configuration

**Setup:**
Use the `install-aws.sh` script which automatically:
1. Creates an EC2 instance with IAM role for Route53 access
2. Detects your hosted zone
3. Creates wildcard DNS records (`*.apps.yourdomain.edu`)
4. Configures DNS-01 challenge for wildcard SSL certificates

```bash
bash install-aws.sh [--type t4g.small] [--region us-west-2] [--hosted-zone ZONE_ID]
bash install-aws.sh --hosted-zone ZONE_ID --subdomain apps   # BASE_DOMAIN=apps.<zone>
```

It uploads this checkout and runs both parts of `install.sh`. It never replaces existing DNS records unless you give `--force`. Use `--subdomain` if the zone is also used for other things: then the records are `appmotel.apps.<zone>` and `*.apps.<zone>`, and the zone's own records stay as they are. If your AWS user may not read IAM, an admin must create the role `appmotel-route53-role` and the instance profile `appmotel-instance-profile` once.

**Advantages:**
- ✅ Fully automatic DNS and SSL setup
- ✅ No manual DNS configuration required
- ✅ Wildcard certificates via DNS-01 challenge
- ✅ IAM role authentication (no AWS keys on server)

**Disadvantages:**
- ⚠️ AWS-specific (requires Route53 hosted zone)
- ⚠️ Requires AWS account with Route53 access

#### Option 2: Wildcard A Record (Recommended)

**When to use:**
- You control the DNS zone for your domain
- Your DNS provider supports wildcard records
- You want a simple, maintenance-free solution

**Setup:**
Add a wildcard A record in your DNS zone:

```dns
*.apps.yourdomain.edu.  IN  A  203.0.113.10
```

This routes ALL subdomains under `apps.yourdomain.edu` to your server.

**Advantages:**
- ✅ New apps automatically work without DNS updates
- ✅ Simple to configure (single DNS record)
- ✅ No additional software required
- ✅ Best for most use cases

**Disadvantages:**
- ⚠️ Not all DNS providers support wildcards
- ⚠️ All subdomains point to same IP (not ideal for split deployments)

#### Option 3: Individual CNAME or A Records (Fallback)

**When to use:**
- Your DNS provider doesn't support wildcard records
- You need explicit control over each subdomain
- You have a small number of apps

**Setup:**
For each app, add a DNS record:

**Option 3a: A Record (points directly to IP)**
```dns
myapp.apps.yourdomain.edu.  IN  A  203.0.113.10
```

**Option 3b: CNAME Record (points to another hostname)**
```dns
myapp.apps.yourdomain.edu.  IN  CNAME  server.yourdomain.edu.
```

**Advantages:**
- ✅ Works with all DNS providers
- ✅ Explicit control over each app's DNS
- ✅ Can point different apps to different servers

**Disadvantages:**
- ⚠️ Requires manual DNS update for EVERY new app
- ⚠️ More maintenance overhead
- ⚠️ DNS propagation delay for new apps

#### Option 4: On-Premises with Route53 DNS-01

> **Status:** `LETSENCRYPT_MODE="dns"` works with Route53 and gets one wildcard certificate for all apps. Automatic setup for on-premises servers is planned.

**When to use:**
- Your server is on-premises or in a non-AWS datacenter
- Port 80 is blocked by firewall or not exposed to the internet
- Your domain is hosted in AWS Route53
- You want automatic wildcard SSL certificates without HTTP-01 challenge

**Why this matters:**

Let's Encrypt offers two main challenge types for certificate validation:
- **HTTP-01:** Requires port 80 open to the internet (not always possible on-premises)
- **DNS-01:** Validates via DNS TXT records (works behind firewalls, supports wildcards)

With Route53 DNS-01 support, Traefik can:
1. Automatically create DNS TXT records in Route53 for certificate validation
2. Obtain and renew wildcard certificates (`*.apps.yourdomain.edu`)
3. Work entirely behind a firewall with no inbound port 80 required
4. Only requires outbound HTTPS access to Let's Encrypt and Route53 APIs

**Setup:**

```bash
# Install appmotel on your on-premises server
sudo bash install.sh
sudo su - appmotel
bash install.sh

# Configure Route53 DNS-01 in ~/.config/appmotel/.env
BASE_DOMAIN="apps.yourdomain.edu"
USE_LETSENCRYPT="yes"
LETSENCRYPT_EMAIL="admin@yourdomain.edu"
LETSENCRYPT_MODE="dns"              # Use DNS-01 challenge
AWS_HOSTED_ZONE_ID="Z1234567890"    # Your Route53 hosted zone ID
AWS_REGION="us-east-1"

# AWS credentials (if not using instance profile)
AWS_ACCESS_KEY_ID="AKIA..."
AWS_SECRET_ACCESS_KEY="..."
```

**Advantages:**
- ✅ Works behind firewalls (no inbound port 80 needed)
- ✅ Automatic wildcard certificates for all apps
- ✅ Certificate renewal without service interruption
- ✅ On-premises servers can use cloud DNS
- ✅ Single certificate covers all `*.apps.yourdomain.edu` subdomains

**Requirements:**
- AWS account with Route53 hosted zone
- IAM credentials with Route53 permissions (or EC2 instance role if on AWS)
- Outbound HTTPS access to Let's Encrypt and AWS APIs
- Wildcard A record in Route53 pointing to your server's public IP

**Network Requirements:**
```
Outbound only (no inbound ports required):
├── HTTPS (443) → acme-v02.api.letsencrypt.org (Let's Encrypt API)
├── HTTPS (443) → route53.amazonaws.com (Route53 API)
└── HTTPS (443) → sts.amazonaws.com (AWS STS for auth)
```

Set the values above, then run `appmo self-update`. See [TLS Certificates](docs/TLS-CERTIFICATES.md) for the IAM permissions and how to switch a running server.

---

### DNS Configuration Workflow

When you add a new app, Appmotel automatically displays DNS configuration guidance if the app URL is not yet accessible:

```bash
$ appmo add myapp https://github.com/username/myrepo main

App 'myapp' added successfully
URL: https://myapp.apps.yourdomain.edu

DNS Configuration Required:

   Configure DNS to route traffic to this app. Choose one option:

   Option 1 (Recommended): Wildcard A record
     *.apps.yourdomain.edu IN A 203.0.113.10
     → All subdomains automatically route to this server

   Option 2: Individual A record
     myapp.apps.yourdomain.edu IN A 203.0.113.10
     → Requires manual DNS update for each new app
```

**Note:** If you deployed via `install-aws.sh` with Route53, DNS is configured automatically and you won't see this message.

### Testing DNS Configuration

After configuring DNS, verify it's working:

```bash
# Test DNS resolution
dig myapp.apps.yourdomain.edu

# Test HTTP connectivity (should redirect to HTTPS)
curl -v http://myapp.apps.yourdomain.edu

# Test HTTPS connectivity
curl -v https://myapp.apps.yourdomain.edu

# Check certificate
openssl s_client -connect myapp.apps.yourdomain.edu:443 -servername myapp.apps.yourdomain.edu </dev/null 2>&1 | grep "subject="
```

### Troubleshooting DNS Issues

**DNS not resolving:**
- Check DNS propagation: `dig myapp.apps.yourdomain.edu`
- Wait for DNS TTL to expire (usually 300-3600 seconds)
- Verify your DNS records in your provider's control panel

**Certificate errors:**
- Ensure Let's Encrypt is enabled in `~/.config/appmotel/.env`
- Check Traefik logs: `sudo journalctl -u traefik-appmotel -f`
- Verify DNS is resolving correctly before attempting HTTPS

**404 errors on HTTPS:**
- Verify app is running: `appmo status myapp`
- Check Traefik dynamic config: `cat ~/.config/traefik/dynamic/myapp.yaml`
- Review app logs: `appmo logs myapp`

## Architecture

### Directory Structure

```
/home/appmotel/
├── .config/
│   ├── appmotel/apps/          # App metadata
│   │   └── <app-name>/
│   │       └── metadata.env
│   ├── traefik/
│   │   ├── traefik.yaml        # Static configuration
│   │   └── dynamic/            # Per-app routing configs
│   │       └── <app-name>.yaml
│   └── systemd/user/           # App services
│       └── appmotel-<app-name>.service
├── .local/
│   ├── bin/
│   │   ├── appmo               # CLI tool
│   │   └── traefik             # Traefik binary
│   └── share/
│       ├── appmotel/           # App repositories
│       │   └── <app-name>/repo/
│       └── appmotel-backups/   # Backups
│           └── <app-name>/
└── .bashrc
```

### System Architecture

```
┌─────────────────────────────────────────────┐
│              Internet (Port 80/443)         │
└─────────────────────┬───────────────────────┘
                      │
                      ▼
         ┌────────────────────────┐
         │   Traefik Proxy        │
         │   (System Service)     │
         │   - HTTPS/SSL          │
         │   - Rate Limiting      │
         │   - Health Checks      │
         └────────┬───────────────┘
                  │
      ┌───────────┼───────────┐
      ▼           ▼           ▼
┌──────────┐ ┌──────────┐ ┌──────────┐
│  App 1   │ │  App 2   │ │  App 3   │
│ (User    │ │ (User    │ │ (User    │
│ Service) │ │ Service) │ │ Service) │
│ :8000    │ │ :8001    │ │ :8002    │
└──────────┘ └──────────┘ └──────────┘
```

### Systemd Services

**System-level** (managed by system admin):
- `traefik-appmotel.service` - Runs as `appmotel` user with `CAP_NET_BIND_SERVICE`

**User-level** (managed by `appmotel` user):
- `appmotel-<app-name>.service` - Individual app services
- `appmotel-<app-name>-<process>.service` - Multi-process app services

## Automatic Deployment (Autopull)

Appmotel automatically checks all deployed apps for updates every 2 minutes using a systemd timer. When updates are detected, apps are automatically redeployed.

### How It Works

1. **Systemd Timer**: `appmotel-autopull.timer` runs every 2 minutes
2. **Git Polling**: The `appmo-autopull` script checks each app for updates
3. **Automatic Deploy**: When changes are found, `appmo update <app>` runs automatically
4. **Rollback on Failure**: If deployment fails, the previous version is automatically restored
5. **Pinned apps are skipped**: after `appmo rollback`, an app is not updated until `appmo unpin` or `appmo update`
6. **Health**: each run reports crash loops, and once a day expiring TLS certificates (see [Notifications](#notifications))

### Monitoring Autopull

```bash
# Check timer status
systemctl --user status appmotel-autopull.timer

# View autopull logs
journalctl --user -u appmotel-autopull -f

# Manually trigger a check
systemctl --user start appmotel-autopull.service
```

### Advantages

- **Works on private networks** - Only needs outbound git access
- **No webhooks required** - No public endpoints or firewall rules needed
- **Simple and reliable** - Pure bash with systemd
- **Easy to debug** - Standard systemd logging

### Optional: GitHub Actions (Advanced)

For more complex workflows (build steps, tests, multi-environment), you can use the GitHub Actions template in `templates/github-workflow.yml`. This requires SSH access to your server.

## Development

### Running Locally

Switch to the `appmotel` user for testing:
```bash
sudo su - appmotel
```

Clean home directory for fresh install testing:
```bash
# Reset appmotel home directory (executes as appmotel user)
sudo -u appmotel bash bin/reset-home.sh --force

# Run fresh installation
bash install.sh
```

### Bash Coding Standards

This project follows strict Bash 4.4+ standards:
- Strict mode: `set -o errexit -o nounset -o pipefail`
- Modern features: associative arrays, namerefs, parameter transformation
- Idempotent scripts: safe to run multiple times
- See `reqs/howto-bash.md` for complete guidelines

## Troubleshooting

### Check App Status
```bash
appmo status myapp
```

### View Logs
```bash
appmo logs myapp 100
```

### Manual Service Control
```bash
# As appmotel user
sudo su - appmotel
systemctl --user status appmotel-myapp
systemctl --user restart appmotel-myapp
journalctl --user -u appmotel-myapp -f
```

### Restore from Backup
```bash
# List backups
appmo backups myapp

# Restore specific backup
appmo restore myapp 2025-12-03-120000
```

### Check Traefik
```bash
sudo systemctl status traefik-appmotel
sudo journalctl -u traefik-appmotel -f
```

## Examples

### Python Flask App

**requirements.txt:**
```
flask==3.0.0
```

**app.py:**
```python
from flask import Flask
import os

app = Flask(__name__)

@app.route('/')
def hello():
    return f'Hello from {os.environ.get("APP_NAME", "Flask")}!'

if __name__ == '__main__':
    port = int(os.environ.get('PORT', 5000))
    app.run(host='0.0.0.0', port=port)
```

**.env:**
```bash
PORT=8000
APP_NAME="My Flask App"
```

**install.sh:**
```bash
#!/usr/bin/env bash
echo "Installing Flask application..."
echo "Installation completed successfully"
```

### Node.js Express App

**package.json:**
```json
{
  "name": "express-hello",
  "version": "1.0.0",
  "scripts": {
    "start": "node server.js"
  },
  "dependencies": {
    "express": "^4.18.0"
  }
}
```

**server.js:**
```javascript
const express = require('express');
const app = express();
const port = process.env.PORT || 3000;

app.get('/', (req, res) => {
  res.send(`Hello from ${process.env.APP_NAME || 'Express'}!`);
});

app.listen(port, () => {
  console.log(`Server running on port ${port}`);
});
```

**.env:**
```bash
PORT=8001
APP_NAME="My Express App"
```

**install.sh:**
```bash
#!/usr/bin/env bash
echo "Installing Express application..."
node --version
npm --version
echo "Installation completed successfully"
```

### Go HTTP Server

**go.mod:**
```go
module myapp

go 1.21
```

**main.go:**
```go
package main

import (
    "fmt"
    "net/http"
    "os"
)

func main() {
    port := os.Getenv("PORT")
    if port == "" {
        port = "8080"
    }

    http.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
        appName := os.Getenv("APP_NAME")
        if appName == "" {
            appName = "Go App"
        }
        fmt.Fprintf(w, "Hello from %s!", appName)
    })

    http.HandleFunc("/health", func(w http.ResponseWriter, r *http.Request) {
        w.WriteHeader(http.StatusOK)
        fmt.Fprint(w, "OK")
    })

    fmt.Printf("Server running on port %s\n", port)
    http.ListenAndServe(":"+port, nil)
}
```

**.env:**
```bash
PORT=8002
APP_NAME="My Go App"
```

**install.sh:**
```bash
#!/usr/bin/env bash
echo "Installing Go application..."
go version
echo "Installation completed successfully"
```

**Note:** Go apps are automatically built during deployment. The binary is placed in `bin/` and executed directly. For projects with multiple commands, use the standard `cmd/` directory structure:
```
myapp/
├── go.mod
├── cmd/
│   ├── server/
│   │   └── main.go
│   └── worker/
│       └── main.go
└── ...
```

## Security Considerations

- By default all apps run as the `appmotel` user and can read each other's files. Use `appmo add --isolated` or `appmo isolate` to run an app as its own user (see [Isolated Apps](docs/ISOLATED-APPS.md))
- appmotel's config and data folders are mode 700, `.env` files mode 600
- Traefik runs with minimal privileges using `CAP_NET_BIND_SERVICE`
- App ports (10001-59999) accept new connections only from the server itself. Many apps listen on all addresses (for example Flask with `host='0.0.0.0'`), so without this rule they could be reached past Traefik, also from a second network. `sudo bash install.sh` installs the rule as `appmotel-firewall.service` (an nftables table `inet appmotel`). Replies to the server's own outgoing connections are not affected. On the server itself, isolated app users may open connections only to their own app port; Traefik (`appmotel`), root and other users are not affected. To check: `sudo nft list table inet appmotel`. An admin who disables the service (`sudo systemctl disable --now appmotel-firewall`) keeps it disabled on reinstall.
- Apps are isolated by systemd resource limits
- HTTPS enforced via automatic redirect
- Rate limiting prevents abuse
- Regular backups enable quick recovery

## Performance

- **Port Range**: 10001-59999 automatically assigned
- **Default Limits**: 512M memory, 100% CPU per app
- **Rate Limiting**: 100 req/sec average, 50 burst
- **Health Checks**: 30s interval, 5s timeout

## Documentation

For detailed information about development, implementation, and testing:

- **[Isolated Apps](docs/ISOLATED-APPS.md)** - Run apps as their own Linux user: security model, commands, upgrade steps
- **[Development Setup](docs/DEV-SETUP.md)** - Complete development environment setup and execution model
- **[Implementation Details](docs/IMPLEMENTATION.md)** - Architecture, design decisions, and technical details
- **[Testing Guide](docs/TESTING.md)** - Comprehensive testing procedures and validation steps

## Contributing

We welcome contributions! Please ensure:
- Follow Bash 4.4+ coding standards (see `reqs/howto-bash.md`)
- All scripts are idempotent
- Test with `bash -n script.sh` before committing
- Update documentation for new features

## License

MIT License - See LICENSE file for details

## Credits

Built with:
- [Traefik](https://traefik.io/) - Modern reverse proxy
- [systemd](https://systemd.io/) - System and service manager
- [Let's Encrypt](https://letsencrypt.org/) - Free SSL/TLS certificates

---

**Made with ❤️ for simple, transparent deployments**
