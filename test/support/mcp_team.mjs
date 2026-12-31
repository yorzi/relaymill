import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"
import { launchOptions } from "./mcp_launch.mjs"

// Keep synthetic logins in the parent pipe. No trace or screenshot.
let browser
async function exercise() {
  const [origin, target, actor, reviewer] = JSON.parse(readFileSync(0, "utf8"))
  const packaged = Object.hasOwn(target, "pin")
  if (packaged) assert(["approve", "revoke", "withdraw", "revisit"].includes(target.action))
  browser = await chromium.launch(launchOptions(origin, packaged ? [target.pin] : []))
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

  const savedSchedules = async page => {
    await page.getByText("You have no active tokens in this workspace.", { exact: true }).waitFor()
    assert.equal(await page.locator("#schedule-reminder").count(), 0)
    const link = page.getByRole("link", { name: "Review saved broadcast schedules", exact: true })
    assert.equal(await link.count(), 1)
    return link
  }

  if (target.action === "revisit") {
    const page = await login(actor, 320)
    const access = page.getByRole("link", { name: "MCP access", exact: true })
    await access.waitFor()
    let writes = 0
    page.on("request", request => { if (request.method() !== "GET") writes++ })
    await access.press("Enter")
    await (await savedSchedules(page)).press("Enter")
    const list = page.locator("#scheduled-broadcasts")
    await list.getByText("This workspace has no approved email broadcasts waiting to start.", { exact: true }).waitFor()
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await list.getByRole("link", { name: "Review history", exact: true }).press("Enter")
    await page.getByRole("link", { name: "Winter · Request #" + target.approval, exact: true }).press("Enter")
    await page.locator('[data-review-status="revoked"]').waitFor()
    assert(await page.locator('time[datetime="' + target.timestamp + '"]').isVisible())
    assert.equal(await page.getByRole("button", { name: "Revoke approval" }).count(), 0)
    assert.equal(writes, 0)
    assert.equal(external, 0)
    return
  }

  if (target.action === "revoke") {
    const page = await login(actor, 390)
    await page.getByRole("link", { name: "MCP access", exact: true }).press("Enter")
    const revoke = page.getByRole("button", { name: "Revoke token #" + target.grant, exact: true })
    await revoke.waitFor()
    assert.equal(await revoke.getAttribute("aria-describedby"), "schedule-reminder")
    const warning = "Revoking a token does not cancel existing schedules."
    assert((await page.locator("#schedule-reminder").innerText()).includes(warning))
    await revoke.press("Enter")
    const notice = page.getByRole("status").filter({ hasText: "Token #" + target.grant + " revoked." })
    await notice.waitFor()
    assert((await notice.innerText()).includes(warning))
    await page.getByText("You have no active tokens in this workspace.", { exact: true }).waitFor()
    // Earlier kits used the original link label for this same destination.
    const legacy = packaged && !target.reload
    const name = legacy ? /^(Review saved broadcast schedules|Review broadcasts waiting to start)$/ : "Review saved broadcast schedules"
    const schedules = notice.getByRole("link", { name })
    const href = await schedules.getAttribute("href")
    assert(href.endsWith("#scheduled-broadcasts"))
    if (legacy) {
      await schedules.press("Enter")
    } else {
      await page.reload()
      const saved = await savedSchedules(page)
      assert.equal(await saved.getAttribute("href"), href)
      await saved.press("Enter")
    }
    const list = page.locator("#scheduled-broadcasts")
    const request = list.getByRole("link", { name: "Request #" + target.approval, exact: true })
    await request.waitFor()
    assert.equal(await list.locator("li time").innerText(), target.timestamp.slice(0, 16).replace("T", " ") + " UTC")
    await request.press("Enter")
    await page.locator('[data-review-status="approved"]').waitFor()
    assert.equal(await page.locator('time[datetime="' + target.timestamp + '"]').count(), 1)
    assert.equal(await page.getByRole("button", { name: "Revoke approval" }).count(), 0)
    assert.equal(external, 0)
    return
  }

  if (target.action === "withdraw") {
    const page = await login(actor, 390)
    await page.getByRole("link", { name: "审批请求", exact: true }).press("Enter")
    await page.getByRole("link", { name: "审批历史", exact: true }).press("Enter")
    await page.getByRole("link", { name: "Winter · 审批单 #" + target.approval, exact: true }).press("Enter")
    await page.locator('[data-review-status="approved"]').waitFor()
    const time = page.locator('time[datetime="' + target.timestamp + '"]')
    assert(await time.isVisible())
    await page.getByRole("button", { name: "撤回批准", exact: true }).press("Enter")
    await page.locator('.approval-version [data-review-status="revoked"]').filter({ hasText: "已撤回" }).waitFor()
    assert(await time.isVisible())
    assert.equal(external, 0)
    return
  }

  if (!reviewer) {
    const page = await login(actor, 320)
    await page.getByRole("link", { name: "Email broadcasts", exact: true }).press("Enter")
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

  const author = actor
  const id = packaged ? target.approval : target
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
  // The workspace menu uses the same label for the default review queue.
  const history = first.getByRole("main").getByRole("link", { name: "Approval requests", exact: true })
  assert.equal(new URL(await history.getAttribute("href"), first.url()).searchParams.get("view"), "history")
  await history.press("Enter")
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
