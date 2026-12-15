import assert from "node:assert/strict"
import { randomBytes } from "node:crypto"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { createInterface } from "node:readline"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const folder = process.env.RELAYMILL_SCREENSHOT_DIR
assert.equal(new URL(origin).hostname, "127.0.0.1")
assert.equal(process.env.RAILS_ENV, "test")
const input = createInterface({ input: process.stdin })
const responses = input[Symbol.asyncIterator]()
const receive = async () => (await responses.next()).value
const { token, invitation } = JSON.parse(await receive())
async function checkpoint(name) {
  process.stdout.write(name + "\n")
  assert.equal(await receive(), "ok")
}

const browser = await chromium.launch()
const rejected = []
async function session(width) {
  const page = await browser.newPage({ viewport: { width, height: width === 360 ? 640 : 820 } })
  page.setDefaultTimeout(7000)
  await page.route("**/*", route => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    rejected.push(route.request().method())
    return route.abort()
  })
  return page
}
const link = (page, name) => page.getByRole("link", { name, exact: true })
const click = (page, name) => page.getByRole("button", { name, exact: true }).click()
const fill = (page, label, value) => page.getByLabel(label, { exact: true }).fill(value)
const seen = (page, text) => page.getByText(text, { exact: true }).waitFor()
const past = () => new Date(Date.now() - 120_000).toISOString().slice(0, 16)
const secret = () => randomBytes(24).toString("hex")

async function capture(page, name) {
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  if (folder) {
    await mkdir(folder, { recursive: true })
    await page.screenshot({ path: join(folder, name + ".png"), fullPage: true })
  }
}

async function result(page, text) {
  for (let i = 0; i < 32; i++) {
    await page.reload()
    if ((await page.locator("#delivery-report").innerText()).includes(text)) return
    await page.waitForTimeout(150)
  }
  throw new Error("Expected report stage " + text)
}

