#!/bin/sh
# Use only an unused checkout. Leave the test data for inspection.
set -eu
cd "$(dirname "$0")/.."
root=storage/local-preview
./install.sh --check
existing=$(docker ps -aq --filter label=com.docker.compose.project=relaymill-local)
if [ -e "$root" ] || [ -n "$existing" ]; then
  echo 'A preview already exists. Use a fresh checkout and stop the existing project first.' >&2
  exit 1
fi
umask 077
# Check the refusal paths before creating the real fixture.
mkdir -p "$root/data"
printf 'synthetic\n' > "$root/data/.instance"
if ./install.sh --local > "$root/check" 2>&1 || ! grep -q 'Existing data has no key file' "$root/check"; then
  echo 'Missing key was not rejected.' >&2; exit 1
fi
openssl rand -hex 32 > "$root/instance.keys"
if ./install.sh --local > "$root/check" 2>&1 || ! grep -q 'Key mismatch' "$root/check"; then
  echo 'Wrong key was not rejected.' >&2; exit 1
fi
unlink "$root/check"
unlink "$root/instance.keys"
unlink "$root/data/.instance"
echo 'Missing and mismatched keys were rejected before startup.'
trap './install.sh --stop' EXIT
check_dispatch_pause() {
  for service in web worker; do
    docker compose --project-name relaymill-local --file compose.yaml exec -T "$service" \
      sh -c 'test "$RELAYMILL_PAUSE_DISPATCH" = 1'
  done
  echo 'Verified dispatch pause on web and worker.'
}
export LOCAL_UID="$(id -u)" LOCAL_GID="$(id -g)" RELAYMILL_LOCAL_PORT="${RELAYMILL_LOCAL_PORT-8443}"
./install.sh --local
check_dispatch_pause
node test/local-preview.mjs --initialize
key_digest=$(openssl dgst -sha256 "$root/instance.keys")
running=$(docker ps -q --filter label=com.docker.compose.project=relaymill-local | sort)
test "$(printf '%s\n' "$running" | wc -l)" -eq 3
active_port=${RELAYMILL_LOCAL_PORT-8443}
other_port=8443
if [ "$active_port" = 8443 ]; then other_port=18443; fi
verify_running_preview() {
  test "$running" = "$(docker ps -q --filter label=com.docker.compose.project=relaymill-local | sort)"
  test "$key_digest" = "$(openssl dgst -sha256 "$root/instance.keys")"
  curl -q --silent --noproxy '*' --cacert "$root/root.crt" --max-time 5 \
    --resolve "localhost:$active_port:127.0.0.1" "https://localhost:$active_port/up" -o /dev/null -w '%{http_code}' | grep -qx 200
}
for mode in --check --local; do
  if RELAYMILL_LOCAL_PORT=$other_port ./install.sh "$mode" > "$root/check" 2>&1 ||
    ! grep -Fq "RELAYMILL_LOCAL_PORT=$active_port " "$root/check"; then
    echo 'A change to the running port was not rejected.' >&2; exit 1
  fi
  verify_running_preview
done
unlink "$root/check"
echo 'PASS mismatched port rejected twice, original containers, keys and HTTPS 200 retained.'
# Simulate an unavailable bind only for the empty marker. All services,
# ownership checks and HTTPS requests still use the live disposable stack.
if grep -Fq /tmp/relaymill-mount ./install.sh; then
  mkdir "$root/test-bin"
  cat > "$root/test-bin/docker" <<'DOCKER'
#!/bin/sh
case "$*" in
  'run '*target=/tmp/relaymill-mount,readonly*)
    echo "private-diagnostic: $PROBE_FAILURE" >&2
    exit 1 ;;
  *) exec "$REAL_DOCKER" "$@" ;;
esac
DOCKER
  chmod +x "$root/test-bin/docker"
  real_docker=$(command -v docker)
  check_failed_probe() {
    if REAL_DOCKER="$real_docker" PROBE_FAILURE="$1" PATH="$PWD/$root/test-bin:$PATH" ./install.sh --local > "$root/check" 2>&1 ||
      ! grep -Fq "$2" "$root/check" || grep -Fq 'private-diagnostic' "$root/check"; then
      echo 'Unexpected directory failure diagnostic.' >&2; exit 1
    fi
    test ! -e "$root/.installing"
    test -z "$(find "$root" -name '.mount-*')"
    verify_running_preview
  }
  check_failed_probe 'mounts denied' 'Docker access to this preview directory'
  if grep -Fq 'Insufficient disk space or quota' ./install.sh; then
    check_failed_probe 'no space left on device' 'Insufficient disk space or quota'
    echo 'PASS simulated storage failure retained containers, keys and HTTPS 200.'
  fi
  unlink "$root/test-bin/docker"
  rmdir "$root/test-bin"
  unlink "$root/check"
  echo 'PASS simulated directory failure retained containers, keys and HTTPS 200.'
fi
./install.sh --local
./install.sh --stop
primary="$root/data/production_primary.sqlite3"
test -s "$primary" && test ! -e "$root/.preparing"
mv "$primary" "$root/saved-primary"
if ./install.sh --local > "$root/check" 2>&1 || ! grep -q 'Cannot verify the primary' "$root/check"; then
  echo 'Missing primary was not rejected.' >&2; exit 1
fi
test ! -e "$primary"
cp "$root/data/production_cache.sqlite3" "$primary"
if ./install.sh --local > "$root/check" 2>&1 || ! grep -q 'Cannot verify the primary' "$root/check"; then
  echo 'Cache in place of primary was not rejected.' >&2; exit 1
fi
test ! -e "$root/bootstrap"
mv "$root/saved-primary" "$primary"
unlink "$root/check"
echo 'Missing and substituted primary stores held before preparation. Original primary restored.'
./install.sh --local
test "$key_digest" = "$(openssl dgst -sha256 "$root/instance.keys")"
check_dispatch_pause
node test/local-preview.mjs --resume
published=$(docker compose --project-name relaymill-local --file compose.yaml port proxy 8443)
[ "$published" = "127.0.0.1:$RELAYMILL_LOCAL_PORT" ] || { echo 'Unexpected preview binding.' >&2; exit 1; }
if [ -f deploy/local/images ]; then
  for service in web worker proxy; do
    container=$(docker compose --project-name relaymill-local --file compose.yaml ps -q "$service")
    expected=$(sed -n '1p' deploy/local/images)
    if [ "$service" = proxy ]; then expected=$(sed -n '2p' deploy/local/images); fi
    [ "$(docker inspect --format '{{.Image}}' "$container")" = "$expected" ] || exit 1
  done
  echo 'Verified both loaded image IDs.'
fi
docker compose --project-name relaymill-local --file compose.yaml exec -T web bin/rails runner '
  raise unless Contact.sole.encrypted_attribute?(:email) && Contact.sole.email == "winter-reader@example.test"
  raise unless SolidQueue::Process.where(kind: "Worker").exists? && SolidQueue::Process.where(kind: "Scheduler").exists?
  raise if Delivery.exists?
  puts "Encrypted sample, worker, scheduler and zero deliveries verified"
'
