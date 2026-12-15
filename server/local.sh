#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
mkdir -p .local
if ! command -v cargo >/dev/null; then source "$HOME/.cargo/env"; fi
cargo build --manifest-path server/Cargo.toml --locked
export SADHANA_DB="$PWD/.local/sadhana.sqlite"
export SADHANA_LOCAL_HTTP=1 SADHANA_BIND=127.0.0.1:8787
export SADHANA_STATIC="$PWD/admin/dist"
if [[ ! -s .local/mobile.json ]]; then
  printf '{"SADHANA_URL":"http://127.0.0.1:8787","SADHANA_APP_KEY":"%s"}\n' "$(openssl rand -hex 32)" > .local/mobile.json
fi
SADHANA_APP_KEY=$(node -p "require('./.local/mobile.json').SADHANA_APP_KEY")
export SADHANA_APP_KEY
if [[ ! -f "$SADHANA_DB" ]]; then
  openssl rand -hex 16 > .local/admin-password
  server/target/debug/sadhana-server add-admin admin < .local/admin-password
  echo 'Локальный логин admin, пароль в .local/admin-password'
fi
if [[ "${1:-}" == "--init" ]]; then exit 0; fi
(cd admin && npm run build)
exec server/target/debug/sadhana-server