try {
  const author = await session(1180)
  await author.goto(origin + "/bootstrap/new")
  await fill(author, "One-time setup credential", token)
  await fill(author, "Email", "operator@example.test")
  await fill(author, "Password (12 characters minimum)", secret())
  await fill(author, "First workspace name", "Letter room")
  await click(author, "Create operator and workspace")
  await link(author, "Email channel").click()
  await author.getByLabel("AWS region").selectOption("eu-west-1")
  await fill(author, "Sender email", "letters@example.test")
  await fill(author, "Access key ID", secret())
  await fill(author, "Secret access key", secret())
  await click(author, "Save email channel")
  await seen(author, "Email channel saved.")
  await checkpoint("channel")
  await link(author, "Letter room").click()
  await link(author, "Broadcast guide and help").click()
  await link(author, "Open broadcast drafts").click()
  await fill(author, "Draft name", "First bulletin")
  await fill(author, "Topic key", "updates")
  await click(author, "Create draft")
  await fill(author, "Subject", "Opening day")
  await fill(author, "Message body (Markdown)", "Hello {{ contact.name }}!")
  await author.getByLabel("Sender", { exact: true }).selectOption({ label: "letters@example.test" })
  await fill(author, "Scheduled time (UTC, optional)", past())
  await click(author, "Save draft details")
  // The preview link already exists on an empty draft. Wait for the response
  // to render the saved value before navigating to the contact directory.
  await author.locator('input[name="broadcast[subject]"][value="Opening day"]').waitFor()
  await link(author, "Choose a contact").click()
  await fill(author, "Contact name (optional)", "Rowan")
  await fill(author, "Channel address or ID", "reader@example.test")
  await click(author, "Create contact")
  await link(author, "Topic permissions").click()
  await seen(author, "No consent recorded for this address version.")
  await fill(author, "Topic key", "updates")
  await fill(author, "Consent source", "Synthetic form")
  await fill(author, "Consent time (UTC)", past())
  await click(author, "Save consent record")
  await click(author, "Add to First bulletin")
  await seen(author, "Permission recorded")
  await click(author, "Submit for approval")
  await seen(author, "Pending")
  assert.equal(await author.getByRole("button", { name: "Approve broadcast" }).count(), 0)
  await link(author, "Approval requests").click()
  await author.getByText(/No reviewer is assigned/).waitFor()
  await capture(author, "unassigned")

  const reviewer = await session(360)
  await reviewer.goto(origin)
  await link(reviewer, "Create an account").click()
  await reviewer.getByRole("heading", { name: "Create an account" }).waitFor()
  await fill(reviewer, "Email", "reviewer@example.test")
  await fill(reviewer, "Password (12 characters minimum)", secret())
  await fill(reviewer, "Invitation code", invitation)
  await click(reviewer, "Create account")
  await seen(reviewer, "Your workspaces")
  assert.equal(await link(reviewer, "Approval requests").count(), 0)
  await reviewer.getByRole("button", { name: "简体中文", exact: true }).press("Enter")
  await seen(reviewer, "你的工作区")
  assert.equal(await reviewer.locator("html").getAttribute("lang"), "zh-CN")
  assert.equal(await link(reviewer, "审批请求").count(), 0)
  await capture(reviewer, "workspace-empty-zh")
  await checkpoint("reviewer")
  await reviewer.reload()
  await click(reviewer, "Letter room")
  await link(reviewer, "审批请求").waitFor()
  assert.equal(await link(reviewer, "管理后台").count(), 0)
  await capture(reviewer, "workspace-reviewer-zh")
  await link(reviewer, "审批请求").press("Enter")
  await seen(reviewer, "1 项待审批")
  assert.doesNotMatch(await reviewer.locator("main").innerText(), /Rowan|example\.test|Opening day/)
  await capture(reviewer, "pending-zh")
  await link(reviewer, /First bulletin · 审批单/).press("Enter")
  await seen(reviewer, "Pending")
  const preview = reviewer.locator(".submitted-body")
  assert.equal((await preview.innerText()).trim(), "Hello Rowan!")
  assert((await preview.boundingBox()).y + 24 <= 640)
  await click(reviewer, "Approve broadcast")
  await seen(reviewer, "Approved")
  assert.equal(await reviewer.getByRole("button", { name: "Schedule broadcast" }).count(), 0)
  await link(reviewer, "审批请求").click()
  await seen(reviewer, "已批准")
  await capture(reviewer, "history-zh")
  await link(reviewer, "待审批").click()
  await seen(reviewer, "当前类型暂无待审批请求。")

  await author.reload()
  await seen(author, "No pending requests of this type.")
  await link(author, "Review history").click()
  await seen(author, "Approved")
  await capture(author, "history-en")
  await link(author, /First bulletin · Request/).click()
  await click(author, "Schedule broadcast")
  await seen(author, "Scheduled")
  await checkpoint("schedule")
  await result(author, "1 claimed locally")
  await checkpoint("submit")
  await result(author, "1 accepted without delivery feedback")
  await checkpoint("receipt")
  const target = new URL(await receive(), origin)
  assert.equal(target.origin, origin)
  assert.equal(target.pathname, "/unsubscribe")
  await result(author, "1 delivered")
  const reader = await session(360)
  await reader.goto(target.href)
  await click(reader, "Unsubscribe")
  await seen(reader, "You’re unsubscribed")
  await result(author, "1 unsubscribed through this broadcast")
  assert.match(await author.locator("#delivery-report").innerText(), /1 accepted by SES · 1 delivered · 0 failed/)
  await capture(author, "first-results")
  await author.setViewportSize({ width: 360, height: 640 })
  const report = author.locator("#delivery-report")
  await report.getByText("Recipient results", { exact: true }).click()
  await link(author, "Show only recipients with a delivery receipt").click()
  await report.getByText(/Showing recipients whose mail server accepted/).waitFor()
  assert.equal(new URL(author.url()).searchParams.get("results"), "delivered")
  await report.getByRole("link", { name: "Refresh report" }).click()
  await report.getByText("Report updated.", { exact: true }).waitFor()
  assert.equal(await report.locator("details[open] article").count(), 1)
  assert.match(await report.locator("article").innerText(), /SES notification · Delivered/)
  await capture(author, "delivered-receipt")
  await link(author, "Show only unsubscribed").click()
  await report.getByText(/Showing recipients who opted out/).waitFor()
  assert.equal(new URL(author.url()).searchParams.get("results"), "unsubscribed")
  assert.equal(await report.locator("details[open] article").count(), 1)
  assert(await author.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  assert.deepEqual(rejected, [])
} finally {
  input.close()
  await browser.close()
}
