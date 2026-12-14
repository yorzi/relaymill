#!/bin/sh
# Local trial only. No host trust changes or public listeners.
set -eu
umask 077
cd "$(dirname "$0")"
export LOCAL_UID="$(id -u)" LOCAL_GID="$(id -g)"
root=storage/local-preview
keys=$root/instance.keys
stamp=$root/data/.instance
compose() { docker compose --project-name relaymill-local --file compose.yaml "$@"; }
fail() { printf '%s\n' "$1" >&2; exit 1; }
usage() { fail 'Usage: ./install.sh [--check|--local|--status|--stop]'; }
[ "$#" -le 1 ] || usage
mode=--local
if [ "$#" -eq 1 ]; then mode=$1; fi
case "$mode" in --check|--local|--status|--stop) ;; *) usage ;; esac
# Keep the published address fixed in Compose. Explicitly export the default
# so a project's .env cannot change the port behind the health check.
export RELAYMILL_LOCAL_PORT="${RELAYMILL_LOCAL_PORT-8443}"
port=$RELAYMILL_LOCAL_PORT
case "$port" in
  ''|0*|*[!0-9]*|??????*) fail 'RELAYMILL_LOCAL_PORT must be a decimal port from 1024 to 65535.' ;;
esac
[ "$port" -ge 1024 ] && [ "$port" -le 65535 ] || fail 'RELAYMILL_LOCAL_PORT must be a decimal port from 1024 to 65535.'
command -v docker >/dev/null || fail 'Install Docker with Compose before running the local preview.'
# The Docker CLI gives an explicit context precedence over DOCKER_HOST.
endpoint=${DOCKER_HOST:-}
if [ -n "${DOCKER_CONTEXT:-}" ] || [ -z "$endpoint" ]; then
  endpoint=$(docker context inspect --format '{{.Endpoints.docker.Host}}') || fail 'Cannot inspect the active Docker context.'
fi
case "$endpoint" in
  unix://*) ;;
  *) fail 'Select a local Docker engine for this trial.' ;;
esac
owners=$(docker ps -a --filter label=com.docker.compose.project=relaymill-local --format '{{.Label "com.docker.compose.project.working_dir"}}') ||
  fail 'Cannot check which checkout owns relaymill-local. Check local Docker access.'
owners=$(printf '%s\n' "$owners" | sort -u)
[ -z "$owners" ] || [ "$owners" = "$(pwd -P)" ] || fail 'Another checkout owns relaymill-local.'
case "$mode" in
  --stop) compose down; exit ;;
  --status) compose ps; exit ;;
esac
start=$(date +%s)
engine=$(docker version --format '{{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}') || fail 'Cannot read the Docker engine version.'
compose_version=$(docker compose version --short) || fail 'Install the Docker Compose plugin.'
command -v openssl >/dev/null || fail 'Install OpenSSL for local key generation.'
command -v curl >/dev/null || fail 'Install curl for the local HTTPS check.'
compose config --quiet || fail 'Compose configuration validation failed.'
if [ "$mode" = --check ]; then
  [ ! -e "$root/.installing" ] || fail 'Another local install is in progress.'
  printf 'Docker %s, Compose %s. Local engine and Compose configuration checked.\n' "$engine" "$compose_version"
  if [ -e "$root" ]; then
    printf 'Preview directory already exists. Use a fresh checkout for test/local-preview.sh.\n'
  fi
  printf 'Build, registry access, port %s, data and HTTPS have not been tested.\n' "$port"
  exit 0
fi
mkdir -p "$root/data"
mkdir "$root/.installing" || fail 'Another local install is in progress.'
trap 'rmdir "$root/.installing"' EXIT
trap 'exit 1' HUP INT TERM
if [ ! -f "$keys" ]; then
  [ -z "$(ls -A "$root/data")" ] || fail 'Existing data has no key file. Restore the original instance keys.'
  for n in 1 2 3 4; do openssl rand -hex 32; done > "$keys.tmp"
  mv "$keys.tmp" "$keys"
fi
chmod 600 "$keys"
fingerprint=$(openssl dgst -sha256 -r "$keys" | cut -d' ' -f1)
if [ -f "$stamp" ]; then
  [ "$(cat "$stamp")" = "$fingerprint" ] || fail 'Key mismatch. Restore the original instance keys.'
else
  [ -z "$(ls -A "$root/data")" ] || fail 'Missing instance fingerprint. Check the backup before continuing.'
  printf '%s\n' "$fingerprint" > "$stamp"
fi
compose build web
compose pull --policy missing proxy
compose down
compose run --rm --no-deps web bin/rails db:prepare
compose up -d --no-build web worker proxy
attempt=0
until compose cp proxy:/data/caddy/pki/authorities/local/root.crt "$root/root.crt" >/dev/null 2>&1 &&
  curl --silent --noproxy '*' --cacert "$root/root.crt" --max-time 3 --resolve "localhost:$port:127.0.0.1" "https://localhost:$port/up" -o /dev/null -w '%{http_code}' | grep -qx 200; do
  attempt=$((attempt+1))
  [ "$attempt" -lt 60 ] || fail 'Local HTTPS health check failed. Inspect ./install.sh --status.'
  sleep 1
done
elapsed=$(($(date +%s)-start))
compose exec -T web bin/rails runner '
  unless InstanceBootstrap.exists?(id: 1, token_digest: nil)
    File.open("tmp/bootstrap", "w", 0600) { |f| f.write(InstanceBootstrap.issue!) }
  end'
if compose exec -T web test -s tmp/bootstrap; then
  compose exec -T web cat tmp/bootstrap > "$root/bootstrap.new"
  mv "$root/bootstrap.new" "$root/bootstrap"
  compose exec -T web unlink tmp/bootstrap
  printf 'Use the private file %s/bootstrap at /bootstrap/new within 15 minutes.\n' "$root"
elif [ -f "$root/bootstrap" ]; then
  unlink "$root/bootstrap"
fi
printf 'Local /up returned 200 after %s s. Open https://localhost:%s with the local CA in %s/root.crt.\n' "$elapsed" "$port" "$root"
printf 'Keep a protected offline copy of instance.keys separate from the data. Stop with ./install.sh --stop.\n'
