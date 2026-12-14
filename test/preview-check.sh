#!/bin/sh
# Run the installer against a disposable checkout and a strictly read-only Docker double.
set -eu
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp install.sh "$work/"
cat > "$work/docker" <<'DOCKER'
#!/bin/sh
case "$1" in
  context) echo "${TEST_ENDPOINT:-unix:///var/run/docker.sock}" ;;
  ps)
    [ "${TEST_QUERY:-ok}" = ok ] || exit 1
    printf '%s\n' "${TEST_OWNER:-}"
    ;;
  version) echo '29.9.2 linux/amd64' ;;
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
unset DOCKER_CONTEXT DOCKER_HOST TEST_ENDPOINT TEST_OWNER TEST_QUERY TEST_CONFIG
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
TEST_OWNER=$(pwd -P) ./install.sh --check >/dev/null
refuses 'Usage:' --check --local
DOCKER_HOST=tcp://example.invalid refuses 'local Docker engine' --check
DOCKER_CONTEXT=other DOCKER_HOST=unix:///var/run/docker.sock TEST_ENDPOINT=ssh://example.invalid refuses 'local Docker engine' --check
TEST_OWNER=/another/checkout refuses 'Another checkout' --check
TEST_CONFIG=1 refuses 'configuration validation failed' --check
for mode in --check --local --stop --status; do
  TEST_QUERY=error refuses 'Cannot check which checkout' "$mode"
done
[ ! -e storage ] && [ ! -e unexpected ] || exit 1
mkdir -p storage/local-preview/.installing
refuses 'Another local install' --check
[ -d storage/local-preview/.installing ] && [ ! -e unexpected ] || exit 1
echo 'PASS preview checks, context selection, ownership failures and no mutations'
