#!/bin/sh
# Run the installer against a disposable checkout and a strictly read-only Docker double.
set -eu
# Some POSIX shells retain assignments made before a function call.
# Isolate each case that overrides the environment.
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp install.sh "$work/"
touch "$work/Dockerfile"
cat > "$work/docker" <<'DOCKER'
#!/bin/sh
case "$1" in
  context) echo "${TEST_ENDPOINT:-unix:///var/run/docker.sock}" ;;
  ps)
    [ "${TEST_QUERY:-ok}" = ok ] || exit 1
    case "$*" in
      *'label=com.docker.compose.service=proxy'*) printf '%s\n' "${TEST_PROXY:-}"; exit ;;
    esac
    printf '%s\n' "${TEST_OWNER:-}"
    ;;
  port)
    [ "$2" = "abc123def456" ] && [ "$3" = "8443/tcp" ] && [ -n "${TEST_BINDING:-}" ] || exit 1
    printf '%s\n' "$TEST_BINDING" ;;
  version) echo '29.9.2 linux/amd64' ;;
  image)
    [ "$2" = inspect ] || { touch unexpected; exit 1; }
    [ "${TEST_IMAGE:-ok}" != missing ] || exit 1
    printf '%s %s\n' "${TEST_ID:-$5}" "${TEST_PLATFORM:-linux/amd64}"
    ;;
  compose)
    case "$*" in
      'compose version --short') echo '2.40.3' ;;
      'compose --project-name relaymill-local --file compose.yaml config --quiet') exit "${TEST_CONFIG:-0}" ;;
      *) touch unexpected; exit 1 ;;
    esac ;;
  *) touch unexpected; exit 1 ;;
esac
DOCKER
chmod +x "$work/docker"
export PATH="$work:$PATH"
unset DOCKER_CONTEXT DOCKER_HOST TEST_ENDPOINT TEST_OWNER TEST_QUERY TEST_CONFIG RELAYMILL_LOCAL_PORT
unset TEST_IMAGE TEST_ID TEST_PLATFORM
unset TEST_PROXY TEST_BINDING
cd "$work"
refuses() {
  expected=$1
  shift
  if ./install.sh "$@" >result 2>&1; then
    echo "Expected refusal for $*" >&2
    exit 1
  fi
  grep -Fq "$expected" result || { cat result >&2; exit 1; }
}
# Use a kernel-selected port, with no listener or traffic to another service.
if [ "$(uname -s)" = Linux ] && command -v python3 >/dev/null; then
  python3 -I -B -S - <<'PORT'
import os, socket, subprocess

def check(mode, **options):
    env = dict(os.environ, RELAYMILL_LOCAL_PORT=str(port), **options)
    return subprocess.run(["./install.sh", mode], env=env, text=True, capture_output=True)

with socket.socket() as occupied:
    occupied.bind(("127.0.0.1", 0))
    port = occupied.getsockname()[1]
    for mode in ("--check", "--local"):
        result = check(mode)
        assert result.returncode and f"127.0.0.1:{port} is in use" in result.stderr, mode
        assert "RELAYMILL_LOCAL_PORT" in result.stderr
        assert not os.path.exists("storage") and not os.path.exists("unexpected")
    active = check("--check", TEST_PROXY="abc123def456", TEST_BINDING=f"127.0.0.1:{port}")
    assert active.returncode == 0
for _ in range(2):
    result = check("--check")
    assert result.returncode == 0 and "Loopback bind checked" in result.stdout
assert not os.path.exists("storage")
print("PASS occupied port, same proxy, two checks after release and no storage changes")
PORT
  # Distinguish a denied bind from an unavailable optional interpreter.
  printf '%s\n' '#!/bin/sh' 'exit 81' >python3
  chmod +x python3
  refuses 'Check local socket permissions' --local
  [ ! -e storage ]
  printf '%s\n' '#!/bin/sh' 'exit 1' >python3
  ./install.sh --check >result
  grep -q 'Check loopback port availability manually' result
  unlink python3
fi

# Exercise the portable fallback for fixed ports regardless of local use.
printf '%s\n' '#!/bin/sh' 'echo Portable' >uname
chmod +x uname
./install.sh --check >result
grep -q 'Check loopback port availability manually' result
grep -q 'configuration checked' result
grep -q 'Dispatch paused on web and worker' result
grep -q 'port 8443,' result
for port in 1024 18443 65535; do
  RELAYMILL_LOCAL_PORT=$port ./install.sh --check >result
  grep -q "port $port," result
