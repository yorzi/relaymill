import assert from "node:assert/strict"

export function launchOptions(origin, pins) {
  const options = { timeout: 10000 }
  assert.equal(typeof origin, "string")
  if (!pins.length) {
    assert.match(origin, /^http:\/\/127\.0\.0\.1:\d+$/)
    return options
  }
  // Only the temporary issuer's public key is exempt from Chromium's
  // default trust store. The separate SDK callback remains plain loopback.
  assert.equal(pins.length, 1)
  const match = /^https:\/\/localhost:([1-9][0-9]{3,4})$/.exec(origin)
  assert(match && Number(match[1]) >= 1024 && Number(match[1]) <= 65535)
  const [pin] = pins
  assert(typeof pin === "string" && /^[A-Za-z0-9+/]{43}=$/.test(pin))
  assert(Buffer.from(pin, "base64").toString("base64") === pin)
  options.args = [
    "--no-proxy-server",
    "--host-resolver-rules=MAP localhost 127.0.0.1",
    "--ignore-certificate-errors-spki-list=" + pin
  ]
  return options
}
