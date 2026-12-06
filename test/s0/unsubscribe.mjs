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
  const context = await browser.newContext({ viewport: { width: 1040, height: 650 } })
  await context.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const page = await context.newPage()
  await page.goto(link.href)
  await page.getByRole("heading", { name: "Unsubscribe from this topic?" }).waitFor()
  await capture(page, "recipient-before.png")
  await page.setViewportSize({ width: 390, height: 590 })
  await page.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await page.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  assert.equal(await page.getByRole("button").count(), 0)
  assert.deepEqual(await context.cookies(), [])
  await capture(page, "recipient-after-mobile.png")

  await page.setViewportSize({ width: 1040, height: 760 })
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Contacts", exact: true }).click()
  await page.getByRole("link", { name: "Sample reader" }).click()
  const email = page.locator(".identity-row").filter({ has: page.getByText("Email", { exact: true }) })
  await email.getByText("Product updates", { exact: true }).waitFor()
  assert.equal(await page.locator(".topic-opt-outs").count(), 1)
  for (const width of [390, 1040]) {
    await page.setViewportSize({ width, height: 760 })
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), "Contact form overflows the viewport")
  }
  await capture(page, "contact-preferences.png")
  console.log("Chromium " + browser.version() + " verified the recipient opt-out and its scope on the contact detail page")
} finally {
  await browser.close()
}
