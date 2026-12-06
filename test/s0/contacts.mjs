import assert from "node:assert/strict"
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
  await page.getByRole("link", { name: "Contacts", exact: true }).click()
  await page.getByLabel("Contact name (optional)").fill("Synthetic contact")
  await page.getByLabel("Channel", { exact: true }).selectOption("feishu")
  await page.getByLabel("Channel address or ID").fill("member-42")
  await page.getByRole("button", { name: "Create contact" }).click()
  await page.getByRole("heading", { name: "Synthetic contact" }).waitFor()
  const detail = page.url()

  for (const [channel, address, expected] of [
    ["email", "First@Example.TEST", "first@example.test"],
    ["slack", "U123", "U123"],
  ]) {
    await page.getByLabel("Channel", { exact: true }).selectOption(channel)
    await page.getByLabel("Channel address or ID").fill(address)
    await page.getByRole("button", { name: "Add channel identity" }).click()
    await page.getByText(expected, { exact: true }).waitFor()
  }

  await page.getByRole("link", { name: "Contacts", exact: true }).click()
  await page.getByRole("link", { name: "Synthetic contact" }).click()
  await page.getByRole("heading", { name: "Synthetic contact" }).waitFor()
  assert.equal(page.url(), detail)
  assert.deepEqual(await page.locator("dd").allTextContents(), ["member-42", "first@example.test", "U123"])
  console.log("Chromium " + browser.version() + " created a contact and reopened its three channel identities")
} finally {
  await browser.close()
}
