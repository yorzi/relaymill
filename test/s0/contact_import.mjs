import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1280, height: 900 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Administration" }).click()
  await page.locator('a[href="/admin/contacts"]:visible').first().click()
  await page.locator('details.raa-list-tools > summary').click()
  await page.locator('a[href="/admin/contacts/imports/new"]:visible').first().click()
  const rows = Array.from({ length: 125 }, (_, index) => `Studio reader ${index + 1},reader-${index + 1}@example.test,en`)
  await page.locator('input[type="file"]').setInputFiles({
    name: "studio-readers.csv", mimeType: "text/csv", buffer: Buffer.from(["name,email,locale", ...rows].join("\n"))
  })
  await page.locator('button[value="review"]').click()
  const confirm = page.locator('button[value="confirm"]')
  await confirm.waitFor()
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (dir) {
    await mkdir(dir, { recursive: true })
    await page.screenshot({ path: join(dir, "contact-import-review.png") })
  }
  await confirm.click()
  const receipt = page.getByText("Created 125 of 125 records.", { exact: true })
  const deadline = Date.now() + 45000
  while (!(await receipt.isVisible()) && Date.now() < deadline) {
    await page.waitForTimeout(400)
    await page.reload()
  }
  await receipt.waitFor()
  await page.getByText("0 waiting · 0 failed · 0 skipped", { exact: false }).waitFor()
  if (dir) await page.screenshot({ path: join(dir, "contact-import-result.png") })
  console.log("Chromium confirmed a 125-row review and displayed the completed Solid Queue receipt")
} finally {
  await browser.close()
}
