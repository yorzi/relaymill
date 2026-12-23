import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"
import { checkToolPreview } from "./mcp_tool_preview.mjs"

const tools = {
  submit: ["preview_broadcast_approval", "request_broadcast_approval"],
  schedule: ["schedule_broadcast"]
}

async function reviewAccess(page, origin, role, operation) {
  assert(["viewer", "editor"].includes(role))
  const open = async (name, methods, source) => {
    await page.getByRole("link", { name: "MCP access", exact: true }).press("Enter")
    await page.getByRole("link", { name, exact: true }).waitFor()
    assert.equal(await page.locator("main code").count(), 0)
    const originLabel = page.locator("li .mcp-origin")
    assert.match(await originLabel.innerText(), source)
    const issue = await originLabel.locator("time").getAttribute("datetime")
    assert(issue.endsWith("Z") && Number.isFinite(Date.parse(issue)))
    await page.locator("li .mcp-tools summary").press("Enter")
    assert.deepEqual(await page.locator("li .mcp-tools dt").allInnerTexts(), methods)
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  }
  await open("Studio", ["workspace_summary", "suggest_email_draft"], /Personal token · Issued /)
  assert.equal(await page.locator("li bdi").count(), 0)
  await page.goto(origin)
  await page.getByRole("button", { name: "Gallery", exact: true }).press("Enter")
  await page.getByRole("heading", { name: "Gallery", exact: true }).waitFor()
  const methods = ["workspace_summary"]
  if (role === "editor") methods.push("suggest_email_draft", ...tools[operation])
  await open("Gallery", methods, /OAuth · Local Python SDK · Issued /)
  await checkToolPreview(page, "en", ["workspace_summary"])
  const choices = page.getByRole("checkbox")
  assert.equal(await choices.count(), role === "viewer" ? 0 : 2)
  if (role === "editor") {
    await page.getByLabel("Token access").selectOption("write")
    const field = operation === "schedule" ? "broadcast_scheduling" : "broadcast_submission"
    await page.locator(`input[name=${field}]`).press("Space")
    await checkToolPreview(page, "en", methods)
  }
  assert.equal(await page.locator("li bdi").innerText(), "Local Python SDK")
  const operations = page.locator("li .mcp-operations")
  assert.deepEqual(await operations.locator("dt").allInnerTexts(), ["Submit for review", "Schedule"])
  const status = role === "viewer" ? "unavailable" : "granted"
  assert.deepEqual(await operations.locator("dd").evaluateAll(items => items.map(item => item.className)),
    operation === "schedule" ? ["not-granted", status] : [status, "not-granted"])
}

function checkCallback(origin, url) {
  const consent = new URL(url)
  assert.equal(consent.origin + consent.pathname, origin + "/oauth/authorize")
  assert.equal(consent.searchParams.get("resource"), origin + "/mcp")
  assert.equal(consent.searchParams.get("code_challenge_method"), "S256")
  const receiver = consent.searchParams.get("redirect_uri")
  assert.match(receiver, /^http:\/\/127\.0\.0\.1:\d+\/return$/)
  assert.notEqual(new URL(receiver).origin, origin)
  return receiver
}

function launchOptions(origin, pins) {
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

// Read only the synthetic test inputs from the private parent pipe. No traces,
// screenshots or request diagnostics may include a consent URL or callback.
let browser
try {
  const [origin, url, workspace, email, password, role, choice, ...pins] = JSON.parse(readFileSync(0, "utf8"))
  const deny = choice === "deny_schedule"
  if (deny) assert(!role && pins.length === 0)
  const operation = deny ? "schedule" : choice
  assert(["submit", "schedule"].includes(operation))
  const options = launchOptions(origin, pins)
  assert(role ? url === null : typeof url === "string")
  const receiver = role ? null : checkCallback(origin, url)
  browser = await chromium.launch(options)
  const page = await browser.newPage({ serviceWorkers: "block", viewport: { width: 390, height: 840 } })
  page.setDefaultTimeout(8000)
  await page.route("**/*", route => {
    const target = new URL(route.request().url())
    if (target.origin === origin || target.origin + target.pathname === receiver) return route.continue()
    return route.abort()
  })
  await page.goto(role ? origin : url)
  await page.getByLabel("Email", { exact: true }).fill(email)
  await page.getByLabel("Password").fill(password)
  await page.getByRole("button", { name: "Sign in" }).press("Enter")
  if (role) {
    await reviewAccess(page, origin, role, operation)
  } else {
    await page.getByRole("heading", { name: "Review MCP access" }).waitFor()
    assert.equal(await page.locator("main code").innerText(), new URL(receiver).origin)
    await page.getByText("Local Python SDK", { exact: true }).waitFor()
    const select = page.getByLabel("Workspace", { exact: true })
    assert.equal(await select.inputValue(), "")
    const submit = page.locator("input[name=broadcast_submission]")
    const schedule = page.locator("input[name=broadcast_scheduling]")
    const defaults = ["workspace_summary", "suggest_email_draft"]
    assert.equal(await page.getByRole("checkbox").count(), 2)
    assert.equal(await page.locator("input:checked").count(), 0)
    await checkToolPreview(page, "en", defaults)

    // Change the destination during this SDK request, before the single callback.
    const studio = select.locator("option").filter({ hasText: /^Studio \(ID \d+\)$/ })
    await select.selectOption({ label: await studio.innerText() })
    await submit.press("Space")
    await schedule.press("Space")
    await checkToolPreview(page, "en", [...defaults, ...tools.submit, ...tools.schedule])
    await select.selectOption({ label: "Gallery (ID " + workspace + ")" })
    assert(!await submit.isChecked() && !await schedule.isChecked())
    await checkToolPreview(page, "en", defaults)
    const notice = page.locator("#workspace-change")
    assert.match(await notice.innerText(), /choose them again/i)
    await (operation === "schedule" ? schedule : submit).press("Space")
    assert.equal((await notice.innerText()).trim(), "")
    await checkToolPreview(page, "en", [...defaults, ...tools[operation]])
    assert.equal(await submit.isChecked(), operation === "submit")
    assert.equal(await schedule.isChecked(), operation === "schedule")
    await page.getByRole("button", { name: deny ? "Deny" : "Allow for 15 minutes", exact: true }).press("Enter")
    await page.getByText("Returned", { exact: true }).waitFor()
  }
  console.log("ok")
} catch {
  process.exitCode = 1
} finally {
  await browser?.close()
}
