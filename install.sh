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
case "${DOCKER_HOST:-$(docker context inspect --format '{{.Endpoints.docker.Host}}')}" in
  unix://*) ;;
  *) fail 'Select a local Docker engine for this trial.' ;;
esac
owners=$(docker ps -a --filter label=com.docker.compose.project=relaymill-local --format '{{.Label "com.docker.compose.project.working_dir"}}' | sort -u)
[ -z "$owners" ] || [ "$owners" = "$(pwd -P)" ] || fail 'Another checkout owns relaymill-local.'
case "${1:---local}" in
  --stop) compose down; exit ;;
  --status) compose ps; exit ;;
  --local) ;;
  *) fail 'Usage: ./install.sh [--local|--status|--stop]' ;;
esac
start=$(date +%s)
docker version >/dev/null
docker compose version >/dev/null
command -v openssl >/dev/null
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
  curl --silent --noproxy '*' --cacert "$root/root.crt" --max-time 3 --resolve localhost:8443:127.0.0.1 https://localhost:8443/up -o /dev/null -w '%{http_code}' | grep -qx 200; do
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
printf 'Local /up returned 200 after %s s. Open https://localhost:8443 with the local CA in %s/root.crt.\n' "$elapsed" "$root"
printf 'Keep a protected offline copy of instance.keys separate from the data. Stop with ./install.sh --stop.\n'
