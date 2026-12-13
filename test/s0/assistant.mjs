import assert from "node:assert/strict"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } })
  page.setDefaultTimeout(6000)
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const click = name => page.getByRole("button", { name }).click()
  const visit = async name => {
    await page.goto(origin)
    await page.getByRole("link", { name, exact: true }).click()
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await click("Sign in")
  await page.getByRole("link", { name: "MCP access" }).click()
  await page.getByLabel("Token access").selectOption("write")
  const workspace_id = Number(new URL(page.url()).pathname.split("/")[2])
  await click("Create token")
  const bearer = await page.locator("code").innerText()
  const call = async (name, args) => {
    const response = await fetch(origin + "/mcp", {
      method: "POST", headers: { Authorization: "Bearer " + bearer, Accept: "application/json, text/event-stream",
        "MCP-Protocol-Version": "2025-11-25", "Content-Type": "application/json" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: { workspace_id, ...args } } })
    })
    assert.equal(response.status, 200)
    return JSON.parse((await response.json()).result.content[0].text)
  }
  assert.equal((await call("workspace_summary")).broadcasts, 0)
  const args = { topic: "notes", subject: "First issue", body_markdown: "Hello readers", request_id: "one" }
  assert.ok((await call("suggest_email_draft", args)).proposal_id)
  assert.equal((await call("workspace_summary")).broadcasts, 0)
  await visit("Draft suggestions")
  await page.getByText("First issue", { exact: true }).waitFor()
  await click("Save as draft")
  await page.getByLabel("Subject", { exact: true }).waitFor()
  assert.equal((await call("workspace_summary")).broadcasts, 1)
  await visit("MCP access")
  await click(/Revoke token/)
  await page.getByRole("button", { name: /Revoke token/ }).waitFor({ state: "detached" })
  await visit("Draft suggestions")
  await page.getByLabel("Topic key").fill("studio")
  await page.getByLabel("Language").selectOption("zh-CN")
  await page.getByLabel("Facts to send").fill("冬季工作坊 12 月 14 日开课")
  await click("Send brief and suggest copy")
  await page.getByRole("heading", { name: "冬季工作坊" }).waitFor()
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await click("Save as draft")
  assert.equal(await page.getByLabel("Subject", { exact: true }).inputValue(), "冬季工作坊")
  console.log("Chromium " + browser.version() + " verified MCP suggestion, revocation and simulated Chinese draft review.")
} finally {
  await browser.close()
}
