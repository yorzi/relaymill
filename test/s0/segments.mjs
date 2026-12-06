import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
async function capture(page, file) {
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (!dir) return
  await mkdir(dir, { recursive: true })
  await page.screenshot({ path: join(dir, file), fullPage: true })
}

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1250, height: 860 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Segments" }).click()
  await page.getByText("4 contacts", { exact: true }).waitFor()
  await page.getByRole("button", { name: "Add condition", exact: true }).click()
  const channel = page.locator(".segment-rule").nth(1)
  await channel.getByLabel("Field", { exact: true }).selectOption("channel")
  await page.getByRole("button", { name: "Add group", exact: true }).click()
  const nested = page.locator("fieldset fieldset")
  await nested.getByLabel("Match").selectOption("OR")
  await nested.getByRole("button", { name: "Add condition" }).click()
  for (const [i, plan] of ["pro", "team"].entries()) {
    const rule = nested.locator(".segment-rule").nth(i)
    await rule.getByLabel("Field", { exact: true }).selectOption("custom")
    await rule.getByLabel("Attribute key").fill("plan")
    await rule.getByLabel("Value", { exact: true }).fill(plan)
  }
  await page.getByLabel("Segment name").fill("Active paid readers")
  await page.getByText("2 contacts", { exact: true }).waitFor()
  assert.deepEqual(await page.locator("ol li").allTextContents(), ["Sample Alder", "Sample Birch"])
  await capture(page, "builder.png")
  await page.getByRole("button", { name: "Save segment" }).click()
  await page.getByRole("heading", { name: "Active paid readers" }).waitFor()
  await page.setViewportSize({ width: 390, height: 760 })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.deepEqual(await page.locator("ol li").allTextContents(), ["Sample Alder", "Sample Birch"])
  await capture(page, "saved-mobile.png")
  console.log("Chromium " + browser.version() + " previewed and reopened a nested segment with the same two contacts")
} finally {
  await browser.close()
}
