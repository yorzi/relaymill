// Test only a disposable, freshly installed local preview. This consumes bootstrap.
import assert from "node:assert/strict"
import { randomBytes } from "node:crypto"
import { readFile, stat, writeFile } from "node:fs/promises"
import { get } from "node:https"
import { text } from "node:stream/consumers"
import { chromium } from "playwright"

const mode = process.argv[2]
assert.ok(["--initialize", "--resume"].includes(mode))
const forwarded = process.argv[3] === "--forwarded"
assert.equal(process.argv.length, forwarded ? 4 : 3)
const root = "storage/local-preview/"
const port = process.env.RELAYMILL_LOCAL_PORT ?? "8443"
assert.match(port, /^[1-9][0-9]{3,4}$/)
assert.ok(Number(port) >= 1024 && Number(port) <= 65535)
const origin = `https://localhost:${port}`
const ca = await readFile(root + "root.crt")
await new Promise((resolve, reject) => {
  get(origin + "/up", { ca, family: 4 }, response => {
    response.resume()
    if (response.statusCode === 200) resolve()
    else reject(new Error("Health check failed"))
  }).on("error", reject)
})
// A forwarded check verifies permissions on the host. Never copy its keys.
if (forwarded) {
  await assert.rejects(stat(root + "instance.keys"), { code: "ENOENT" })
} else {
  const keys = await stat(root + "instance.keys")
  assert.equal(keys.mode & 0o777, 0o600)
}
const fixture = root + "test-password"
let bootstrap
if (mode === "--initialize") {
  if (forwarded) {
    assert.ok(!process.stdin.isTTY, "Pipe the private bootstrap file over SSH")
    bootstrap = await text(process.stdin)
  } else {
    assert.equal((await stat(root + "bootstrap")).mode & 0o777, 0o600)
    bootstrap = await readFile(root + "bootstrap", "utf8")
  }
  assert.ok(bootstrap.length > 0)
  await writeFile(fixture, randomBytes(24).toString("hex"), { mode: 0o600, flag: "wx" })
} else {
  await assert.rejects(stat(root + "bootstrap"), { code: "ENOENT" })
}
const password = await readFile(fixture, "utf8")
// Node verified the local CA above. Never change the browser's system trust store.
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ ignoreHTTPSErrors: true })
  const errors = []
  page.on("pageerror", e => errors.push(e.name))
  page.on("response", r => { if (r.status() >= 400) errors.push([r.status(), new URL(r.url()).pathname]) })
  page.setDefaultTimeout(forwarded ? 30000 : 8000)
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  if (mode === "--initialize") {
    await page.goto(origin + "/bootstrap/new")
    await page.getByLabel("One-time setup credential").fill(bootstrap)
    await page.getByLabel("First workspace name").fill("Local trial")
  } else {
    await page.goto(origin + "/session/new")
  }
  await page.getByLabel("Email", { exact: true }).fill("local-operator@example.test")
  await page.getByLabel("Password").fill(password)
  await page.getByRole("button", { name: mode === "--initialize" ? "Create operator and workspace" : "Sign in" }).click()
  await page.getByRole("heading", { name: "Local trial" }).waitFor()
  await page.getByRole("button", { name: "Show connection details" }).click()
  await page.getByText("RelayMill Core is connected.").waitFor()
  await page.getByRole("link", { name: "Contacts" }).click()
  if (mode === "--initialize") {
    await page.getByLabel("Contact name").fill("Local reader")
    await page.getByLabel("Channel address").fill("winter-reader@example.test")
    await page.getByRole("button", { name: "Create contact" }).click()
  } else {
    await page.getByRole("link", { name: "Local reader" }).click()
  }
  await page.getByText("winter-reader@example.test", { exact: true }).waitFor()
  assert.deepEqual(errors, [])
  // Chromium can turn an empty 404 navigation into ERR_HTTP_RESPONSE_CODE_FAILURE.
  // Keep the operator's cookies and assert the original HTTP status directly.
  const response = await page.request.get(origin + "/bootstrap/new", { maxRedirects: 0 })
  assert.equal(response.status(), 404)
  console.log(mode, "trusted local /up, workspace, Stimulus, encrypted contact display and closed bootstrap passed")
} finally {
  await browser.close()
}
