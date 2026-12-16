import assert from "node:assert/strict"
import { chromium } from "playwright"
import { createHash, randomBytes } from "node:crypto"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { createServer } from "node:http"
import { once } from "node:events"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
let received, callback
const receiver = createServer((req, res) => {
  const target = new URL(req.url, callback)
  if (target.origin + target.pathname !== callback) return res.writeHead(404).end()
  received = target.searchParams
  res.writeHead(200, { "Content-Type": "text/plain", "Cache-Control": "no-store" }).end("Returned")
})
const browser = await chromium.launch()
let step = "registration"
try {
  const page = await browser.newPage()
  page.setDefaultTimeout(8000)
  receiver.listen(0, "127.0.0.1")
  await once(receiver, "listening")
  callback = "http://127.0.0.1:" + receiver.address().port + "/return"
  await page.route("**/*", route => {
    const url = new URL(route.request().url())
    if (url.origin === origin || url.origin + url.pathname === callback) return route.continue()
    return route.abort()
  })
  const scope = "mcp:read mcp:write"
  const response = await page.request.post(origin + "/oauth/register", {
    data: { client_name: "Studio Desktop · 本地工作台", redirect_uris: [callback], scope }
  })
  assert.equal(response.status(), 201)
  const { client_id } = await response.json()
  const state = randomBytes(24).toString("hex")
  const verifier = randomBytes(36).toString("base64url")
  const fields = new URLSearchParams({
    client_id, scope, state, resource: origin + "/mcp", redirect_uri: callback, response_type: "code",
    code_challenge_method: "S256", code_challenge: createHash("sha256").update(verifier).digest("base64url")
  })
  const authorize = origin + "/oauth/authorize?" + fields
  step = "login and return"
  await page.goto(authorize)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).press("Enter")
  for (const [locale, title, label, decision] of [
    ["en", "Review MCP access", "Workspace", "Deny"],
    ["zh-CN", "确认 MCP 访问权限", "工作区", "允许访问 15 分钟"]
  ]) {
    step = locale + " consent"
    await page.getByRole("heading", { name: title }).waitFor()
    assert.equal(await page.locator("html").getAttribute("lang"), locale)
    const select = page.getByLabel(label, { exact: true })
    assert.equal(await select.inputValue(), "")
    assert.equal(await page.locator("main li").count(), 2)
    for (const width of [320, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 800 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
      const folder = process.env.RELAYMILL_SCREENSHOT_DIR
      if (folder) {
        await mkdir(folder, { recursive: true })
        await page.screenshot({ path: join(folder, "consent-" + locale + "-" + width + ".png"), fullPage: true })
      }
    }
    await select.focus()
    if (locale === "zh-CN") await select.press("ArrowDown")
    await page.keyboard.press("Tab")
    if (locale === "zh-CN") await page.keyboard.press("Tab")
    assert(await page.getByRole("button", { name: decision }).evaluate(el => el === document.activeElement))
    received = undefined
    await page.keyboard.press("Enter")
    step = locale + " callback"
    await page.getByText("Returned").waitFor()
    assert(received.get("state") === state && received.get("iss") === origin)
    if (locale === "en") {
      assert(received.get("error") === "access_denied" && !received.has("code"))
      step = "language change"
      await page.goto(origin)
      await page.getByRole("button", { name: "简体中文" }).press("Enter")
      await page.getByRole("link", { name: "MCP 访问" }).waitFor()
      await page.goto(authorize)
    } else {
      assert(received.has("code") && !received.has("error"))
    }
  }
  console.log("PASS bilingual consent, login return, four widths and keyboard denial and approval")
} catch (error) {
  // A failed navigation may include the sensitive callback URL.
  console.error("FAIL", step, error.name)
  process.exitCode = 1
} finally {
  receiver.close()
  await browser.close()
}
