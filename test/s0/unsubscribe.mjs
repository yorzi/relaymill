import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const link = new URL("/unsubscribe", origin)
link.searchParams.set("token", process.env.RELAYMILL_BROWSER_UNSUBSCRIBE_TOKEN)

async function capture(page, filename) {
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (!dir) return
  await mkdir(dir, { recursive: true })
  await page.screenshot({ path: join(dir, filename), fullPage: true })
}

const browser = await chromium.launch()
try {
  const context = await browser.newContext({ locale: "en-US", viewport: { width: 1040, height: 650 } })
  context.setDefaultTimeout(6500)
  // Chromium applies the context locale over extra headers. Override the
  // language only for the first visit and the explicit language switch.
  let weighted = true
  await context.route("**/*", route => {
    const request = route.request()
    if (new URL(request.url()).origin !== origin) return route.abort()
    if (!weighted) return route.continue()
    return route.continue({ headers: { ...request.headers(), "accept-language": "fr, zh-Hans-CN;q=0.9, en;q=0.5" } })
  })
  const page = await context.newPage()
  await page.goto(link.href)
  await page.getByRole("heading", { name: "退订这个主题？" }).waitFor()
  assert.equal(await page.locator('input[name="locale"]').inputValue(), "zh-CN")
  await page.getByRole("link", { name: "English" }).press("Enter")
  await page.getByRole("heading", { name: "Unsubscribe from this topic?" }).waitFor()
  assert.equal(await page.locator('input[name="locale"]').inputValue(), "en")
  assert.deepEqual(await context.cookies(), [])
  weighted = false
  await page.goto(link.href)
  await page.getByRole("heading", { name: "Unsubscribe from this topic?" }).waitFor()
  await page.getByText("product-updates", { exact: true }).waitFor()
  assert.equal(await page.getByRole("button").count(), 1)
  await capture(page, "recipient-before.png")
  await page.setViewportSize({ width: 390, height: 590 })
  await page.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await page.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  assert.equal(await page.getByRole("button").count(), 0)
  assert.deepEqual(await context.cookies(), [])
  await capture(page, "recipient-after-mobile.png")

  await page.goto(link.href)
  await page.getByRole("link", { name: "简体中文" }).press("Enter")
  await page.getByRole("heading", { name: "已退订这个主题" }).waitFor()
  await page.setViewportSize({ width: 320, height: 640 })
  const summary = page.locator("summary")
  const confirm = page.getByRole("button", { name: "确认退订全部营销邮件" })
  assert.equal(await confirm.count(), 0)
  await summary.press("Enter")
  await confirm.waitFor()
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "recipient-confirm-all-zh.png")
  await confirm.press("Enter")
  await page.getByRole("heading", { name: "已退订全部营销邮件" }).waitFor()
  assert.equal(await page.locator("html").getAttribute("lang"), "zh-CN")
  assert.equal(await page.locator("form").count(), 0)
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "recipient-all-zh.png")
  await page.goto(link.href)
  await page.getByRole("heading", { name: "All marketing email stopped" }).waitFor()
  assert.equal(await page.locator("form").count(), 0)
  assert.deepEqual(await context.cookies(), [])

  await page.setViewportSize({ width: 1040, height: 760 })
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Contacts", exact: true }).click()
  await page.getByRole("link", { name: "Sample reader" }).click()
  const email = page.locator(".identity-row").filter({ has: page.getByText("Email", { exact: true }) })
  await email.getByText("Product updates", { exact: true }).waitFor()
  const shared = email.getByRole("list", { name: "All email addresses for this contact", exact: true })
  assert.equal(await shared.getByRole("listitem").count(), 2)
  assert.equal(await email.getByRole("heading", { name: "Recorded for this address only" }).count(), 0)
  assert.deepEqual(await email.locator(".topic-opt-outs code").allTextContents(), ["product-updates"])
  await email.getByText("All marketing email", { exact: true }).waitFor()
  assert.equal(await page.locator(".topic-opt-outs").count(), 1)
  for (const width of [320, 390, 1040]) {
    await page.setViewportSize({ width, height: 760 })
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), "Contact form overflows the viewport")
    if (width <= 390) {
      const label = email.getByRole("link", { name: "Topic permissions", exact: true })
      assert.equal(await label.evaluate(el => {
        const text = document.createRange()
        text.selectNodeContents(el)
        return text.getClientRects().length
      }), 1)
    }
  }
  await capture(page, "contact-preferences.png")
  console.log("Chromium " + browser.version() + " verified a topic opt-out, bilingual revisit, separate all-email confirmation and contact scope")
} finally {
  await browser.close()
}
