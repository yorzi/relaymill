#!/bin/sh
# Test all host states with local command doubles. Never contact a Docker engine.
set -eu
# Some POSIX shells retain assignments made before a function call.
# Isolate each case that overrides the environment.
umask 077
cd "$(dirname "$0")/.."
probe="$PWD/bin/check-preview-host"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/trial parent" "$work/engine data"
cd "$work"
cat >docker <<'END'
#!/bin/sh
echo "$1" >> "$CALLS"
[ "${NO_DOCKER-}" != 1 ] || exit 1
case "$1" in
  context) echo "${ENDPOINT-unix:///example.sock}" ;;
  version) case "$3" in
    *Arch*) echo "${PLATFORM-linux/amd64}" ;;
    *) echo '29.9.2' ;;
  esac ;;
  compose) echo "2.40.3" ;;
  info)
    [ "$2" = --format ] && [ "$3" = '{{.Driver}} {{.DockerRootDir}}' ] || exit 1
    [ "${NO_INFO-}" != 1 ] || exit 1
    printf '%s %s\n' "${DRIVER-overlay2}" "${ENGINE_DIR-$PWD/engine data}"
    ;;
  ps) echo "${CONTAINERS-}" ;;
  volume) [ "${NO_VOLUMES-}" != 1 ] || exit 1; echo "${VOL-}" ;;
  network) echo "${NET-}" ;;
  *) exit 1 ;;
esac
END
cat >df <<'END'
#!/bin/sh
[ "$#" = 2 ] && [ "$1" = -Pk ] || exit 1
case "$2" in
  "$PWD/engine data")
    [ "${NO_ENGINE_DF-}" != 1 ] || exit 1
    free=${ENGINE_FREE-654321}
    ;;
  .|"$PWD/trial parent") free=${TRIAL_FREE-123456} ;;
  *) exit 1 ;;
esac
echo 'Filesystem 1024-blocks Used Available Capacity Mounted on'
printf 'device 900000 200000 %s 23%% /mounted folder\n' "$free"
END
cat >ss <<'END'
#!/bin/sh
[ "$1" = -H ] && [ "$2" = -ltn ] || exit 1
[ "${NO_SS-}" != 1 ] || exit 1
echo "${LISTENER-}"
END
cat >uname <<'END'
#!/bin/sh
echo Linux
END
cat >sha256sum <<'END'
#!/bin/sh
exit 1
END
chmod 700 docker df ss uname sha256sum
export PATH="$PWD:$PATH" CALLS="$PWD/calls"
unset DOCKER_HOST DOCKER_CONTEXT
unset LISTENER NO_DOCKER NO_SS NO_VOLUMES VOL NET CONTAINERS ENDPOINT PLATFORM
unset DRIVER ENGINE_DIR ENGINE_FREE TRIAL_FREE NO_ENGINE_DF NO_INFO
expect_probe() {
  expected=$1; pattern=$2; shift 2
  : > "$CALLS"
  code=0
  sh -s -- "$@" < "$probe" >log 2>&1 || code=$?
  if grep -Fq "$PWD" log; then echo 'Unexpected private path in report'; exit 1; fi
  if [ "$code" != "$expected" ] || ! grep -Fq "$pattern" log; then cat log; exit 1; fi
  echo "PASS $pattern ($code)"
}
expect_probe 0 'No local TCP listener' 18443 "$PWD/trial parent"
grep -Fxq 'Trial filesystem available KiB: 123456' log
grep -Fxq 'Docker root filesystem available KiB: 654321' log
grep -Fxq 'Docker storage driver: overlay2' log
( DRIVER=vfs expect_probe 0 'VFS uses full copies' )
( TRIAL_FREE=0 expect_probe 1 'No free space for trial files' )
( ENGINE_FREE=0 expect_probe 1 'No free space at the Docker root' )
( ENGINE_FREE=-1 expect_probe 1 'No free space at the Docker root' )
( TRIAL_FREE=unknown expect_probe 2 'Cannot read trial filesystem' )
( ENGINE_FREE='10 100' expect_probe 2 'Cannot read Docker root filesystem' )
( NO_INFO=1 expect_probe 2 'Cannot read Docker storage settings' )
( NO_ENGINE_DF=1 expect_probe 2 'Cannot read Docker root filesystem' )
( ENGINE_DIR="$PWD/unmounted" expect_probe 2 'Docker root is not visible' )
( ENGINE_DIR=relative expect_probe 2 'Cannot interpret Docker storage settings' )
( DRIVER= expect_probe 2 'Cannot interpret Docker storage settings' )
expect_probe 2 'decimal' 018443
test ! -s "$CALLS"
expect_probe 2 'outside' 70000
expect_probe 2 'accessible' 18443 ./no-such-demo-directory
( DOCKER_HOST=tcp://example.invalid:12345 expect_probe 2 'Unix-socket' )
test ! -s "$CALLS"
( DOCKER_CONTEXT=example ENDPOINT=ssh://example.invalid expect_probe 2 'Unix-socket' )
test "$(cat "$CALLS")" = context
( DOCKER_HOST=tcp://example.invalid DOCKER_CONTEXT=local expect_probe 0 'No local TCP listener' )
( PLATFORM=linux/arm64 expect_probe 1 'matching build' )
( CONTAINERS=held expect_probe 1 'Existing relaymill-local' )
( VOL=relaymill-local_web_socket expect_probe 1 'Volume relaymill-local_web_socket' )
( VOL=relaymill-local_caddy_data expect_probe 1 'Volume relaymill-local_caddy_data' )
( VOL=unrelated-relaymill-local_test NET=unrelated-relaymill-local_test expect_probe 0 'No local TCP listener' )
( NET=relaymill-local_preview expect_probe 1 'Network relaymill-local_preview' )
( NET=relaymill-local_default expect_probe 1 'Network relaymill-local_default' )
( NO_VOLUMES=1 expect_probe 2 'Cannot check trial volumes' )
( LISTENER=active expect_probe 1 'already in use' )
( NO_SS=1 expect_probe 2 'Cannot check the selected TCP port' )
( NO_DOCKER=1 expect_probe 2 'Cannot determine the Docker endpoint' )
( DOCKER_HOST=unix:///example.sock NO_DOCKER=1 expect_probe 2 'Cannot access the Docker engine' )
expect_probe 2 'Unsupported trial platform' 18443 . unknown
( PLATFORM=linux/arm64 expect_probe 0 'No local TCP listener' 18443 . linux/arm64 )
expect_probe 1 'matching build' 18443 . linux/arm64
