import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
async function capture(page, filename) {
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (dir) {
    await mkdir(dir, { recursive: true })
    await page.screenshot({ path: join(dir, filename), fullPage: true })
  }
}

const browser = await chromium.launch()
try {
  const context = await browser.newContext({ viewport: { width: 960, height: 720 } })
  await context.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const page = await context.newPage()
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Email broadcasts" }).click()
  await page.getByLabel("Draft name").fill("December product notes")
  await page.getByLabel("Topic key", { exact: true }).fill("product-updates")
  await page.getByRole("button", { name: "Create draft" }).click()
  await page.getByRole("link", { name: "Choose a contact" }).click()
  await page.getByRole("link", { name: "Sample reader" }).click()
  const row = page.locator(".identity-row").filter({ hasText: "reader@example.test" })
  await row.getByRole("link", { name: "Topic permissions" }).click()
  await page.getByLabel("Topic key", { exact: true }).fill("product-updates")
  await page.getByLabel("Consent source").fill("Product updates signup form")
  await page.getByLabel("Consent time (UTC)").fill("2026-01-20T12:30")
  await page.getByRole("button", { name: "Save consent record" }).click()
  await page.getByText("Permission recorded", { exact: true }).waitFor()
  await capture(page, "consent-record.png")
  await page.getByRole("button", { name: "Add to December product notes" }).click()
  await page.getByText("Permission recorded", { exact: true }).waitFor()
  const selected = await page.locator(".recipient-review dd").nth(1).innerText()
  assert.ok(selected.includes("reader@example.test"))
  await capture(page, "draft-before.png")

  const recipient = await context.newPage()
  const link = new URL("/unsubscribe", origin)
  link.searchParams.set("token", process.env.RELAYMILL_BROWSER_UNSUBSCRIBE_TOKEN)
  await recipient.goto(link.href)
  await recipient.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await recipient.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  await page.getByRole("link", { name: "Refresh recipient checks" }).click()
  await page.getByText("Blocked · Unsubscribed", { exact: true }).waitFor()
  assert.equal(await page.locator(".recipient-review dd").nth(1).innerText(), selected)
  assert.equal(await page.locator(".recipient-review").count(), 1)
  await page.setViewportSize({ width: 390, height: 680 })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "draft-after-mobile.png")
  console.log("Chromium " + browser.version() + " recorded consent, froze one recipient and displayed its opt-out")
} finally {
  await browser.close()
}