done
for port in '' 0 443 08443 65536 10000000000000 '8443:9443' '8443-8444' '8443 '; do
  ( RELAYMILL_LOCAL_PORT=$port refuses 'RELAYMILL_LOCAL_PORT' --local )
done
TEST_OWNER=$(pwd -P) ./install.sh --check >/dev/null
ln -s . alias
mkdir another
TEST_OWNER="$PWD/alias" ./install.sh --check >/dev/null
TEST_OWNER="$PWD" ./alias/install.sh --check >/dev/null
( TEST_OWNER="$PWD/another" refuses 'Another checkout' --check )
( TEST_OWNER=alias refuses 'Another checkout' --check )
( TEST_OWNER="$(printf '%s\n%s' "$PWD" "$PWD/another")" refuses 'Another checkout' --check )
refuses 'Usage:' --check --local
( DOCKER_HOST=tcp://example.invalid refuses 'local Docker engine' --check )
( DOCKER_CONTEXT=other DOCKER_HOST=unix:///var/run/docker.sock TEST_ENDPOINT=ssh://example.invalid refuses 'local Docker engine' --check )
( TEST_OWNER=/another/checkout refuses 'Another checkout' --check )
( TEST_CONFIG=1 refuses 'configuration validation failed' --check )
(
  export TEST_OWNER="$PWD" TEST_PROXY=abc123def456 TEST_BINDING=127.0.0.1:18443
  RELAYMILL_LOCAL_PORT=18443 ./install.sh --check >/dev/null
  for mode in --check --local; do
    refuses 'RELAYMILL_LOCAL_PORT=18443' "$mode"
    ( RELAYMILL_LOCAL_PORT=28443 refuses 'RELAYMILL_LOCAL_PORT=18443' "$mode" )
    ( TEST_BINDING='' refuses 'Cannot verify' "$mode" )
    ( TEST_BINDING='0.0.0.0:8443' refuses 'Cannot verify' "$mode" )
    ( TEST_BINDING="$(printf '127.0.0.1:8443\n127.0.0.1:8444')" refuses 'Cannot verify' "$mode" )
    ( TEST_PROXY="$(printf 'abc123def456\nabc123def457')" refuses 'Cannot verify' "$mode" )
  done
  test ! -e storage && test ! -e unexpected
)
for mode in --check --local --stop --status; do
  ( TEST_QUERY=error refuses 'Cannot check which checkout' "$mode" )
done
[ ! -e storage ] && [ ! -e unexpected ] || exit 1
mkdir -p deploy/local
web=$(printf 'sha256:%064d' 1)
proxy=$(printf 'sha256:%064d' 2)
printf '%s\n' "$web" > deploy/local/images
refuses 'Invalid local image list' --local
printf '%s\n' "$web" caddy:2-alpine > deploy/local/images
refuses 'full sha256 IDs' --local
printf '%s\n' "$web" "$web" > deploy/local/images
refuses 'must differ' --local
printf '%s\n' "$web" "$proxy" > deploy/local/images
./install.sh --check >result
grep -q 'Dispatch paused' result
( TEST_IMAGE=missing refuses 'Load both preview images' --local )
( TEST_PLATFORM=linux/arm64 refuses 'architecture mismatch' --local )
( TEST_ID="$proxy" refuses 'ID or architecture mismatch' --local )
[ ! -e storage ] && [ ! -e unexpected ] || exit 1
mv deploy/local/images images
mv Dockerfile Dockerfile.old
refuses 'Missing local image list' --local
mv Dockerfile.old Dockerfile
mkdir -p storage/local-preview/.installing
refuses 'Another local install' --check
[ -d storage/local-preview/.installing ] && [ ! -e unexpected ] || exit 1
echo 'PASS preview checks, context selection, ownership failures and no mutations'

# Simulate interruption after the first store appears, then a failed start
# after all stores are ready. Neither test starts a service.
rmdir storage/local-preview/.installing
mv images deploy/local/images
mv docker inspect-only
cat > docker <<'DOCKER'
#!/bin/sh
root=storage/local-preview
case "$*" in
  'ps -a --filter label=com.docker.compose.project=relaymill-local '*)
    if [ -f changed ]; then
      case "$PHASE" in
        query-failed) exit 1 ;;
        same-directory) echo "$PWD/alias" ;;
        *) echo "$PWD/another" ;;
      esac
    else
      exec ./inspect-only "$@"
    fi ;;
  'run --rm --pull=never --network=none --read-only --cap-drop=ALL --entrypoint=test --mount '*)
    case "$*" in
      *'type=bind,'*'/storage/local-preview/.mount-'*'target=/tmp/relaymill-mount,readonly '*)
        set -- "$root"/.mount-*
        test "$#" -eq 1 && test -f "$1" && test ! -s "$1" || exit 1
        if [ "$PHASE" = after-mount ]; then touch changed; fi
        case "$PHASE" in
          invisible) echo 'ENOSPC' ; echo 'private-diagnostic: mounts denied' >&2; exit 1 ;;
          storage) echo 'private-output'; echo "private-diagnostic: $TEST_FAILURE" >&2; exit 125 ;;
        esac ;;
      *) touch unexpected; exit 1 ;;
    esac ;;
  'compose --project-name relaymill-local --file compose.yaml ps'|\
  'compose --project-name relaymill-local --file compose.yaml down')
    if [ "${PHASE:-}" = maintenance ]; then
      test "$RELAYMILL_LOCAL_PORT" = 8443 && test -z "$RELAYMILL_LOCAL_WEB_IMAGE" &&
        test -z "$RELAYMILL_LOCAL_PROXY_IMAGE" || { touch unexpected; exit 1; }
    fi
    echo "$6" >>actions ;;
  *' web bin/rails db:prepare')
    echo prepare >>actions
    if [ "$PHASE" = after-prepare ]; then touch changed; fi
    for role in primary queue cache cable; do
      printf 'synthetic\n' >"$root/data/production_${role}.sqlite3"
      [ "$PHASE" != interrupted ] || { echo interrupted >&2; exit 1; }
    done ;;
  *' web bundle exec ruby lib/relay_mill/preview_stores.rb')
    echo verify >>actions
    case "$PHASE" in
      after-verify|same-directory|query-failed) touch changed ;;
    esac
    [ "$PHASE" != damaged ] ;;
  *' up -d '*)
    [ ! -e "$root/.preparing" ] || exit 1
    echo up >>actions
    echo startup-failure >&2
    exit 1 ;;
  *) exec ./inspect-only "$@" ;;
