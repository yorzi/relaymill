import assert from "node:assert/strict"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 360, height: 780 } })
  page.setDefaultTimeout(7000)
  const errors = []
  page.on("pageerror", error => errors.push(error.name))
  await page.route("**/*", route => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    errors.push("unexpected origin")
    return route.abort()
  })

  const link = name => page.getByRole("link", { name, exact: true })
  const scope = page.locator("#approval-comparison")
  const list = scope.locator("#frozen-recipients")
  async function checkWidths() {
    for (const width of [1440, 768, 360]) {
      await page.setViewportSize({ width, height: 780 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
      assert.doesNotMatch(await scope.textContent(), /Reader 51|Edited Reader|example\.test/)
    }
  }

  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  for (const zh of [false, true]) {
    if (zh) {
      await page.goto(origin)
      await page.getByRole("button", { name: "简体中文", exact: true }).press("Enter")
    }
    await link(zh ? "审批请求" : "Approval requests").press("Enter")
    await page.getByRole("link", { name: /^River notes · / }).press("Enter")
    const jump = link(zh ? "查看第 2 页的变化" : "See changes on page 2")
    await jump.waitFor()
    assert.match(await page.locator(".message-preview").innerText(), /Welcome Reader 1\./)
    assert.equal(await list.locator("li").count(), 50)
    assert.equal(await list.locator(".input-change").count(), 0)
    await checkWidths()
    await jump.press("Enter")
    await scope.locator("details[open] .input-change").waitFor()
    assert.equal(new URL(page.url()).searchParams.get("recipients_page"), "2")
    assert.equal(new URL(page.url()).hash, "#frozen-recipients")
    assert.equal(await list.locator("li").count(), 1)
    assert.equal(await list.locator(".input-change").innerText(), zh ? "个性化字段值有变" : "Personalized values changed")
    await checkWidths()
    await link(zh ? "上一页收件人" : "Previous recipients").press("Enter")
    await jump.waitFor()
    assert.equal(await list.locator("li").count(), 50)
  }
  assert.deepEqual(errors, [])
  console.log("Chromium " + browser.version() + " verified the second-page personalization change in English and Chinese at 360, 768 and 1440 px")
} finally {
  await browser.close()
}
