import assert from "node:assert/strict"
import { createInterface } from "node:readline"
import { checkRefresh, checkWidths } from "./broadcast_checks.mjs"

export async function checkLateReceipt(page, refresh, capture) {
  const report = page.locator("#delivery-report")
  const link = name => report.getByRole("link", { name, exact: true }).press("Enter")
  const input = createInterface({ input: process.stdin })
  const replies = input[Symbol.asyncIterator]()
  const notify = async (step, counts) => {
    process.stdout.write(step + "\n")
    assert.equal((await replies.next()).value, "ok")
    await refresh(counts)
    assert.equal(await report.getByText("1 distinct delivery attempted", { exact: true }).count(), 1)
    assert.match(await report.innerText(), /can overlap.*inbox placement or readership/)
    assert.equal(await report.locator("form").count(), 0)
    assert.doesNotMatch(await report.innerText(), /@example|msg-1|late-acceptance/)
  }

  try {
    await refresh("1 awaiting confirmation.")
    await page.setViewportSize({ width: 360, height: 780 })
    await page.getByRole("link", { name: "View delivery report" }).press("Enter")
    await page.locator("#delivery-report:focus").waitFor()
    await report.getByText(/0 unsubscribed through this broadcast/).waitFor()
    assert.equal(await report.locator("details.delivery-rows").evaluate(el => el.open), false)
    const skipped = "Check skipped recipients for earlier opt-outs"
    await link(skipped)
    await report.getByText(/Showing suppressed recipients/).waitFor()
    assert.equal(new URL(page.url()).searchParams.get("results"), "suppressed")
    assert.equal(await report.getByRole("link", { name: skipped }).count(), 0)
    const row = report.getByRole("article")
    assert.match(await row.innerText(), /Unsubscribed ·/)
    assert.equal(await report.locator(".attempt-history, form").count(), 0)
    await link("Show only unconfirmed")
    await report.getByText(/An attempt record does not prove/).waitFor()
    const history = row.locator(".attempt-history")
    const attempt = await history.locator("p").first().innerText()
    assert.match(attempt, /^Attempt #\d+ ·/)
    assert.match(await history.innerText(), /Local result · Inconclusive/)
    assert.equal(await report.locator("form").count(), 0)
    await checkRefresh(page, report, capture)

    // A tab left on a different restore checkpoint must also replace the page banner.
    await report.locator(".report-data").evaluate(node => {
      const note = document.createElement("p")
      note.className = "report-copy"
      node.prepend(note)
    })
    const refreshLink = report.locator(".report-refresh a")
    const target = new URL(await refreshLink.getAttribute("href"), page.url())
    await Promise.all([page.waitForURL(target.href), refreshLink.press("Enter")])
    await report.locator("details.delivery-rows[open]").waitFor()
    assert.equal(await report.locator(".report-copy").count(), 0)
    assert.equal(await history.locator("p").first().innerText(), attempt)

    await notify("wrong", "0 accepted by SES · 0 delivered · 0 failed")
    assert.equal(await history.locator("p").first().innerText(), attempt)
    assert.match(await row.innerText(), /Awaiting confirmation/)
    assert.equal(await report.locator(".delivery-rows > p.field-help").count(), 0)
    const accepted = "1 accepted by SES · 0 delivered · 0 failed"
    await notify("accept", accepted)
    await report.getByText("No matching results on this page.").waitFor()
    assert.equal(await row.count(), 0)
    const acceptedLink = "Show recipients accepted at least once"
    const note = await report.locator(".delivery-rows > p.field-help").innerText()
    assert.ok(note.includes(acceptedLink))
    assert.match(note, /original attempt number/)
    assert.match(note, /^Do not resend/)
    await checkWidths(page)
    await link(acceptedLink)
    await report.getByText(/Acceptance does not confirm delivery/).waitFor()
    assert.equal(await history.locator("p").first().innerText(), attempt)
    await notify("duplicate", accepted)
    assert.equal(await history.getByText(/SES notification · Accepted by SES/).count(), 1)
    await notify("deliver", "1 accepted by SES · 1 delivered · 0 failed")
    await link("Show only recipients with a delivery receipt")
    await report.getByText(/Showing recipients whose mail server accepted/).waitFor()
    assert.equal(await history.locator("p").first().innerText(), attempt)
    assert.match(await history.innerText(), /Local result · Inconclusive/)
    assert.equal(await history.getByText(/SES notification · Delivered/).count(), 1)
    assert.equal(await report.locator("form").count(), 0)
    await checkWidths(page)
  } finally {
    input.close()
  }
}
