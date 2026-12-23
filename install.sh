#!/bin/sh
# Local trial only. No host trust changes or public listeners.
set -eu
umask 077
cd -P "$(dirname "$0")"
export LOCAL_UID="$(id -u)" LOCAL_GID="$(id -g)"
root=storage/local-preview
keys=$root/instance.keys
stamp=$root/data/.instance
preparing=$root/.preparing
compose() { docker compose --project-name relaymill-local --file compose.yaml "$@"; }
fail() { printf '%s\n' "$1" >&2; exit 1; }
# The install lock covers only this directory. Another checkout can use
# the same Compose project during a slow build, mount or database check.
check_project_owner() {
  owners=$(docker ps -a --filter label=com.docker.compose.project=relaymill-local --format '{{.Label "com.docker.compose.project.working_dir"}}') ||
    fail 'Cannot check which checkout owns relaymill-local. Check local Docker access.'
  owners=$(printf '%s\n' "$owners" | sort -u)
  # A previous Compose run may have recorded an alias, such as /var on
  # macOS. Confirm that its absolute path resolves to this same directory.
  case "$owners" in
    '') ;;
    /*) [ "$owners" -ef . ] || fail 'Another checkout owns relaymill-local.' ;;
    *) fail 'Another checkout owns relaymill-local.' ;;
  esac
}
check_available_port() {
  # Optional on Linux. Bind briefly without listening, connecting or
  # reserving the port. Compose still checks the final publication.
  if [ "$(uname -s)" = Linux ] && command -v python3 >/dev/null; then
    if python3 -I -B -S - "$port" 2>/dev/null <<'PORT'
import errno, socket, sys

try:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as probe:
        probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
        probe.bind(("127.0.0.1", int(sys.argv[1])))
except OSError as error:
    sys.exit(80 if error.errno == errno.EADDRINUSE else 81)
PORT
    then
      [ "$mode" = --check ] || return 0
      printf 'Loopback bind checked on 127.0.0.1:%s. The port is not reserved.\n' "$port"
      return
    else
      case "$?" in
        80) fail "127.0.0.1:$port is in use. Check the existing preview or choose a free RELAYMILL_LOCAL_PORT." ;;
        81) fail "Cannot bind 127.0.0.1:$port. Check local socket permissions and RELAYMILL_LOCAL_PORT." ;;
      esac
    fi
  fi
  printf 'Check loopback port availability manually before starting on 127.0.0.1:%s.\n' "$port"
}
check_running_port() {
  # Compose config describes the requested port. Ask the running proxy
  # separately so a new shell cannot silently move a live installation.
  problem='Cannot verify the running preview port. Check ./install.sh --status before retrying.'
  proxy=$(docker ps --filter label=com.docker.compose.project=relaymill-local \
    --filter label=com.docker.compose.service=proxy --format '{{.ID}}') || fail "$problem"
  case "$proxy" in
    '') check_available_port; return ;;
    *[!0-9a-f]*) fail "$problem" ;;
  esac
  binding=$(docker port "$proxy" 8443/tcp) || fail "$problem"
  case "$binding" in 127.0.0.1:*) active_port=${binding#127.0.0.1:} ;; *) fail "$problem" ;; esac
  case "$active_port" in ''|0*|*[!0-9]*|??????*) fail "$problem" ;; esac
  [ "$active_port" -ge 1024 ] && [ "$active_port" -le 65535 ] || fail "$problem"
  [ "$active_port" = "$port" ] ||
    fail "Preview is running on port $active_port. Run export RELAYMILL_LOCAL_PORT=$active_port and retry. To change ports, first run ./install.sh --stop."
}
check_store_files() {
  for role in primary queue cache cable; do
    file="$root/data/production_${role}.sqlite3"
    [ -f "$file" ] && [ -s "$file" ] && [ ! -L "$file" ] ||
      fail "Cannot verify the $role preview store. Check the original data and backup before retrying."
  done
}
check_existing_state() {
  if [ ! -f "$keys" ]; then
    if [ -e "$root/data" ]; then
      entries=$(ls -A "$root/data") || fail 'Cannot read the original preview data.'
      [ -z "$entries" ] || fail 'Existing data has no key file. Restore the original instance keys.'
    fi
    [ ! -e "$root/root.crt" ] && [ ! -e "$root/bootstrap" ] ||
      fail 'Existing preview has no key file. Restore the original instance keys and data.'
    return
  fi
  fingerprint=$(openssl dgst -sha256 -r < "$keys")
  fingerprint=${fingerprint%% *}
  if [ -f "$stamp" ]; then
    [ "$(cat "$stamp")" = "$fingerprint" ] || fail 'Key mismatch. Restore the original instance keys.'
  else
    [ -f "$preparing" ] && [ -d "$root/data" ] && [ -z "$(ls -A "$root/data")" ] ||
      fail 'Missing instance fingerprint. Check the backup before continuing.'
  fi
  [ -f "$preparing" ] || check_store_files
}
verify_stores() {
  compose run --rm --no-deps --pull never -T web bundle exec ruby lib/relay_mill/preview_stores.rb ||
    fail 'Preview store check failed. Keep the original instance and keys.'
}
check_local_project() {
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
  check_project_owner
}
usage() { fail 'Usage: ./install.sh [--check|--local|--status|--stop]'; }
[ "$#" -le 1 ] || usage
mode=--local
if [ "$#" -eq 1 ]; then mode=$1; fi
case "$mode" in --check|--local|--status|--stop) ;; *) usage ;; esac
case "$mode" in
  --status|--stop)
    # Compose still parses the file for ps and down. Use its image
    # defaults and a valid port without requiring inputs for a new start.
    export RELAYMILL_LOCAL_PORT=8443 RELAYMILL_LOCAL_WEB_IMAGE= RELAYMILL_LOCAL_PROXY_IMAGE=
    check_local_project
    if [ "$mode" = --status ]; then compose ps; else compose down; fi
    exit ;;
esac
# Keep the published address fixed in Compose. Explicitly export the default
# so a project's .env cannot change the port behind the health check.
export RELAYMILL_LOCAL_PORT="${RELAYMILL_LOCAL_PORT-8443}"
port=$RELAYMILL_LOCAL_PORT
case "$port" in
  ''|0*|*[!0-9]*|??????*) fail 'RELAYMILL_LOCAL_PORT must be a decimal port from 1024 to 65535.' ;;
esac
[ "$port" -ge 1024 ] && [ "$port" -le 65535 ] || fail 'RELAYMILL_LOCAL_PORT must be a decimal port from 1024 to 65535.'
prebuilt=false
if [ -f deploy/local/images ]; then
  prebuilt=true
  {
    read -r RELAYMILL_LOCAL_WEB_IMAGE && read -r RELAYMILL_LOCAL_PROXY_IMAGE &&
      ! read -r extra || fail 'Invalid local image list.'
  } < deploy/local/images
  export RELAYMILL_LOCAL_WEB_IMAGE RELAYMILL_LOCAL_PROXY_IMAGE
  for image in "$RELAYMILL_LOCAL_WEB_IMAGE" "$RELAYMILL_LOCAL_PROXY_IMAGE"; do
    [ "${#image}" -eq 71 ] && printf '%s\n' "$image" | grep -Eq '^sha256:[a-f0-9]{64}$' ||
      fail 'Provide both local images as full sha256 IDs.'
  done
  [ "$RELAYMILL_LOCAL_WEB_IMAGE" != "$RELAYMILL_LOCAL_PROXY_IMAGE" ] || fail 'Web and proxy image IDs must differ.'
else
  [ -f Dockerfile ] || fail 'Missing local image list or Dockerfile.'
  # A Compose .env file cannot choose the installer mode.
  export RELAYMILL_LOCAL_WEB_IMAGE=relaymill-rehearsal:local RELAYMILL_LOCAL_PROXY_IMAGE=caddy:2-alpine
fi
check_local_project
check_running_port
start=$(date +%s)
engine=$(docker version --format '{{.Server.Version}} {{.Server.Os}}/{{.Server.Arch}}') || fail 'Cannot read the Docker engine version.'
compose_version=$(docker compose version --short) || fail 'Install the Docker Compose plugin.'
command -v openssl >/dev/null || fail 'Install OpenSSL for local key generation.'
command -v curl >/dev/null || fail 'Install curl for the local HTTPS check.'
if [ "$prebuilt" = true ]; then
  for image in "$RELAYMILL_LOCAL_WEB_IMAGE" "$RELAYMILL_LOCAL_PROXY_IMAGE"; do
    actual=$(docker image inspect --format '{{.Id}} {{.Os}}/{{.Architecture}}' "$image") ||
      fail 'Load both preview images into this local Docker engine first.'
    [ "$actual" = "$image ${engine##* }" ] || fail 'Local image ID or architecture mismatch.'
  done
  printf 'Both local image IDs and platforms verified. Build and pull skipped.\n'
fi
compose config --quiet || fail 'Compose configuration validation failed.'
printf 'Local preview configuration: Dispatch paused on web and worker.\n'
if [ "$mode" = --check ]; then
  [ ! -e "$root/.installing" ] || fail 'Another local install is in progress.'
  check_existing_state
  printf 'Docker %s, Compose %s. Local engine and Compose configuration checked.\n' "$engine" "$compose_version"
  if [ -e "$root" ]; then
    printf 'Preview directory already exists. Use a fresh checkout for test/local-preview.sh.\n'
  fi
  printf 'Build, registry access, Docker publication on port %s, data and HTTPS have not been tested.\n' "$port"
  exit 0
fi
mkdir -p "$root" 2>/dev/null || fail 'Cannot create the preview directory. Check permissions, disk space and quota.'
if ! mkdir "$root/.installing" 2>/dev/null; then
  [ ! -d "$root/.installing" ] || fail 'Another local install is in progress.'
  fail 'Cannot create the install lock. Check permissions, disk space and quota.'
fi
probe=
trap 'if [ -n "$probe" ]; then unlink "$probe"; fi; rmdir "$root/.installing"' EXIT
trap 'exit 1' HUP INT TERM
check_existing_state
if [ "$prebuilt" = false ]; then
  compose build web
  compose pull --policy missing proxy
fi
# The local engine can lose sight of a reused host path. Check one fresh
# empty file before generating keys or stopping a working instance.
# Use the persistent parent of instance.keys. The lock directory itself
# is removed and recreated each time and can have a stale Docker mapping.
probe=$(mktemp "$root/.mount-XXXXXXXX" 2>/dev/null) ||
  fail 'Cannot create a preview marker. Check permissions, disk space and quota. Keep existing keys and data.'
source_path=$(printf '%s' "$PWD/$probe" | sed 's/"/""/g')
# Read only the diagnostic stream. Never echo paths or daemon output.
if ! mount_error=$(docker run --rm --pull=never --network=none --read-only --cap-drop=ALL --entrypoint=test \
  --mount "type=bind,\"source=$source_path\",target=/tmp/relaymill-mount,readonly" \
  "$RELAYMILL_LOCAL_WEB_IMAGE" -f /tmp/relaymill-mount 2>&1 >/dev/null); then
  if printf '%s\n' "$mount_error" | LC_ALL=C grep -Eiq 'no space left on device|disk quota exceeded|(^|[^[:alnum:]_])(ENOSPC|EDQUOT)([^[:alnum:]_]|$)'; then
    fail 'Insufficient disk space or quota. Check free space and inodes on the host and Docker storage. Keep existing keys, data and backups.'
  fi
  fail 'Cannot verify Docker access to this preview directory. Check the local engine and file sharing. Keep existing keys and volumes.'
fi
unset mount_error
unlink "$probe"
probe=
check_project_owner
if [ ! -f "$keys" ]; then
  mkdir -p "$root/data"
  # Only a first installation can enter this state. Clear it before any
  # service can accept data, even if the subsequent startup is interrupted.
  : > "$preparing"
  for n in 1 2 3 4; do openssl rand -hex 32; done > "$keys.tmp"
  mv "$keys.tmp" "$keys"
  check_existing_state
fi
chmod 600 "$keys"
if [ ! -f "$stamp" ]; then
  printf '%s\n' "$fingerprint" > "$root/stamp.tmp"
  mv "$root/stamp.tmp" "$stamp"
fi
[ -f "$preparing" ] || verify_stores
check_running_port
check_project_owner
compose down
check_project_owner
compose run --rm --no-deps --pull never web bin/rails db:prepare
check_project_owner
verify_stores
check_project_owner
if [ -f "$preparing" ]; then unlink "$preparing"; fi
compose up -d --no-build --pull never web worker proxy
attempt=0
until compose cp proxy:/data/caddy/pki/authorities/local/root.crt "$root/root.crt" >/dev/null 2>&1 &&
  curl --silent --noproxy '*' --cacert "$root/root.crt" --max-time 3 --resolve "localhost:$port:127.0.0.1" "https://localhost:$port/up" -o /dev/null -w '%{http_code}' | grep -qx 200; do
  attempt=$((attempt+1))
  [ "$attempt" -lt 60 ] || fail 'Local HTTPS health check failed. Inspect ./install.sh --status.'
  sleep 1
done
elapsed=$(($(date +%s)-start))
check_project_owner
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
