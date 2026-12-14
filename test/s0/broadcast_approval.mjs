import assert from "node:assert/strict"
import { promisify } from "node:util"
import { execFile } from "node:child_process"
import { mkdir, readFile } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const retryCheck = process.argv.includes("--retry-delivery")
const marketing = retryCheck || process.argv.includes("--marketing")
const recording = !retryCheck && marketing && process.env.RELAYMILL_WALKTHROUGH_DIR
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

async function tabTo(page, locator) {
  await locator.waitFor()
  for (let step = 0; step < 20; step++) {
    if (await locator.evaluate(node => node === document.activeElement)) return
    await page.keyboard.press("Tab")
  }
  throw new Error("Control was not reachable by keyboard")
}

async function checkWidths(page) {
  const previous = page.viewportSize()
  for (const width of [360, 768, 1440]) {
    await page.setViewportSize({ width, height: 640 })
    assert.equal(await page.locator("h1").count(), 1)
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),
      "Page overflow at " + width + " px")
  }
  await page.setViewportSize(previous)
}

async function checkRefresh(page, panel) {
  const link = panel.getByRole("link", { name: "Refresh report" })
  const message = panel.locator(".report-message")
  const time = panel.locator(".report-refresh time")
  const url = new URL(await link.getAttribute("href"), origin)
  assert.equal(url.hash, "")
  const lastRead = await time.getAttribute("datetime")
  const lastResults = await panel.locator(".report-data").innerText()
  const location = page.url()
  let requests = 0
  const offline = Promise.withResolvers()
  const simulate = async route => {
    assert.equal(route.request().method(), "GET")
    requests++
    if (requests === 1) {
      await offline.promise
      return route.abort("internetdisconnected")
    }
    if (requests === 2) return route.fulfill({ status: 503, body: "Unavailable" })
    if (requests === 3) return route.fulfill({ contentType: "text/html", body: "<main>Missing report</main>" })
    return route.continue()
  }
  await page.route(url.href, simulate)
  try {
    await link.press("Enter")
    await message.getByText("Loading records…").waitFor()
    await page.keyboard.press("Enter")
    offline.resolve()
    for (let attempt = 1; attempt <= 3; attempt++) {
      if (attempt > 1) await link.press("Enter")
      await panel.locator(".report-message[data-error]").waitFor()
      assert.match(await message.innerText(), /Could not update report/)
      assert.equal(requests, attempt)
      assert.equal(await time.getAttribute("datetime"), lastRead)
      assert.equal(await panel.locator(".report-data").innerText(), lastResults)
    }
    await checkWidths(page)
    await capture(page, (await panel.getAttribute("id")) + "-retry.png")
    await link.press("Enter")
    await panel.getByText("Report updated.").waitFor()
    assert.equal(requests, 4)
    assert.equal(page.url(), location)
    assert.ok(await link.evaluate(node => document.activeElement === node))
    assert.equal(await panel.locator(".report-data").innerText(), lastResults)
  } finally {
    offline.resolve()
    await page.unroute(url.href, simulate)
  }
}

