#!/bin/sh
# Use only a trusted package produced by bin/package-preview.
set -eu
umask 077
[ "$#" -eq 2 ] || { echo 'Usage: test/packaged-preview.sh ARCHIVE SHA256' >&2; exit 1; }
actual=$(openssl dgst -sha256 -r < "$1")
[ "${actual%% *}" = "$2" ] || { echo 'Wrong preview archive checksum.' >&2; exit 1; }
core=$(cd "$(dirname "$0")/.." && pwd -P)
"$core/install.sh" --check
work=$(mktemp -d "${TMPDIR:-/tmp}/relaymill-core-preview.XXXXXXXX")
tar -xzf "$1" -C "$work"
cd "$work"
printf 'Disposable preview directory: %s\n' "$work"
test ! -e Dockerfile && test ! -e storage || exit 1
docker image load --input images.tar
mkdir test
cp "$core/test/local-preview.sh" "$core/test/local-preview.mjs" test/
ln -s "$core/node_modules" node_modules
test/local-preview.sh
