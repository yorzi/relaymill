import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1280, height: 820 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Administration" }).click()
  await page.locator('a[href="/admin/workspaces"]:visible').first().click()
  await page.getByRole("link", { name: "Workspace", exact: true }).and(page.locator('a[href^="/admin/workspaces/"]')).first().click()
  await page.locator('a[href$="/edit"]:visible').first().click()
  await page.locator('input[name="record[name]"]').fill("Fieldwork Studio")
  await page.getByRole("button", { name: "Save", exact: true }).click()
  await page.getByRole("heading", { name: "Fieldwork Studio", exact: true }).waitFor()
  await page.locator('a[href$="/history"]:visible').first().click()
  await page.locator("main table").getByText("Name", { exact: true }).waitFor()
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (dir) {
    await mkdir(dir, { recursive: true })
    await page.screenshot({ path: join(dir, "workspace-history.png"), fullPage: true })
  }
  console.log("Chromium verified the administrator rename and visible workspace change history")
} finally {
  await browser.close()
}
