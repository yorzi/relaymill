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
    printf '%s\n' "${TEST_OWNER:-}"
    ;;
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
./install.sh --check >result
grep -q 'configuration checked' result
grep -q 'port 8443,' result
for port in 1024 18443 65535; do
  RELAYMILL_LOCAL_PORT=$port ./install.sh --check >result
  grep -q "port $port," result
done
for port in '' 0 443 08443 65536 10000000000000 '8443:9443' '8443-8444' '8443 '; do
  ( RELAYMILL_LOCAL_PORT=$port refuses 'RELAYMILL_LOCAL_PORT' --local )
done
TEST_OWNER=$(pwd -P) ./install.sh --check >/dev/null
refuses 'Usage:' --check --local
( DOCKER_HOST=tcp://example.invalid refuses 'local Docker engine' --check )
( DOCKER_CONTEXT=other DOCKER_HOST=unix:///var/run/docker.sock TEST_ENDPOINT=ssh://example.invalid refuses 'local Docker engine' --check )
( TEST_OWNER=/another/checkout refuses 'Another checkout' --check )
( TEST_CONFIG=1 refuses 'configuration validation failed' --check )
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