async function checkMobileReview(page) {
  await checkWidths(page)
  await page.setViewportSize({ width: 360, height: 640 })
  const scope = page.locator(".approval-scope")
  const message = page.locator(".message-preview")
  const summary = message.locator("summary")
  const approve = page.getByRole("button", { name: "Approve broadcast" })
  await page.evaluate(() => document.fonts.ready)
  assert.match(await scope.innerText(), /2 contacts · studio-notes/)
  assert.ok(await scope.evaluate(el => el.getBoundingClientRect().top >= 0 && el.getBoundingClientRect().bottom <= innerHeight))
  assert.equal(await message.evaluate(el => el.open), true)
  const body = message.locator(".submitted-body")
  assert.match(await body.innerText(), /hello sample alder/i)
  assert.doesNotMatch(await body.innerText(), /{{|## Hello/)
  assert.ok(await body.evaluate(el => {
    const range = document.createRange()
    const start = el.textContent.toLowerCase().indexOf("hello sample alder")
    range.setStart(el.firstChild, start)
    range.setEnd(el.firstChild, start + "hello sample alder".length)
    const firstLine = range.getClientRects()[0]
    return firstLine.top >= 0 && firstLine.bottom <= innerHeight
  }), "First line is below the initial viewport")
  assert.ok((await approve.boundingBox()).y > (await body.evaluate(el => el.getBoundingClientRect().bottom)))
  await capture(page, "submitted-mobile.png")
  await tabTo(page, summary)
  await page.keyboard.press("Enter")
  assert.equal(await body.isVisible(), false)
  await page.keyboard.press("Space")
  assert.equal(await body.isVisible(), true)
  await page.locator("html").evaluate(el => { el.style.fontSize = "200%" })
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.ok(await page.evaluate(() => document.documentElement.scrollHeight > innerHeight))
  await page.locator("html").evaluate(el => { el.style.removeProperty("font-size") })
  assert.equal(await page.getByRole("status").innerText(), "Pending")
  await tabTo(page, approve)
  await page.keyboard.press("Enter")
}

const browser = await chromium.launch()
try {
  let page = await browser.newPage({ viewport: { width: 960, height: 780 } })
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  if (!recording) await checkWidths(page)
  await tabTo(page, page.getByLabel("Email", { exact: true }))
  await page.keyboard.type("operator@example.test")
  await tabTo(page, page.getByLabel("Password"))
  await page.keyboard.type(process.env.RELAYMILL_BROWSER_PASSWORD)
  await tabTo(page, page.getByRole("button", { name: "Sign in" }))
  await page.keyboard.press("Enter")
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
  if (retryCheck) {
    await page.getByRole("link", { name: "Contacts", exact: true }).click()
    await page.getByRole("link", { name: "Sample Birch" }).click()
    await page.getByRole("link", { name: "Topic permissions" }).click()
    const block = page.locator(".tracking-permission")
    await block.locator("summary").press("Enter")
    await block.getByLabel("Tracking consent source").fill("Workshop signup preferences")
    const now = Date.now()
    await block.getByLabel("Tracking consent time (UTC)").fill(new Date(now - 3600000).toISOString().slice(0, 16))
    await block.getByLabel("Retain events until (UTC)").fill(new Date(now + 86400000).toISOString().slice(0, 16))
    await block.getByRole("checkbox").press("Space")
    await checkWidths(page)
    await block.getByRole("button", { name: "Record tracking consent" }).press("Enter")
    await block.getByText(/Consent recorded/).waitFor()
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
  await page.getByLabel("Message body (Markdown)").fill("## Hello {{ contact.name }},\n\nThe December edition includes the winter workshop timetable and new registration dates.\n\n- Winter workshops open on 14 December\n- Member registration opens on 16 December\n\nYour registration address is {{ contact.email }}.\n\nFieldwork Studio" + (retryCheck ? "\n\n[Workshop details](https://reader.example.test/dates)" : ""))
  await page.getByLabel("Sender", { exact: true }).selectOption({ label: "news@example.test" })
  await page.getByLabel("Scheduled time (UTC, optional)").fill(new Date(Date.now() - 60_000).toISOString().slice(0, 16))
  await page.getByLabel("Audience", { exact: true }).selectOption({ label: "Studio readers" })
  await cue(19)
  await page.getByRole("button", { name: "Save draft details" }).click()
  await page.getByRole("link", { name: "Preview saved email" }).waitFor()
  if (!recording) await checkWidths(page)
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
  assert.equal(await page.getByRole("button", { name: "Send test to me" }).count(), 0)
  await page.getByRole("link", { name: "Review my test copy" }).click()
  await page.getByRole("heading", { name: "[Test] December studio notes" }).waitFor()
  assert.match(await email.innerText(), /Hello Test reader,/)
  assert.match(await email.innerText(), /Your registration address is operator@example.test/)
  assert.doesNotMatch(await page.locator("main").innerText(), /Sample Birch|birch@example.test/)
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  if (!recording) {
    await capture(page, "test-copy-mobile.png")
    await page.getByRole("link", { name: "HTML", exact: true }).click()
    await letter.getByRole("heading", { name: "Hello Test reader," }).waitFor()
    await page.setViewportSize({ width: 1180, height: 820 })
    await capture(page, "test-copy-desktop.png")
    await page.getByRole("link", { name: "Plain text", exact: true }).click()
    await email.getByText(/Hello Test reader,/).waitFor()
  }
  await page.getByRole("button", { name: "Send test to me" }).click()
  await page.getByRole("status").filter({ hasText: "Amazon SES accepted the test email" }).waitFor()
  await email.getByText(/Hello Test reader,/).waitFor()
  await cue(48, page.getByRole("status"))
  await page.getByRole("link", { name: "Return to contact preview" }).click()
  await email.getByText(/Hello Sample Birch,/).waitFor()
  await page.getByRole("link", { name: /Back to broadcast/ }).click()
  await cue(52, page.getByRole("button", { name: "Submit for approval" }))
  await page.getByRole("button", { name: "Submit for approval" }).click()
  await page.getByText("Pending", { exact: true }).waitFor()
  await page.getByText(marketing ? "45 River Lane, Bay City" : /No marketing email will be sent/).waitFor()
  if (retryCheck) await page.getByText("Only with separate recipient consent").waitFor()
  assert.match(await page.locator(".submitted-body").innerText(), /The December edition includes/)
  if (recording) {
    await cue(59, page.getByRole("button", { name: "Approve broadcast" }))
    await page.getByRole("button", { name: "Approve broadcast" }).click()
  } else {
    await checkMobileReview(page)
  }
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
      if (marketing && !recording) {
        const refresh = page.getByRole("link", { name: "Refresh report" })
        const response = page.waitForResponse(res => res.request().resourceType() === "fetch" &&
          res.request().method() === "GET" && res.url() === page.url().split("#")[0])
        await refresh.press("Enter")
        assert.equal((await response).status(), 200)
        await page.locator(".report-refresh a:not([aria-disabled])").waitFor()
        await page.getByText("Report updated.").waitFor()
      } else {
        await page.reload()
      }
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
    if (retryCheck) {
      await waitForReceipt("0 accepted by SES · 0 delivered · 1 failed")
      await page.setViewportSize({ width: 360, height: 780 })
      const report = page.locator("#delivery-report")
      await report.getByText("Recipient results", { exact: true }).click()
      await report.getByRole("link", { name: "Show only failed" }).click()
      await report.getByText("Refusal · MessageRejected").waitFor()
      const confirm = report.getByRole("checkbox", { name: /I authorize one more attempt/ })
      const retry = report.getByRole("button", { name: "Retry this delivery" })
      await retry.click()
      assert.equal(await confirm.evaluate(input => input.validity.valueMissing), true)
      assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true)
      await capture(page, "retry-confirm.png")
      await confirm.press("Space")
      await retry.press("Enter")
      await report.getByText(/One new attempt recorded/).waitFor()
      await report.getByText(/Retry of #\d+ authorized by user #\d+/).waitFor()
      assert.equal(await report.locator(".attempt-history").count(), 2)
      assert.equal(await retry.count(), 0)
      await capture(page, "retry-result.png")
      await page.goto(page.url().split("?")[0].split("#")[0])
    }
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
      await checkRefresh(page, report)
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
      assert.deepEqual(await summary.locator("dd").allTextContents(), ["1", "0", "0", "0", "0", "0", "1"])
      if (retryCheck) {
        await summary.getByText("0 opened · 0 clicked").waitFor()
        const clickPath = await readFile(join(process.env.RELAYMILL_STORAGE_DIR, "measured-link"), "utf8")
        const target = new URL(clickPath, origin)
        assert.equal(target.origin, origin)
        assert.equal(target.pathname, "/mail/click")
        const visit = await recipient.request.get(target.href, { maxRedirects: 0,
          headers: { "Sec-Fetch-User": "?1", "Sec-Fetch-Mode": "navigate" } })
        assert.equal(visit.status(), 302)
        assert.equal(visit.headers().location, "https://reader.example.test/dates")
        await summary.getByRole("link", { name: "Refresh report" }).press("Enter")
        await summary.getByText("1 opened · 1 clicked").waitFor()
        await summary.getByText(/reader.example.test\/dates/).waitFor()
        await checkWidths(page)
        await capture(page, "engagement-mobile.png")
        console.log("Verified separate consent, tracked retry and one estimated reader with images blocked")
      }
      const path = await readFile(join(process.env.RELAYMILL_STORAGE_DIR, "accepted-link"), "utf8")
      const withdrawal = new URL(path, origin)
      assert.equal(withdrawal.origin, origin)
      assert.equal(withdrawal.pathname, "/unsubscribe")
      await recipient.goto(withdrawal.href)
      await recipient.getByRole("button", { name: "Unsubscribe", exact: true }).press("Enter")
      await recipient.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
      await recipient.close()
      await summary.getByRole("link", { name: "Refresh report" }).press("Enter")
      await summary.getByRole("link", { name: "1 unsubscribed" }).waitFor()
      assert.deepEqual(await summary.locator("dd").allTextContents(), ["1", "0", "0", "0", "1", "0", "1"])
      await capture(page, "broadcast-summary-mobile.png")
      await checkRefresh(page, summary)
      const plain = await browser.newPage({ javaScriptEnabled: false, storageState: await page.context().storageState() })
      await plain.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
      await plain.goto(page.url())
      const read = plain.waitForResponse(res => res.request().isNavigationRequest() && res.request().method() === "GET")
      await plain.getByRole("link", { name: "Refresh report" }).click()
      assert.equal((await read).status(), 200)
      await plain.getByText("2 contacts in the approved audience").waitFor()
      await plain.close()
      const expired = await browser.newPage({ storageState: await page.context().storageState() })
      await expired.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
      await expired.goto(page.url())
      await expired.context().clearCookies()
      await expired.getByRole("link", { name: "Refresh report" }).press("Enter")
      await expired.getByRole("button", { name: "Sign in" }).waitFor()
      assert.equal(await expired.locator(".delivery-summary").count(), 0)
      await expired.close()
      await summary.getByRole("link", { name: "1 unsubscribed" }).press("Enter")
      const report = page.locator("#delivery-report")
      await report.getByText(/Showing recipients who opted out/).waitFor()
      assert.equal(await report.getByRole("article").count(), 1)
      const withdrawn = report.locator(".attempt-history").filter({ hasText: "Unsubscribed through this message" })
      await withdrawn.getByText(/Local result · Accepted by SES/).waitFor()
      assert.equal(await withdrawn.count(), 1)
      assert.equal(await report.locator(".attempt-history").count(), retryCheck ? 2 : 1)
      assert.doesNotMatch(await report.innerText(), /@example|synthetic-marketing|token=/)
      await checkWidths(page)
      await capture(page, "unsubscribed-mobile.png")
      await report.getByRole("link", { name: "Show only suppressed" }).click()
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
  if (marketing && !recording) console.log("Verified message-specific opt-out, refreshed counts and separate suppression filter at 360 px")
  const outcome = retryCheck ? "one refusal and one authorized retry of the same delivery at 360 px" :
    marketing ? "one suppression and one simulated SES acceptance via Solid Queue" : "one suppression and one local claim under competing workers"
  console.log("Chromium " + browser.version() + " verified " + outcome + ", then revoked approval")
} finally {
  await browser.close()
}
