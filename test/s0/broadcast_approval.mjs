import assert from "node:assert/strict"
import { promisify } from "node:util"
import { execFile } from "node:child_process"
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
  const page = await browser.newPage({ viewport: { width: 960, height: 780 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await capture(page, "workspace.png")
  await page.getByRole("link", { name: "Broadcast drafts" }).click()
  await page.getByLabel("Draft name").fill("December studio notes")
  await page.getByLabel("Topic key").fill("studio-notes")
  await page.getByRole("button", { name: "Create draft" }).click()
  await page.getByLabel("Subject", { exact: true }).fill("December studio notes")
  await page.getByLabel("Message body (Markdown)").fill("Hello {{ contact.name }},\n\nThe December edition includes the winter workshop timetable and new registration dates.\n\nYour registration address is {{ contact.email }}.\n\nFieldwork Studio")
  await page.getByLabel("Sender", { exact: true }).selectOption({ label: "news@example.test" })
  await page.getByLabel("Scheduled time (UTC, optional)").fill(new Date(Date.now() - 60_000).toISOString().slice(0, 16))
  await page.getByLabel("Audience", { exact: true }).selectOption({ label: "Studio readers" })
  await page.getByRole("button", { name: "Save draft details" }).click()
  await page.getByRole("link", { name: "Preview saved email" }).waitFor()
  await capture(page, "editor.png")
  await page.getByRole("link", { name: "Preview saved email" }).click()
  await page.getByRole("link", { name: /Sample Birch/ }).click()
  const email = page.getByRole("article", { name: "Plain-text email" })
  await email.getByText(/Hello Sample Birch,/).waitFor()
  assert.ok((await email.innerText()).includes("Your registration address is birch@example.test."))
  await capture(page, "email-preview.png")
  await page.setViewportSize({ width: 390, height: 780 })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "email-preview-mobile.png")
  await page.getByRole("link", { name: /Back to broadcast/ }).click()
  await page.getByRole("button", { name: "Submit for approval" }).click()
  await page.getByText("Pending", { exact: true }).waitFor()
  await page.setViewportSize({ width: 390, height: 760 })
  assert.ok(await page.getByText(/The December edition includes/).isVisible())
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "submitted-mobile.png")
  await page.getByRole("button", { name: "Approve broadcast" }).click()
  await page.getByText("Approved", { exact: true }).waitFor()

  const recipient = await browser.newPage()
  const url = new URL("/unsubscribe", origin)
  url.searchParams.set("token", process.env.RELAYMILL_BROWSER_UNSUBSCRIBE_TOKEN)
  await recipient.goto(url.href)
  await recipient.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await recipient.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  await page.setViewportSize({ width: 960, height: 780 })
  await page.getByRole("button", { name: "Check frozen recipients" }).click()
  await page.getByText("1 eligible · 1 blocked").waitFor()
  await capture(page, "approved-eligibility.png")
  await page.getByRole("button", { name: "Schedule broadcast" }).click()
  await page.getByText("1 suppressed · 0 claimed locally").waitFor()
  assert.equal(process.env.RAILS_ENV, "test")
  const runWorker = () => promisify(execFile)("bin/rails", ["runner", "DispatchScheduledBroadcastsJob.perform_now"])
  await Promise.all([runWorker(), runWorker()])
  await page.reload()
  await page.getByText("1 suppressed · 1 claimed locally").waitFor()
  await capture(page, "due-time-checks.png")
  await page.getByRole("button", { name: "Revoke approval" }).click()
  await page.getByText("Revoked", { exact: true }).waitFor()
  assert.equal(await page.getByRole("button", { name: "Check frozen recipients" }).count(), 0)
  console.log("Chromium " + browser.version() + " submitted, approved, verified a suppressed delivery and a single local claim under competing workers, then revoked the frozen request")
} finally {
  await browser.close()
}