esac
DOCKER
chmod +x docker
root=storage/local-preview
storage_refusals() {
  for reason in 'No space left on device' 'disk quota exceeded' ENOSPC EDQUOT; do
    ( PHASE=storage TEST_FAILURE="$reason" refuses 'Insufficient disk space or quota' --local )
    grep -Fq 'Keep existing keys, data and backups' result
    if grep -Eq 'private-output|private-diagnostic|file sharing' result; then exit 1; fi
    test ! -s actions && test ! -e "$root/.installing" || exit 1
    test -z "$(find "$root" -name '.mount-*')"
  done
}
storage_refusals
( PHASE=invisible refuses 'Docker access to this preview directory' --local )
test ! -e "$root/instance.keys"
test ! -e "$root/.preparing"
test ! -e "$root/data"
test ! -e "$root/.installing"
test -z "$(find "$root" -name '.mount-*')"
test ! -e actions
mkdir "$root/.installing"
refuses 'Another local install' --local
rmdir "$root/.installing"
touch "$root/.installing"
refuses 'Cannot create the install lock' --local
unlink "$root/.installing"
cat > mktemp <<'MARKER'
#!/bin/sh
echo private-diagnostic >&2
exit 1
MARKER
chmod +x mktemp
refuses 'Cannot create a preview marker' --local
unlink mktemp
if grep -Fq 'private-diagnostic' result; then exit 1; fi
test ! -e actions && test ! -e "$root/.installing" && test ! -e "$root/instance.keys" || exit 1
( PHASE=after-mount refuses 'Another checkout' --local )
test ! -e actions && test ! -e "$root/.installing" && test ! -e "$root/instance.keys" || exit 1
test -z "$(find "$root" -name '.mount-*')"
unlink changed
( PHASE=interrupted refuses interrupted --local )
[ -f "$root/.preparing" ] && [ -s "$root/data/production_primary.sqlite3" ]
cp "$root/instance.keys" saved
( PHASE=retry refuses startup-failure --local )
[ ! -e "$root/.preparing" ] && cmp saved "$root/instance.keys"
test "$(tr '\n' ' ' <actions)" = 'down prepare down prepare verify up '
: >actions
storage_refusals
cmp saved "$root/instance.keys"
echo 'PASS storage and quota failures stopped before first setup or service changes without printing daemon output'
( PHASE=invisible refuses 'Docker access to this preview directory' --local )
test ! -s actions
test ! -e "$root/.installing"
test -z "$(find "$root" -name '.mount-*')"
cmp saved "$root/instance.keys"
echo 'PASS an unavailable directory stopped before key creation or changing a running preview'
( PHASE=damaged refuses 'Preview store check failed' --local )
test "$(cat actions)" = verify
: >actions
(
  export TEST_OWNER="$PWD" TEST_PROXY=abc123def456 TEST_BINDING=127.0.0.1:18443
  refuses 'RELAYMILL_LOCAL_PORT=18443' --local
  test ! -s actions
  cmp saved "$root/instance.keys"
  ./install.sh --stop
  test "$(cat actions)" = down
)
: >actions
echo 'PASS a running preview kept its selected port and keys. An explicit stop still worked.'
# A second directory can start the same project while a probe or store check runs.
(
  export TEST_OWNER="$PWD" TEST_PROXY=abc123def456 TEST_BINDING=127.0.0.1:8443
  for phase in after-verify query-failed; do
    expected='Another checkout'
    if [ "$phase" = query-failed ]; then expected='Cannot check which checkout'; fi
    ( PHASE=$phase refuses "$expected" --local )
    test "$(cat actions)" = verify
    cmp saved "$root/instance.keys"
    test ! -e "$root/.installing"
    unlink changed
    : >actions
  done
)
( PHASE=after-prepare refuses 'Another checkout' --local )
test "$(tr '\n' ' ' <actions)" = 'verify down prepare '
unlink changed
: >actions
( PHASE=same-directory refuses startup-failure --local )
test "$(tr '\n' ' ' <actions)" = 'verify down prepare verify up '
cmp saved "$root/instance.keys"
test ! -e "$root/.installing"
unlink changed
: >actions
echo 'PASS changed project ownership after mount, verification or preparation, failed lookups and a same-directory alias'
# Inspect and stop the running project even when the next start needs repair.
(
  export PHASE=maintenance TEST_OWNER="$PWD/alias" RELAYMILL_LOCAL_PORT=''
  export RELAYMILL_LOCAL_WEB_IMAGE='invalid name' RELAYMILL_LOCAL_PROXY_IMAGE='invalid name'
  mv Dockerfile Dockerfile.saved
  mv deploy/local/images images.saved
  for state in missing broken; do
    if [ "$state" = broken ]; then printf '%s\n' invalid >deploy/local/images; fi
    for mode in --status --stop; do
      ( TEST_OWNER="$PWD/another" refuses 'Another checkout' "$mode" )
      ( TEST_QUERY=error refuses 'Cannot check which checkout' "$mode" )
      ( DOCKER_HOST=tcp://example.invalid refuses 'local Docker engine' "$mode" )
      ./install.sh "$mode"
    done
    test "$(tr '\n' ' ' <actions)" = 'ps down '
    : >actions
    for mode in --check --local; do
      refuses 'RELAYMILL_LOCAL_PORT' "$mode"
      if [ "$state" = broken ]; then
        ( RELAYMILL_LOCAL_PORT=8443 refuses 'Invalid local image list' "$mode" )
      else
        ( RELAYMILL_LOCAL_PORT=8443 refuses 'Missing local image list' "$mode" )
      fi
    done
    cmp saved "$root/instance.keys"
    test ! -e "$root/.installing"
    test ! -s actions
  done
  mv images.saved deploy/local/images
  mv Dockerfile.saved Dockerfile
)
echo 'PASS status and stop with missing or invalid startup inputs, original owner and local engine still required'
mv "$root/data" retained
refuses 'Missing instance fingerprint' --check
refuses 'Missing instance fingerprint' --local
test ! -e "$root/data"
mv retained "$root/data"
for role in primary queue cache cable; do
  path="$root/data/production_${role}.sqlite3"
  mv "$path" original
  refuses "Cannot verify the $role" --check
  refuses "Cannot verify the $role" --local
  test ! -e "$path"
  : >"$path"
  refuses "Cannot verify the $role" --local
  test ! -s "$path"
  mv original "$path"
done
./install.sh --check >/dev/null
cmp saved "$root/instance.keys"
[ ! -s actions ] && [ ! -e unexpected ] || exit 1
echo 'PASS interrupted first prepare reused keys, missing or unreadable stores held before down and preparation'
