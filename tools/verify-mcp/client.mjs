// Only the disposable Rails host or its packaged loopback proxy may participate.
// Registration, callbacks and tokens stay in memory.
import assert from "node:assert/strict"
import { randomUUID } from "node:crypto"
import { once } from "node:events"
import { createServer } from "node:http"
import { Socket } from "node:net"
import { createInterface } from "node:readline"
import tls from "node:tls"
import { Client } from "@modelcontextprotocol/sdk/client/index.js"
import { UnauthorizedError } from "@modelcontextprotocol/sdk/client/auth.js"
import { StreamableHTTPClientTransport } from "@modelcontextprotocol/sdk/client/streamableHttp.js"
import { checkBroadcast } from "./broadcast.mjs"

const pipe = new Socket({ fd: 3, readable: true, writable: true })
const lines = createInterface({ input: pipe, crlfDelay: Infinity })[Symbol.asyncIterator]()
const receive = async () => JSON.parse((await lines.next()).value)

const listener = createServer({ requestTimeout: 5000, headersTimeout: 5000 })

async function browserCallback(origin) {
  listener.listen(0, "127.0.0.1")
  await once(listener, "listening")
  const receiver = new URL("http://127.0.0.1:" + listener.address().port + "/return")
  let pending
  listener.on("request", (request, response) => {
    response.setHeader("Cache-Control", "no-store")
    response.setHeader("Connection", "close")
    try {
      assert(pending && request.method === "GET" && request.headers.host === receiver.host)
      const { state, deny, resolve } = pending
      const url = new URL(request.url, receiver)
      assert.equal(url.origin + url.pathname, receiver.href)
      const query = url.searchParams
      assert.deepEqual([...query.keys()].sort(), [deny ? "error" : "code", "iss", "state"])
      assert.equal(query.get("iss"), origin)
      assert.equal(query.get("state"), state)
      if (deny) assert.equal(query.get("error"), "access_denied")
      else assert(query.get("code"))
      pending = undefined
      response.setHeader("Content-Type", "text/plain")
      response.end("Returned")
      resolve([query.get("code"), query.get("state")])
    } catch {
      response.writeHead(400).end()
    }
  })
  return {
    callback: receiver.href,
    expect(state, deny) {
      assert(!pending)
      return new Promise(resolve => { pending = { state, deny, resolve } })
    }
  }
}

