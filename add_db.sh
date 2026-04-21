#!/usr/bin/env bash
# add_db.sh — create MySQL database, user@localhost + user@%, and grants (MySQL 8+).
#
# PREREQUISITES (server):
#   MySQL 8+ client/server; MariaDB may need minor SQL tweaks.
#   Run as a user who can run `sudo mysql` (passwordless sudo recommended for automation).
#   After clone: chmod +x add_db.sh
#
# EXIT CODES:
#   0  Success, or database already exists (no changes in that case).
#   1  Usage / validation / missing mysql / sudo or SQL failure.
#   2  MySQL user name already exists (any host); no DDL run.
#
# USAGE:
#   ./add_db.sh <dbname> <username> <userpassword>
#
# PASSWORDS:
#   Single quotes in the password are escaped for SQL. Other special characters should
#   be passed safely via shell quoting (e.g. ./add_db.sh db user 'p$a$$').
#
set -euo pipefail

usage() {
  echo "Usage: $0 <dbname> <username> <userpassword>" >&2
  echo "See header comments in $0 for prerequisites and exit codes." >&2
  exit 1
}

if [[ $# -ne 3 ]]; then
  usage
fi

DB_NAME=$1
DB_USER=$2
USER_PASS=$3

IDENT_RE='^[a-zA-Z0-9_]+$'
if [[ ! "$DB_NAME" =~ $IDENT_RE ]]; then
  echo "Invalid dbname (use only letters, digits, underscore): $DB_NAME" >&2
  exit 1
fi
if [[ ! "$DB_USER" =~ $IDENT_RE ]]; then
  echo "Invalid username (use only letters, digits, underscore): $DB_USER" >&2
  exit 1
fi

if ! command -v mysql >/dev/null 2>&1; then
  echo "mysql client not found in PATH." >&2
  exit 1
fi

# Escape single quotes for use inside SQL single-quoted string literals.
escape_sql_single_quotes() {
  local s=$1
  s="${s//\'/\'\'}"
  printf '%s' "$s"
}

# Phase A — read-only checks only (no DDL).
counts_query="SELECT
  (SELECT COUNT(*) FROM information_schema.SCHEMATA WHERE SCHEMA_NAME = '${DB_NAME}') AS db_cnt,
  (SELECT COUNT(*) FROM mysql.user WHERE User = '${DB_USER}') AS user_cnt;"

if ! count_line=$(sudo mysql -N -B -e "$counts_query"); then
  echo "Failed to query MySQL (sudo mysql). Check sudo and server connectivity." >&2
  exit 1
fi

read -r db_count user_count <<<"$count_line"
db_count=$(echo "$db_count" | tr -d '[:space:]')
user_count=$(echo "$user_count" | tr -d '[:space:]')

# Phase B — exits before CREATE DATABASE.
if [[ "${db_count:-0}" != "0" ]]; then
  echo "Database already exists: ${DB_NAME} — nothing to do." >&2
  exit 0
fi

if [[ "${user_count:-0}" != "0" ]]; then
  echo "MySQL user already exists: ${DB_USER} — aborting (no database or user created)." >&2
  exit 2
fi

# Phases C–D — DDL via temp SQL file (safe for passwords with \$ \` etc. in bash).
pass_sql=$(escape_sql_single_quotes "$USER_PASS")
tmp=$(mktemp)
chmod 600 "$tmp"
cleanup() { rm -f "$tmp"; }
trap cleanup EXIT

{
  printf 'CREATE DATABASE `%s`;\n' "$DB_NAME"
  printf "CREATE USER '%s'@'localhost' IDENTIFIED BY '%s';\n" "$DB_USER" "$pass_sql"
  printf "CREATE USER '%s'@'%%' IDENTIFIED BY '%s';\n" "$DB_USER" "$pass_sql"
  # Single-quoted formats so backticks are literal (double quotes would run command substitution).
  printf 'GRANT ALL PRIVILEGES ON `%s`.* TO '\''%s'\''@'\''localhost'\'';\n' "$DB_NAME" "$DB_USER"
  printf 'GRANT ALL PRIVILEGES ON `%s`.* TO '\''%s'\''@'\''%%'\'';\n' "$DB_NAME" "$DB_USER"
  printf '%s\n' 'FLUSH PRIVILEGES;'
} >"$tmp"

if ! sudo mysql <"$tmp"; then
  echo "Failed to apply DDL (CREATE DATABASE / users / grants)." >&2
  exit 1
fi

trap - EXIT
cleanup

echo "Created database ${DB_NAME}, user ${DB_USER}@localhost and @%, with full privileges on ${DB_NAME}.*"
