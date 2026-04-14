# add_site.sh

Bash helper for **Ubuntu/Debian** systems using **Apache 2** (`apache2` package). It creates a document root, writes a new HTTP virtual host, enables the site, reloads Apache, and optionally runs **Certbot** with the Apache plugin to obtain a **Let’s Encrypt** certificate.

---

## Requirements

| Requirement | Why |
|-------------|-----|
| **Ubuntu or Debian** (or similar with `apt`, `systemd`, paths below) | Script uses `apache2ctl`, `/etc/apache2`, `a2ensite`, `systemctl`. |
| **Root** | Writes under `/etc/apache2` and `/var/www`. Run with `sudo`. |
| **Apache 2** (`apache2`, `apache2ctl`) | Serves the site; script validates with `apache2ctl configtest`. |
| **`certbot` + `python3-certbot-apache`** | Only if you **do not** use `--skip-cert`. Provides `certbot --apache`. |
| **DNS** | For TLS: hostname(s) must resolve to this server **before** Certbot runs (HTTP-01 challenge). |
| **Ports 80 and 443** reachable | 80 for the challenge and initial site; 443 after HTTPS is configured. |

PHP/Node are **not** required by the script; if Apache already runs PHP (e.g. `mod_php`), `.php` files under the new document root will be handled like your other sites.

---

## Verify requirements

Run these on the **server** (copy `add_site.sh` there or clone the repo).

### 1. OS and root

```bash
cat /etc/os-release | head -5
sudo -v && echo "sudo OK"
```

### 2. Apache

```bash
command -v apache2ctl && apache2ctl -v
systemctl is-active apache2 || systemctl is-active apache2.service
```

**Install if missing:**

```bash
sudo apt update
sudo apt install -y apache2
```

### 3. SSL module (recommended before HTTPS)

Certbot often enables `ssl` for you; you can confirm:

```bash
apache2ctl -M 2>/dev/null | grep ssl_module || true
```

**Enable if missing:**

```bash
sudo a2enmod ssl
sudo systemctl reload apache2
```

### 4. Certbot (skip if you always use `--skip-cert`)

```bash
command -v certbot && certbot --version
dpkg -l certbot python3-certbot-apache 2>/dev/null | awk '/^ii/ {print $2, $3}'
```

**Install if missing:**

```bash
sudo apt update
sudo apt install -y certbot python3-certbot-apache
```

### 5. DNS (before TLS)

Replace `example.com` with your domain.

```bash
getent ahosts example.com | head -5
# Optional: compare to this server’s public IP
curl -sS ifconfig.me; echo
```

For `--www`, also check `www.example.com`. Both should point at this host when you run the script **without** `--skip-cert`.

### 6. Firewall

If you use `ufw`:

```bash
sudo ufw status
```

**Allow HTTP/HTTPS if needed:**

```bash
sudo ufw allow 'Apache Full'
# or: sudo ufw allow 80,443/tcp
```

---

## Install the script

1. Copy `add_site.sh` to the server (e.g. `scp` or your repo).
2. Make it executable:

```bash
chmod +x add_site.sh
```

---

## Usage

```text
sudo ./add_site.sh <domain> [--www] [--email addr] [--skip-cert] [--force]
```

- **`<domain>`** — Hostname only (no `https://`, no path). Example: `example.com`.
- **`--www`** — Adds `www.<domain>` as `ServerAlias` and includes it in the Certbot request (needs DNS for both names).
- **`--email addr`** — Passed to Certbot as `-m`; enables `--non-interactive --agree-tos` for unattended certificate issuance.
- **`--skip-cert`** — Stops after HTTP vhost + reload. Use when DNS is not ready; run Certbot yourself later (the script prints a suggested command).
- **`--force`** — If `/etc/apache2/sites-available/<domain>.conf` already exists, disable that site, remove the old config, and write a new one. Use with care.

Flags can appear in any order **after** the domain, or mixed; the script accepts one positional domain and multiple flags.

### Examples

**Full automated HTTPS (recommended once DNS is correct):**

```bash
sudo ./add_site.sh example.com --www --email admin@example.com
```

**HTTP only for now (no Certbot):**

```bash
sudo ./add_site.sh example.com --skip-cert
```

**APEX only (no `www` on cert or vhost):**

```bash
sudo ./add_site.sh example.com --email admin@example.com
```

**Replace an existing site config:**

```bash
sudo ./add_site.sh example.com --force --www --email admin@example.com
```

### What gets created

| Item | Path |
|------|------|
| Document root | `/var/www/<domain>/public` |
| Apache site config | `/etc/apache2/sites-available/<domain>.conf` |
| Enabled site | Symlink under `/etc/apache2/sites-enabled/` (via `a2ensite`) |
| Log files (names) | `<domain>-access.log` and `<domain>-error.log` under Apache’s log directory (`$APACHE_LOG_DIR`, usually `/var/log/apache2`) |

The script sets ownership of the document root to `www-data` when that user exists.

### Help

```bash
./add_site.sh --help
```

(Shows usage; still requires `sudo` for an actual install.)

---

## Troubleshooting

| Symptom | What to check |
|---------|-----------------|
| `apache2ctl not found` | Install `apache2` (see above). On RHEL/CentOS the binary is `httpd`; this script targets Debian-style `apache2`. |
| `certbot not found` | Install `certbot` and `python3-certbot-apache`, or use `--skip-cert`. |
| Certbot fails / timeout | DNS, firewall (80), and that nothing else is binding port 80 for that host. Re-run: `sudo certbot --apache` with the same `-d` flags. |
| `Site config already exists` | Use a new domain, remove the old config manually, or use `--force`. |
| Apache reload fails | Run `sudo apache2ctl configtest` and fix reported errors. |

---

## Security notes

- Do not leave a **`phpinfo()`** or other debug file on production document roots.
- After confirming TLS, consider whether you need HSTS or extra hardening in the vhost (not added by this script).
