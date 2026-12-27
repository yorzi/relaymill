import assert from "node:assert/strict"
import { checkToolPreview } from "../support/mcp_tool_preview.mjs"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage()
  page.setDefaultTimeout(8000)
  let external = 0
  await page.route("**/*", route => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    external++
    return route.abort()
  })
  const link = name => page.getByRole("link", { name, exact: true })
  const openAccess = async target => {
    const url = new URL(await target.getAttribute("href"), origin)
    url.hash = ""
    assert.equal(url.origin, origin)
    const [response] = await Promise.all([page.waitForResponse(url.href), target.press("Enter")])
    assert.equal(response.status(), 200)
    assert.equal(await response.headerValue("cache-control"), "no-store")
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password", { exact: true }).fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).press("Enter")

  for (const [title, label, note, grant, review] of [
    ["MCP access", "Token access", "Revoking a token here affects only this copy.", "Granted, currently unavailable", "Restored copy"],
    ["MCP 访问", "令牌权限", "在这里撤销令牌只对当前副本生效。", "已授权，当前不可用", "恢复副本"]
  ]) {
    if (title === "MCP 访问") await page.getByRole("button", { name: "简体中文", exact: true }).press("Enter")
    await openAccess(link(title))
    await page.getByRole("heading", { name: title, exact: true }).waitFor()
    await page.locator(".restore-review").getByText(review, { exact: true }).waitFor()
    const access = page.getByLabel(label, { exact: true })
    assert((await access.getAttribute("aria-describedby")).split(" ").includes("access-limits"))
    const limits = await page.locator("#access-limits").innerText()
    assert(limits.includes(note))
    assert.match(limits, title === "MCP access"
      ? /Personal tokens.*Native app access \(OAuth\) is unavailable/
      : /个人令牌.*原生应用授权（OAuth）不可用/)
    assert.equal(await page.locator(".mcp-operations").getByText(grant, { exact: true }).count(), 2)
    assert.equal(await access.inputValue(), "read")
    const locale = title === "MCP access" ? "en" : "zh-CN"
    assert.equal(await page.locator("#mcp-native-access").count(), 0)
    const warning = page.locator("#restore-grants")
    assert(await warning.isVisible())
    assert.match(await warning.innerText(), locale === "en"
      ? /hidden.*may work again.*Check revocations since the snapshot/
      : /隐藏 OAuth 授权.*可能重新生效.*核对快照后的撤销记录/)
    const heading = locale === "en" ? "My active personal tokens on this copy" : "我在此副本上的有效个人令牌"
    assert.equal(await page.getByRole("heading", { name: heading, exact: true }).count(), 1)
    assert.match(await warning.innerText(), locale === "en"
      ? /personal token revoked on the original.*may still work here.*number and issue time/
      : /原实例撤销的个人令牌.*可能仍然有效.*编号和签发时间/)
    const source = page.locator("li .mcp-origin")
    assert.match(await source.innerText(), locale === "en" ? /Personal token · Issued / : /个人令牌 · 签发时间 /)
    assert.equal(await source.locator("bdi").count(), 0)
    await checkToolPreview(page, locale, ["workspace_summary"])
    await access.selectOption("write")
    await checkToolPreview(page, locale, ["workspace_summary", "suggest_email_draft"])
    assert.equal(await page.locator("main input[type=checkbox], .mcp-choices, .mcp-operations .granted").count(), 0)
    await access.selectOption("read")
    await page.locator(".mcp-tools summary").press("Enter")
    assert.deepEqual(await page.locator(".mcp-tools dt").allInnerTexts(), ["workspace_summary", "suggest_email_draft"])
    for (const width of [320, 360, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 820 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), title + " at " + width)
    }
    await page.locator("#schedule-reminder a").press("Enter")
    await page.locator("#scheduled-broadcasts").waitFor()
    assert.equal(new URL(page.url()).hash, "#scheduled-broadcasts")
    const checks = page.locator("#restore-checks")
    assert.equal(await checks.locator("a").count(), 1)
    const accessLink = checks.getByRole("link", { name: locale === "en" ? "Review my MCP access" : "核对我的 MCP 访问权限" })
    for (const width of [320, 360, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 820 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    }
    const language = page.locator("#guide-language")
    assert.equal(await language.count(), 0)
    await link(locale === "en" ? "简体中文" : "English").press("Enter")
    await language.waitFor()
    assert.match(await language.innerText(), locale === "en" ? /账号语言（英语）/ : /account language, Simplified Chinese/)
    for (const width of [320, 360, 1280]) {
      await page.setViewportSize({ width, height: 820 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    }
    const other = locale === "en" ? "核对我的 MCP 访问权限" : "Review my MCP access"
    await openAccess(checks.getByRole("link", { name: other, exact: true }))
    await warning.waitFor()
    assert.equal(new URL(page.url()).hash, "#restore-grants")
    assert.equal(await page.locator("html").getAttribute("lang"), locale)
    assert(await warning.evaluate(node => node === document.activeElement))
    await page.keyboard.press("Tab")
    assert(await page.locator("#schedule-reminder a").evaluate(node => node === document.activeElement))
    await page.keyboard.press("Enter")
    await page.locator("#scheduled-broadcasts:focus").waitFor()
    assert.equal(await page.locator("main.workspace-guide").getAttribute("lang"), locale)
    assert.equal(await language.count(), 0)
    assert(await accessLink.isVisible())
    console.log("PASS", locale, "temporary guide language identified the account language at 320, 360 and 1280 px")
    console.log("PASS", locale, "access responses used no-store from home and guide, then returned to schedules")
    await page.goto(origin)
    console.log("PASS", title, "restored grant unavailable, copy-only revocation and waiting schedule link at five widths")
  }
  assert.equal(external, 0)
  console.log("PASS both languages warned about hidden OAuth grants before switching instances")
} finally {
  await browser.close()
}
