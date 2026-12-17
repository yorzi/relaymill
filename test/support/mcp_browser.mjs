import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"

// Read only the synthetic test inputs from the private parent pipe. No traces,
// screenshots or request diagnostics may include a consent URL or callback.
let browser
try {
  const [origin, url, workspace, email, password] = JSON.parse(readFileSync(0, "utf8"))
  assert.match(origin, /^http:\/\/127\.0\.0\.1:\d+$/)
  const consent = new URL(url)
  assert.equal(consent.origin + consent.pathname, origin + "/oauth/authorize")
  assert.equal(consent.searchParams.get("resource"), origin + "/mcp")
  assert.equal(consent.searchParams.get("code_challenge_method"), "S256")
  const receiver = consent.searchParams.get("redirect_uri")
  assert.match(receiver, /^http:\/\/127\.0\.0\.1:\d+\/return$/)
  assert.notEqual(new URL(receiver).origin, origin)

  browser = await chromium.launch({ timeout: 10000 })
  const page = await browser.newPage({ serviceWorkers: "block", viewport: { width: 390, height: 840 } })
  page.setDefaultTimeout(8000)
  await page.route("**/*", route => {
    const target = new URL(route.request().url())
    if (target.origin === origin || target.origin + target.pathname === receiver) return route.continue()
    return route.abort()
  })
  await page.goto(url)
  await page.getByLabel("Email", { exact: true }).fill(email)
  await page.getByLabel("Password").fill(password)
  await page.getByRole("button", { name: "Sign in" }).press("Enter")
  await page.getByRole("heading", { name: "Review MCP access" }).waitFor()
  assert.equal(await page.locator("main code").innerText(), new URL(receiver).origin)
  await page.getByText("Local Python SDK", { exact: true }).waitFor()
  const select = page.getByLabel("Workspace", { exact: true })
  assert.equal(await select.inputValue(), "")
  await select.selectOption({ label: "Gallery (ID " + workspace + ")" })
  assert.equal(await page.getByRole("checkbox").count(), 2)
  assert.equal(await page.locator("input:checked").count(), 0)
  await page.locator("input[name=broadcast_submission]").press("Space")
  assert(await page.locator("input[name=broadcast_submission]").isChecked())
  assert(!await page.locator("input[name=broadcast_scheduling]").isChecked())
  await page.getByRole("button", { name: "Allow for 15 minutes" }).press("Enter")
  await page.getByText("Returned", { exact: true }).waitFor()
  console.log("ok")
} catch {
  process.exitCode = 1
} finally {
  await browser?.close()
}
