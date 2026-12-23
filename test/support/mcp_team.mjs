import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"

// Keep synthetic logins in the parent pipe. No trace or screenshot.
let browser
async function exercise() {
  const [origin, target, author, reviewer] = JSON.parse(readFileSync(0, "utf8"))
  assert.match(origin, /^http:\/\/127\.0\.0\.1:\d+$/)
  browser = await chromium.launch({ timeout: 10000 })
  let external = 0
  const login = async ([email, password], width) => {
    const page = await browser.newPage({ serviceWorkers: "block", viewport: { width, height: 840 } })
    page.setDefaultTimeout(8000)
    await page.route("**/*", route => {
      if (new URL(route.request().url()).origin === origin) return route.continue()
      external++
      return route.abort()
    })
    await page.goto(origin)
    await page.getByLabel("Email", { exact: true }).fill(email)
    await page.getByLabel("Password").fill(password)
    await page.getByRole("button", { name: "Sign in" }).press("Enter")
    return page
  }

  if (!reviewer) {
    const page = await login(author, 320)
    await page.getByRole("link", { name: "Broadcast drafts", exact: true }).press("Enter")
    await page.getByRole("link", { name: "Winter", exact: true }).press("Enter")
    const guide = page.locator('#mcp-broadcast-reference[data-operation="submit"]')
    const ids = guide.locator('code[dir="ltr"]')
    const prompt = page.locator("#mcp-save-first")
    await guide.waitFor()
    let writes = 0
    page.on("request", request => { if (request.method() !== "GET") writes++ })
    assert(await ids.isHidden() && await prompt.isHidden())
    await guide.locator("summary").press("Enter")
    await ids.waitFor()
    assert.deepEqual(JSON.parse(await ids.innerText()), target)
    assert.equal(await guide.locator("[data-require-confirmation]").count(), 1)
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await page.getByLabel("Subject", { exact: true }).fill("Unsaved change")
    await prompt.waitFor()
    assert(await guide.isHidden())
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await page.goto(page.url())
    await guide.waitFor()
    assert.equal(await page.getByLabel("Subject", { exact: true }).inputValue(), "Studio")
    assert(await prompt.isHidden())
    assert.equal(writes, 0)
    assert.equal(external, 0)
    return
  }

  const id = target
  assert(Number.isSafeInteger(id))
  assert.notEqual(author[0], reviewer[0])
  const request = "Winter · Request #" + id
  const open = async (credentials, width, chinese) => {
    const page = await login(credentials, width)
    await page.getByRole("link", { name: chinese ? "审批请求" : "Approval requests", exact: true }).press("Enter")
    const title = chinese ? "Winter · 审批单 #" + id : request
    await page.getByRole("link", { name: title, exact: true }).press("Enter")
    await page.locator(".approval-version").getByText(chinese ? "待审批" : "Pending", { exact: true }).waitFor()
    assert.equal(await page.locator("html").getAttribute("lang"), chinese ? "zh-CN" : "en")
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    return page
  }

  const first = await open(author, 1280, false)
  assert.equal(await first.getByRole("button", { name: /^(Approve|Reject) broadcast$/ }).count(), 0)
  const second = await open(reviewer, 390, true)
  assert.notEqual(first.context(), second.context())
  assert.equal(first.url(), second.url())
  for (const page of [first, second]) assert.equal(await page.locator("#mcp-broadcast-reference").count(), 0)
  assert.equal(await first.locator(".message-preview summary").innerText(), "Submitted source")
  assert.equal(await second.locator(".message-preview summary").innerText(), "邮件预览")
  assert.equal(await second.locator(".approval-scope").innerText(), "1 位联系人 · notes · 仅在本地准备")
  assert.equal(await second.locator(".submitted-body").innerText(), "Synthetic copy")
  assert.equal(await second.getByRole("button", { name: "拒绝广播" }).count(), 1)
  await second.getByRole("button", { name: "批准广播" }).press("Enter")
  await second.locator(".approval-version").getByText("已批准", { exact: true }).waitFor()
  assert.equal(await second.getByRole("button", { name: "安排发送" }).count(), 0)
  await second.locator(".guide-warning").filter({ hasText: /停发期间/ }).waitFor()
  await first.reload()
  await first.getByText("Approved", { exact: true }).waitFor()
  for (const page of [first, second]) assert.equal(await page.locator("#mcp-broadcast-reference").count(), 0)
  await first.getByRole("link", { name: "Approval requests", exact: true }).press("Enter")
  await first.locator(".review-views a[aria-current=page]").filter({ hasText: /^Review history$/ }).waitFor()
  const row = first.locator("li").filter({ has: first.getByRole("link", { name: request, exact: true }) })
  await row.getByText("Approved", { exact: true }).waitFor()
  assert.equal(await first.locator(".workspace-reviews li").count(), 1)
  assert.equal(external, 0)
}

try {
  await exercise()
  console.log("ok")
} catch {
  process.exitCode = 1
} finally {
  await browser?.close()
}
