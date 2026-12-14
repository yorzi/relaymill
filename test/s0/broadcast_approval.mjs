import assert from "node:assert/strict"
import { promisify } from "node:util"
import { execFile } from "node:child_process"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const marketing = process.argv.includes("--marketing")
const recording = marketing && process.env.RELAYMILL_WALKTHROUGH_DIR
let started
async function cue(seconds, target) {
  if (!recording) return
  if (target) await target.evaluate(el => el.scrollIntoView({ block: "center" }))
  const remaining = seconds * 1000 - (performance.now() - started)
  if (remaining > 0) await new Promise(resolve => setTimeout(resolve, remaining))
}
assert.equal(new URL(origin).hostname, "127.0.0.1")
async function capture(page, file) {
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  if (!dir) return
  await mkdir(dir, { recursive: true })
  await page.screenshot({ path: join(dir, file), fullPage: true })
}

const browser = await chromium.launch()
try {
  let page = await browser.newPage({ viewport: { width: 960, height: 780 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  if (recording) {
    // Start with a separate, signed-in context. Never record login, tokens or the opt-out URL.
    await page.getByRole("link", { name: "Broadcast drafts" }).waitFor()
    const storageState = await page.context().storageState()
    await page.close()
    const size = { width: 960, height: 780 }
    started = performance.now()
    page = await browser.newPage({ viewport: size, storageState, recordVideo: { dir: recording, size } })
    await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
    await page.goto(origin)
  }
  await capture(page, "workspace.png")
  await cue(4)
  await page.getByRole("link", { name: "Broadcast drafts" }).click()
  await page.getByLabel("Draft name").fill("December studio notes")
  await cue(7)
  await page.getByLabel("Topic key").fill("studio-notes")
  await cue(9)
  await page.getByRole("button", { name: "Create draft" }).click()
  await page.getByLabel("Subject", { exact: true }).fill("December studio notes")
  await cue(12)
  await page.getByLabel("Email format", { exact: true }).selectOption("studio_letter")
  await page.getByLabel("Message body (Markdown)").fill("## Hello {{ contact.name }},\n\nThe December edition includes the winter workshop timetable and new registration dates.\n\n- Winter workshops open on 14 December\n- Member registration opens on 16 December\n\nYour registration address is {{ contact.email }}.\n\nFieldwork Studio")
  await page.getByLabel("Sender", { exact: true }).selectOption({ label: "news@example.test" })
  await page.getByLabel("Scheduled time (UTC, optional)").fill(new Date(Date.now() - 60_000).toISOString().slice(0, 16))
  await page.getByLabel("Audience", { exact: true }).selectOption({ label: "Studio readers" })
  await cue(19)
  await page.getByRole("button", { name: "Save draft details" }).click()
  await page.getByRole("link", { name: "Preview saved email" }).waitFor()
  await capture(page, "editor.png")
  await cue(24, page.getByRole("link", { name: "Preview saved email" }))
  await page.getByRole("link", { name: "Preview saved email" }).click()
  await page.getByRole("link", { name: /Sample Birch/ }).click()
  const letter = page.frameLocator('iframe[title="Rendered studio letter"]')
  assert.ok((await page.locator(".letter-frame").boundingBox()).height >= 350)
  await letter.getByRole("heading", { name: "Hello Sample Birch," }).waitFor()
  assert.equal(await letter.getByRole("listitem").count(), 2)
  await capture(page, "studio-letter-desktop.png")
  await cue(35, page.locator(".letter-frame"))
  if (!recording) await page.setViewportSize({ width: 390, height: 780 })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.ok(await letter.locator("html").evaluate(el => el.scrollWidth <= el.clientWidth))
  await capture(page, "studio-letter-mobile.png")
  await page.getByRole("link", { name: "Plain text", exact: true }).click()
  const email = page.getByRole("article", { name: "Plain-text email" })
  await email.getByText(/Hello Sample Birch,/).waitFor()
  assert.ok((await email.innerText()).includes("Your registration address is birch@example.test."))
  await capture(page, "email-preview.png")
  await cue(42, email)
  if (!recording) await page.setViewportSize({ width: 390, height: 780 })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "email-preview-mobile.png")
  await page.getByRole("button", { name: "Send test to me" }).click()
  await page.getByRole("status").filter({ hasText: "Amazon SES accepted the test email" }).waitFor()
  await page.getByRole("article", { name: "Plain-text email" }).getByText(/Hello Sample Birch,/).waitFor()
  await cue(48, page.getByRole("status"))
  await page.getByRole("link", { name: /Back to broadcast/ }).click()
  await cue(52, page.getByRole("button", { name: "Submit for approval" }))
  await page.getByRole("button", { name: "Submit for approval" }).click()
  await page.getByText("Pending", { exact: true }).waitFor()
  await page.getByText(marketing ? "45 River Lane, Bay City" : /Local preparation only/).waitFor()
  if (!recording) await page.setViewportSize({ width: 390, height: 760 })
  assert.ok(await page.getByText(/The December edition includes/).isVisible())
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await capture(page, "submitted-mobile.png")
  await cue(59, page.getByRole("button", { name: "Approve broadcast" }))
  await page.getByRole("button", { name: "Approve broadcast" }).click()
  await page.getByText("Approved", { exact: true }).waitFor()

  const recipient = await browser.newPage()
  const url = new URL("/unsubscribe", origin)
  url.searchParams.set("token", process.env.RELAYMILL_BROWSER_UNSUBSCRIBE_TOKEN)
  await recipient.goto(url.href)
  await recipient.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await recipient.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  await cue(65, page.getByRole("button", { name: "Check frozen recipients" }))
  if (!recording) await page.setViewportSize({ width: 960, height: 780 })
  await page.getByRole("button", { name: "Check frozen recipients" }).click()
  await page.getByText("1 eligible · 1 blocked").waitFor()
  await capture(page, "approved-eligibility.png")
  await cue(71, page.getByText("1 eligible · 1 blocked"))
  await page.getByRole("button", { name: "Schedule broadcast" }).click()
  await page.getByText("1 suppressed · 0 claimed locally").waitFor()
  await cue(76, page.getByText("1 suppressed · 0 claimed locally"))
  assert.equal(process.env.RAILS_ENV, "test")
  const runWorker = () => promisify(execFile)("bin/rails", ["runner", "DispatchScheduledBroadcastsJob.perform_now"])
  const queue = name => promisify(execFile)("bin/rails", ["runner", name + '.set(queue: "marketing_test").perform_later'])
  const waitForReceipt = async text => {
    for (let i = 0; i < 40; i++) {
      await page.reload()
      if (await page.getByText(text).isVisible()) return
      await page.waitForTimeout(150)
    }
    throw new Error("Missing delivery receipt: " + text)
  }
  if (marketing) await queue("DispatchScheduledBroadcastsJob")
  else await Promise.all([runWorker(), runWorker()])
  await waitForReceipt("1 suppressed · 1 claimed locally")
  await capture(page, "due-time-checks.png")
  await cue(82, page.getByText("1 suppressed · 1 claimed locally"))
  if (marketing) {
    await queue("SubmitMarketingDeliveriesJob")
    await waitForReceipt("1 accepted by SES · 0 delivered · 0 failed")
    await capture(page, "marketing-acceptance.png")
    await cue(91, page.getByText("1 accepted by SES · 0 delivered · 0 failed"))
    if (!recording) {
      await page.setViewportSize({ width: 360, height: 780 })
      const report = page.locator("#delivery-report")
      await report.getByText("Recipient results", { exact: true }).click()
      await report.getByText(/Unsubscribed ·/).waitFor()
      await report.getByText(/Local result · Accepted by SES/).waitFor()
      assert.equal(await report.getByRole("article").count(), 2)
      assert.doesNotMatch(await report.innerText(), /@example|synthetic-marketing/)
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true)
      assert.equal(await page.locator(".identity-row dt").evaluateAll(labels => labels.every(label =>
        label.getBoundingClientRect().bottom <= label.nextElementSibling.getBoundingClientRect().top)), true)
      await capture(page, "recipient-results-mobile.png")
      await report.getByRole("link", { name: "Show only accepted without feedback" }).click()
      await report.getByText("Showing accepted submissions without delivery feedback.").waitFor()
      assert.equal(await report.getByRole("article").count(), 1)
      assert.equal(await report.getByRole("button").count(), 0)
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth), true)
      await report.getByRole("link", { name: "All results" }).click()
      await report.locator("details:not([open])").waitFor({ state: "attached" })
    }
  } else {
    assert.equal(await page.getByText("Recipient results", { exact: true }).count(), 0)
  }
  if (!recording) {
    await page.setViewportSize({ width: 360, height: 780 })
    await page.getByRole("link", { name: "December studio notes", exact: true }).click()
    const summary = page.getByRole("region", { name: marketing ? "Delivery summary" : "Local preparation" })
    await summary.getByText("2 contacts in the approved audience").waitFor()
    assert.equal(await page.getByText("No recipients on this page.").count(), 0)
    assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true)
    assert.doesNotMatch(await summary.innerText(), /@example|synthetic-marketing/)
    if (marketing) {
      await page.getByText(/Email broadcast · Submission complete/).waitFor()
      assert.deepEqual(await summary.locator("dd").allTextContents(), ["1", "0", "0", "0", "0", "1"])
      await capture(page, "broadcast-summary-mobile.png")
      await summary.getByRole("link", { name: "1 suppressed" }).click()
      await page.getByText("Showing suppressed recipients.").waitFor()
      assert.equal(await page.locator("#delivery-report article").count(), 1)
      await page.locator("#delivery-report article").getByText(/Unsubscribed ·/).waitFor()
    } else {
      assert.doesNotMatch(await summary.innerText(), /Accepted by SES|Delivered/)
      await summary.getByRole("link", { name: "View preparation details" }).click()
    }
  }
  await page.getByRole("button", { name: "Revoke approval" }).click()
  await page.getByText("Revoked", { exact: true }).waitFor()
  assert.equal(await page.getByRole("button", { name: "Check frozen recipients" }).count(), 0)
  if (recording) {
    const video = page.video()
    await page.close()
    await video.saveAs(join(recording, "walkthrough.webm"))
    await video.delete()
  }
  console.log("Chromium " + browser.version() + (marketing ? " verified one suppression and one simulated SES acceptance via Solid Queue" : " verified one suppression and one local claim under competing workers") + ", then revoked approval")
} finally {
  await browser.close()
}
