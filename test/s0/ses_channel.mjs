import assert from "node:assert/strict"
import { randomBytes } from "node:crypto"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage()
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("link", { name: "Email channel" }).click()
  await page.getByLabel("AWS region").selectOption("eu-west-1")
  await page.getByLabel("Sender email").fill("sender@example.test")
  await page.getByLabel("Access key ID", { exact: true }).fill(randomBytes(10).toString("hex"))
  await page.getByLabel("Secret access key").fill(randomBytes(24).toString("hex"))
  await page.getByRole("button", { name: "Save email channel" }).click()
  await page.getByRole("status").filter({ hasText: "Email channel saved." }).waitFor()
  await page.setViewportSize({ width: 360, height: 780 })
  await page.locator("#marketing-check").getByText(/Marketing is off/).waitFor()
  assert.equal(await page.locator("#marketing-check button").count(), 0)
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true)
  assert.equal(await page.getByLabel("Access key ID", { exact: true }).inputValue(), "")
  assert.equal(await page.getByLabel("Secret access key").inputValue(), "")
  await page.getByRole("button", { name: "Check SES account status" }).click()
  await page.getByRole("status").filter({ hasText: "account sending disabled" }).waitFor()
  await page.getByRole("button", { name: "Send test email to me" }).click()
  await page.getByRole("status").filter({ hasText: "acceptance is unknown" }).waitFor()
  console.log("Chromium " + browser.version() + " saved the SES channel and displayed the simulated timeout")
} finally {
  await browser.close()
}
