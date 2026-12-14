import assert from "node:assert/strict"
import { randomBytes } from "node:crypto"
import { text } from "node:stream/consumers"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()

async function visit(width) {
  const page = await browser.newPage({ viewport: { width, height: 844 } })
  page.setDefaultTimeout(10000)
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  return page
}

async function signIn(page, password) {
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password", { exact: true }).fill(password)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByRole("button", { name: "Sign out" }).waitFor()
}

try {
  const desktop = await visit(1280)
  await signIn(desktop, process.env.RELAYMILL_BROWSER_PASSWORD)
  const phone = await visit(390)
  await phone.getByRole("link", { name: "Forgot your password?" }).click()
  await phone.getByRole("heading", { name: "Reset your password" }).waitFor()
  await phone.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await phone.getByRole("button", { name: "Request a reset code" }).click()
  await phone.getByRole("heading", { name: "Choose a new password" }).waitFor()
  assert.equal(phone.url(), origin + "/password/edit")
  assert(await phone.evaluate(() => document.documentElement.scrollWidth <= innerWidth))

  // The synthetic SMTP fixture hands off the message in memory.
  const code = (await text(process.stdin)).trim()
  assert(code.length > 0)
  const password = randomBytes(24).toString("hex")
  await phone.getByLabel("Reset code").fill(code)
  await phone.getByLabel("New password (12 characters minimum)").fill(password)
  await phone.getByLabel("Confirm new password").fill(password)
  await phone.getByRole("button", { name: "Change password" }).click()
  await phone.getByRole("status").filter({ hasText: "Your password has been changed" }).waitFor()
  await desktop.reload()
  await desktop.getByRole("button", { name: "Sign in" }).waitFor()
  await signIn(phone, password)
  await phone.getByRole("link", { name: "Contacts", exact: true }).waitFor()
  console.log("PASS operator recovered on a 390px viewport via local TLS SMTP and signed in again. Desktop sign-in ended.")
} finally {
  await browser.close()
}
