// Optional client for bin/test-mcp-host --node. The only peer is the
// disposable Rails host. Registration, callbacks and tokens stay in memory.
import assert from "node:assert/strict"
import { randomUUID } from "node:crypto"
import { Socket } from "node:net"
import { createInterface } from "node:readline"
import { Client } from "@modelcontextprotocol/sdk/client/index.js"
import { UnauthorizedError } from "@modelcontextprotocol/sdk/client/auth.js"
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js"

const pipe = new Socket({ fd: 3, readable: true, writable: true })
const lines = createInterface({ input: pipe, crlfDelay: Infinity })[Symbol.asyncIterator]()
const receive = async () => JSON.parse((await lines.next()).value)

async function exercise() {
  const [origin, callback, selected, other, operation] = await receive()
  assert.match(origin, /^http:\/\/127\.0\.0\.1:[1-9]\d{0,4}$/)
  assert.equal(new URL(origin).origin, origin)
  assert.equal(callback, "http://127.0.0.1:43210/return")
  assert.equal(operation, null)
  assert([selected, other].every(id => Number.isSafeInteger(id) && id > 0))
  assert.notEqual(selected, other)
  const resource = new URL("/mcp", origin)
  const state = randomUUID()
  let registration, verifier, tokens, authorization
  const provider = {
    redirectUrl: callback,
    clientMetadata: {
      client_name: "Local Node SDK", redirect_uris: [callback],
      grant_types: ["authorization_code"], response_types: ["code"],
      token_endpoint_auth_method: "none", scope: "mcp:read mcp:write"
    },
    state: () => state,
    clientInformation: () => registration,
    saveClientInformation(value) {
      assert(!registration && value.client_id && !value.client_secret)
      registration = value
    },
    codeVerifier: () => verifier,
    saveCodeVerifier(value) { verifier = value },
    tokens: () => tokens,
    saveTokens(value) {
      assert(!tokens && value.access_token && !value.refresh_token)
      assert.equal(value.expires_in, 900)
      tokens = value
    },
    redirectToAuthorization(url) {
      assert(!authorization && registration && verifier)
      assert.equal(url.origin, origin)
      assert.equal(url.pathname, "/oauth/authorize")
      const query = url.searchParams
      for (const [key, value] of Object.entries({
        state, redirect_uri: callback, client_id: registration.client_id, resource: resource.href,
        response_type: "code", code_challenge_method: "S256", scope: this.clientMetadata.scope
      })) assert.deepEqual(query.getAll(key), [value])
      authorization = url
    }
  }
  const local = (input, options) => {
    const url = new URL(input instanceof Request ? input.url : input)
    assert.equal(url.origin, origin)
    return fetch(input, { ...options, redirect: "error" })
  }
  const transport = () => new StreamableHTTPClientTransport(resource, { authProvider: provider, fetch: local })
  const client = () => new Client({ name: "Local Node SDK", version: "1" })
  const initial = client()
  const challenge = transport()
  try {
    await assert.rejects(initial.connect(challenge), UnauthorizedError)
    assert(authorization && !tokens)
    pipe.write(JSON.stringify(authorization.href) + "\n")
    const [code, returnedState] = await receive()
    assert(code && returnedState === state)
    await challenge.finishAuth(code)
    assert(tokens)
  } finally {
    await initial.close()
  }

  // Start two distinct transports, with only the first grant. Reconnect
  // after the draft call without allocating a new operation or suggestion.
  async function suggest() {
    const session = client()
    const http = transport()
    try {
      await session.connect(http)
      assert.equal(http.protocolVersion, "2025-11-25")
      const { tools } = await session.listTools()
      assert.deepEqual(tools.map(tool => tool.name).sort(), ["suggest_email_draft", "workspace_summary"])
      const call = (name, workspace_id, extra = {}) => session.callTool({ name, arguments: { workspace_id, ...extra } })
      const read = await call("workspace_summary", selected)
      assert(!read.isError)
      assert.deepEqual(JSON.parse(read.content[0].text), { contacts: 0, segments: 0, broadcasts: 0 })
      assert.equal((await call("workspace_summary", other)).isError, true)
      const draft = { request_id: "winter", topic: "studio", subject: "Winter workshop", body_markdown: "Synthetic copy" }
      assert.equal((await call("suggest_email_draft", other, draft)).isError, true)
      const result = await call("suggest_email_draft", selected, draft)
      assert(!result.isError)
      const { proposal_id } = JSON.parse(result.content[0].text)
      assert(Number.isSafeInteger(proposal_id) && proposal_id > 0)
      return proposal_id
    } finally {
      await session.close()
    }
  }
  const first = await suggest()
  assert.equal(await suggest(), first)
}

try {
  await exercise()
  pipe.end("ok\n", () => pipe.destroy())
} catch {
  // HTTP failures can include form fields. Do not print the error.
  pipe.destroy()
  process.exitCode = 1
}