async function exercise() {
  const [origin, bridge, selected, other, mode, ...roots] = await receive()
  const reconnect = mode === "reconnect"
  if (reconnect) assert(!bridge && roots.length === 0)
  const operation = reconnect ? "submit" : mode
  if (roots.length) {
    // Only this SDK process trusts the CA from the verified disposable proxy.
    // Keep hostname verification and the same-origin check on every request.
    assert.equal(roots.length, 1)
    assert.equal(bridge, null)
    const match = /^https:\/\/localhost:([1-9]\d{3,4})$/.exec(origin)
    assert(match && Number(match[1]) >= 1024 && Number(match[1]) <= 65535)
    tls.setDefaultCACertificates(roots)
  } else {
    assert.match(origin, /^http:\/\/127\.0\.0\.1:[1-9]\d{0,4}$/)
  }
  assert.equal(new URL(origin).origin, origin)
  if (bridge) {
    assert.equal(bridge, "http://127.0.0.1:43210/return")
    assert.equal(operation, null)
  } else {
    assert(["submit", "schedule"].includes(operation))
  }
  assert([selected, other].every(id => Number.isSafeInteger(id) && id > 0))
  assert.notEqual(selected, other)
  const resource = new URL("/mcp", origin)
  const direct = bridge ? null : await browserCallback(origin)
  const callback = bridge ?? direct.callback
  let registration, verifier, tokens, authorization, state
  let checkingViewerWrite = false
  let declined = false
  const provider = {
    redirectUrl: callback,
    clientMetadata: {
      client_name: "Local Node SDK", redirect_uris: [callback],
      grant_types: ["authorization_code"], response_types: ["code"],
      token_endpoint_auth_method: "none", scope: "mcp:read mcp:write"
    },
    state: () => authorization ? randomUUID() : state,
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
      assert(registration && verifier)
      assert.equal(url.origin, origin)
      assert.equal(url.pathname, "/oauth/authorize")
      const query = url.searchParams
      // A viewer's write gets an insufficient_scope challenge. The SDK
      // proposes another authorization. Never open that URL or change grants.
      if (authorization) {
        assert(checkingViewerWrite && tokens && !declined)
        assert.deepEqual(query.getAll("scope"), ["mcp:write"])
        assert.deepEqual(query.getAll("resource"), [resource.href])
        declined = true
        return
      }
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
  async function authorize(deny) {
    const initial = client()
    const challenge = transport()
    state = randomUUID()
    try {
      await assert.rejects(initial.connect(challenge), UnauthorizedError)
      assert(authorization && !tokens)
      const response = direct ? direct.expect(state, deny) : receive()
      pipe.write(JSON.stringify(authorization.href) + "\n")
      const [code, returnedState] = await response
      assert.equal(returnedState, state)
      if (deny) {
        assert(code === null && registration && !tokens)
        authorization = verifier = undefined
        return
      }
      assert(code)
      await challenge.finishAuth(code)
      assert(tokens)
    } finally {
      await initial.close()
    }
  }

  try {
    if (reconnect) {
      await authorize(true)
      // Keep the registration and listener, but wait for a separate user action.
      pipe.write("denied\n")
      assert.equal((await lines.next()).value, "reconnect")
    }
    await authorize(false)
  } finally {
    if (listener.listening) listener.close()
  }

  const scenario = direct ? (await lines.next()).value : "suggest"
  if (reconnect) assert.equal(scenario, "suggest")
  assert(scenario === "suggest" || scenario === "broadcast")
  const defaults = ["suggest_email_draft", "workspace_summary"]
  const expected = [...defaults]
  if (operation === "submit") expected.push("preview_broadcast_approval", "request_broadcast_approval")
  if (operation === "schedule") expected.push("schedule_broadcast")
  expected.sort()

  async function run(checkRoles) {
    const session = client()
    const http = transport()
    try {
      await session.connect(http)
      assert.equal(http.protocolVersion, "2025-11-25")
      const names = async () => (await session.listTools()).tools.map(tool => tool.name).sort()
      assert.deepEqual(await names(), expected)
      if (scenario === "broadcast") {
        const send = value => pipe.write(value + "\n")
        const expect = async value => assert.equal((await lines.next()).value, value)
        return await checkBroadcast({ session, operation, selected, other, receive, send, expect })
      }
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
      if (checkRoles) {
        pipe.write("ready\n")
        for (const role of ["viewer", "editor"]) {
          assert.equal((await lines.next()).value, role)
          assert.deepEqual(await names(), role === "viewer" ? defaults : expected)
          const summary = await call("workspace_summary", selected)
          assert(!summary.isError)
          assert.deepEqual(summary.content, read.content)
          if (role === "viewer") {
            checkingViewerWrite = true
            await assert.rejects(call("suggest_email_draft", selected, draft), UnauthorizedError)
            assert(declined)
            checkingViewerWrite = false
          } else {
            const retry = await call("suggest_email_draft", selected, draft)
            assert(!retry.isError)
            assert.equal(JSON.parse(retry.content[0].text).proposal_id, proposal_id)
          }
          pipe.write(role + "\n")
        }
      }
      return proposal_id
    } finally {
      await session.close()
    }
  }
  const first = await run(false)
  // Reconnect with the same grant and suggestion after a draft call.
  if (scenario === "suggest") assert.equal(await run(Boolean(direct)), first)
}

try {
  await exercise()
  pipe.end("ok\n", () => pipe.destroy())
} catch {
  // HTTP failures can include form fields. Do not print the error.
  pipe.destroy()
  process.exitCode = 1
} finally {
  if (listener.listening) listener.close()
}
