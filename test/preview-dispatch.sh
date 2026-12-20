#!/bin/sh
# Resolve the real local Compose file without starting services or reading .env.
set -eu
cd "$(dirname "$0")/.."
export LOCAL_UID="$(id -u)" LOCAL_GID="$(id -g)"
unset RELAYMILL_LOCAL_PORT RELAYMILL_LOCAL_WEB_IMAGE RELAYMILL_LOCAL_PROXY_IMAGE
check_preview() {
  docker compose --env-file /dev/null --project-name relaymill-local --file compose.yaml config --format json |
    node --input-type=module -e '
      import assert from "node:assert/strict"
      import { readFileSync } from "node:fs"
      const {services, networks} = JSON.parse(readFileSync(0, "utf8"))
      for (const name of ["web", "worker"]) {
        const service = services[name]
        assert.equal(service.environment.RELAYMILL_PAUSE_DISPATCH, "1", name + " must keep dispatch paused")
        assert.deepEqual(Object.keys(service.networks), ["preview"])
        assert.equal(service.ports?.length ?? 0, 0)
      }
      assert.equal(networks.preview.internal, true)
      assert.equal(services.proxy.ports.length, 1)
      assert.equal(services.proxy.ports[0].host_ip, "127.0.0.1")
    '
}
unset RELAYMILL_PAUSE_DISPATCH
check_preview
for value in "" 0 1; do
  export RELAYMILL_PAUSE_DISPATCH="$value"
  check_preview
done
echo 'PASS local Compose keeps web and worker paused with unset, empty, zero or one in the shell'
