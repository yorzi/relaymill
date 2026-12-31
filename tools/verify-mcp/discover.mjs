// Read only the disposable grant fixture's /mcp endpoint. Input stays in a pipe.
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { Client } from "@modelcontextprotocol/sdk/client/index.js"
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js"

async function discover() {
  const [origin, token] = JSON.parse(readFileSync(0, "utf8"))
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[1-9]\d{0,4}$/)
  const resource = new URL("/mcp", origin)
  const local = (input, options) => {
    const request = new Request(input, options)
    assert.equal(request.url, resource.href)
    request.headers.set("Authorization", "Bearer " + token)
    return fetch(request, { redirect: "error", signal: AbortSignal.timeout(20000) })
  }
  const client = new Client({ name: "Local grant check", version: "1" })
  const transport = new StreamableHTTPClientTransport(resource, { fetch: local })
  try {
    await client.connect(transport)
    assert.equal(transport.protocolVersion, "2025-11-25")
    return await client.listTools()
  } finally {
    await client.close()
  }
}

try {
  process.stdout.write(JSON.stringify(await discover()))
} catch {
  process.exitCode = 1
}
