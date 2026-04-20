# add_db.sh

Bash helper for a **Linux server** with **MySQL 8+**. It provisions a new database, creates matching MySQL accounts at **`'user'@'localhost'`** and **`'user'@'%'`** with the same password, and grants **full privileges** on that database only.

The script runs **read-only checks first** (database exists? user name already used?). It only runs `CREATE DATABASE` after those checks pass, so it does not create an empty database when the MySQL user already exists.

---

## Requirements

| Requirement | Why |
|-------------|-----|
| **MySQL 8+** (client + server) | Uses `CREATE USER … IDENTIFIED BY …` and `GRANT` syntax typical of MySQL 8. MariaDB may need small SQL changes. |
| **`mysql` client** in `PATH` | Script checks `command -v mysql`. |
| **`sudo mysql`** as the invoking user | Runs DDL and queries as the OS user you choose, elevating to MySQL via `sudo` (often passwordless on servers). |
| **Unix line endings** for `add_db.sh` | If you edit on Windows, ensure the file uses **LF** so `bash` on the server does not fail on `$'\r'`. |

The script does **not** require the shell to be `root`; it requires working **`sudo mysql`** (same idea as local `mysql` auth via `auth_socket` for `root` on Ubuntu).

---

## Verify requirements

Run these on the **server** (copy `add_db.sh` there or clone the repo).

### 1. MySQL client

```bash
command -v mysql && mysql --version
```

### 2. `sudo mysql` (non-interactive if you automate)

```bash
sudo mysql -e "SELECT VERSION();"
```

If this prompts for a password every time, configure `sudoers` for your deploy user or run from an interactive session.

### 3. Privileges

The OS user you use must be allowed to run `sudo mysql` and MySQL must allow that session to read `information_schema`, `mysql.user`, and create databases/users (default for `root` via socket).

---

## Install the script

1. Copy `add_db.sh` to the server (e.g. `scp` or your repo).
2. Make it executable:

```bash
chmod +x add_db.sh
```

---

## Usage

```text
./add_db.sh <dbname> <username> <userpassword>
```

| Argument | Rules |
|----------|--------|
| **`<dbname>`** | Letters, digits, and underscore only (`[a-zA-Z0-9_]+`). |
| **`<username>`** | Same rule as dbname. |
| **`<userpassword>`** | Any string; single quotes `'` are escaped for SQL. Pass tricky passwords with **shell quoting** (see examples). |

Exactly **three** positional arguments are required (no flags).

### What the script does

1. **Checks only** — Queries whether the database exists and whether **any** `mysql.user` row already uses that **username** (any host).
2. **Stops early**
   - If the database **already exists** → exits **0**, prints a message, **no** DDL.
   - Else if the username **already exists** → exits **2**, **no** `CREATE DATABASE`, **no** user or grants (strict).
3. **Otherwise** — `CREATE DATABASE`, `CREATE USER` for `@localhost` and `@'%'`, `GRANT ALL PRIVILEGES` on `` `<dbname>`.* `` to both, `FLUSH PRIVILEGES`.

### Exit codes

| Code | Meaning |
|------|--------|
| **0** | Success, **or** database already existed (script makes no changes in that case). |
| **1** | Bad usage, invalid name, missing `mysql`, `sudo mysql` / SQL failure. |
| **2** | MySQL user name already exists; nothing created. |

### Examples

**Typical run:**

```bash
./add_db.sh myapp_db myapp_user 'a-strong-password-here'
```

**Password with spaces or shell-special characters** — use single quotes around the password argument:

```bash
./add_db.sh myapp_db myapp_user 'p$a$$ with spaces'
```

**Password containing a single quote** — use `'\''` inside single-quoted shell text, or pass from a variable:

```bash
PW="it's-complex"
./add_db.sh myapp_db myapp_user "$PW"
```

### What gets created (MySQL)

| Item | Details |
|------|--------|
| Database | `` `dbname` `` (from `<dbname>`). |
| Users | `'username'@'localhost'` and `'username'@'%'` with the same password. |
| Grants | `ALL PRIVILEGES` on `` `dbname`.* `` for both accounts. |

---

## Troubleshooting

| Symptom | What to check |
|---------|----------------|
| `mysql client not found in PATH` | Install the MySQL client package or fix `PATH`. |
| `Failed to query MySQL (sudo mysql)` | `sudo` policy, MySQL service up (`systemctl status mysql` or `mariadb`), and that `sudo mysql` works interactively. |
| `syntax error near unexpected token $'\r'` | Convert `add_db.sh` to LF line endings (e.g. `dos2unix add_db.sh` on the server). |
| `Invalid dbname` / `Invalid username` | Use only letters, digits, underscore. |
| DDL fails after checks | MySQL error text from `sudo mysql`; disk space, `max_user_connections`, reserved names, etc. |

---

## Security notes

- Putting passwords on the **command line** exposes them briefly in **process listings** (`ps`). Prefer running from a **secure shell** or a secret manager that injects env/stdin if your policy requires it; this script follows the simple three-argument interface by design.
- The temp SQL file used during DDL is created with mode **600** and removed after a successful run.
- Accounts at **`@'%'`** can connect from **any host** that can reach MySQL and passes server `bind-address` / firewall rules. Lock down MySQL port and host allowlists if you do not need remote access.
