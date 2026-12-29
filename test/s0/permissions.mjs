import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"
import { checkWidths, tabTo } from "./broadcast_checks.mjs"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const folder = process.env.RELAYMILL_SCREENSHOT_DIR
assert.equal(new URL(origin).hostname, "127.0.0.1")
assert.equal(process.env.RAILS_ENV, "test")
const rejected = []
function localOnly(route) {
  if (new URL(route.request().url()).origin === origin) return route.continue()
  rejected.push(route.request().method())
  return route.abort()
}
const browser = await chromium.launch()
try {
  const context = await browser.newContext({ viewport: { width: 360, height: 800 } })
  context.setDefaultTimeout(6000)
  await context.route("**/*", localOnly)
  const page = await context.newPage()
  const enter = (name, role = "button") => page.getByRole(role, { name, exact: true }).press("Enter")
  const fill = (label, value) => page.getByLabel(label, { exact: true }).fill(value)
  const jump = async (label, target) => {
    const requests = []
    const watch = request => requests.push(request.method())
    const shortcut = page.locator("#permission-links").getByRole("link", { name: label, exact: true })
    assert.equal(await shortcut.getAttribute("href"), target)
    page.on("request", watch)
    try {
      await shortcut.press("Enter")
      await page.locator(target + ":target:focus").waitFor()
      assert.deepEqual(requests, [])
    } finally {
      page.off("request", watch)
    }
  }
  const capture = async name => {
    assert.equal(await page.locator("html").getAttribute("lang"), "zh-CN")
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    if (folder) {
      await mkdir(folder, { recursive: true, mode: 0o700 })
      await page.screenshot({ path: join(folder, name + ".png"), fullPage: true })
    }
  }
  await page.goto(origin)
  await fill("Email", "operator@example.test")
  await fill("Password", process.env.RELAYMILL_BROWSER_PASSWORD)
  await enter("Sign in")
  await enter("联系人", "link")
  await enter("Sample reader", "link")
  await page.locator(".identity-row").filter({ hasText: "reader@example.test" }).getByRole("link", { name: "主题许可" }).press("Enter")
  await page.getByText("当前地址版本尚未记录订阅许可。").waitFor()
  const inputTime = offset => new Date(Date.now() + offset).toISOString().slice(0, 16)
  assert.equal(await page.locator('#permission-links a[href="#permission-drafts"]').count(), 0)
  await jump("登记许可", "#record-consent")
  await fill("主题标识", "product-updates")
  await jump("邮件退订", "#email-opt-out")
  assert.equal(await page.getByLabel("单个主题的标识", { exact: true }).inputValue(), "")
  await jump("登记许可", "#record-consent")
  assert.equal(await page.getByLabel("主题标识", { exact: true }).inputValue(), "product-updates")
  await fill("订阅来源", "试读申请")
  await fill("许可时间（UTC）", inputTime(-7200000))
  await enter("保存订阅许可")
  const add = page.getByRole("button", { name: "加入《产品周报》" })
  await add.waitFor()
  await jump("广播草稿", "#permission-drafts")
  const choose = page.getByRole("button", { name: "为《产品周报》指定此邮箱", exact: true })
  const contexts = new Set()
  for (const action of [add, choose]) {
    const [id, warning] = (await action.getAttribute("aria-describedby")).split(" ")
    assert.equal(warning, "audience-change")
    const details = page.locator("#" + id)
    contexts.add(id)
    assert.equal(await details.locator("code").innerText(), "product-updates")
    assert.equal(await details.locator("a").innerText(), "邮件广播 #" + id.split("-").at(-1))
    assert.equal((await details.innerText()).includes("不会把联系人加入分群"), action === choose)
  }
  assert.equal(contexts.size, 2)
  await checkWidths(page)
  await capture("draft-choices")
  const tracking = page.locator(".tracking-permission")
  await tracking.locator("summary").press("Enter")
  await fill("跟踪许可来源", "独立选项")
  await fill("跟踪许可时间（UTC）", inputTime(-3600000))
  await fill("事件保留截止时间（UTC）", inputTime(86400000))
  await tracking.getByRole("checkbox").press("Space")
  await capture("separate-consent")
  await enter("记录跟踪许可")
  await tracking.getByText(/已记录跟踪许可/).waitFor()

  const reader = await browser.newPage()
  await reader.route("**/*", localOnly)
  const link = new URL("/unsubscribe", origin)
  link.searchParams.set("token", process.env.RELAYMILL_BROWSER_UNSUBSCRIBE_TOKEN)
  await reader.goto(link.href)
  await reader.getByRole("button", { name: "Unsubscribe", exact: true }).click()
  await reader.getByRole("heading", { name: "You’re unsubscribed" }).waitFor()
  await reader.close()
  await page.reload()
  await page.getByText("已退订", { exact: true }).waitFor()
  await tracking.getByText(/当前主题状态禁止跟踪/).waitFor()
  assert.equal(await page.locator("#permission-drafts").count(), 0)
  assert.equal(await page.locator('#permission-links a[href="#permission-drafts"]').count(), 0)
  assert.equal(await choose.count(), 0)
  assert.equal(await add.count(), 0)
  await tracking.locator("summary").press("Enter")
  await capture("withdrawn")
  await enter("撤销跟踪许可")
  await tracking.getByText(/未开启/).waitFor()
  await page.getByText("已退订", { exact: true }).waitFor()
  assert.equal(await add.count(), 0)
  console.log("PASS Chinese 360 px separate consent, anonymous opt-out, blocked tracking and independent revocation")

  const permissions = page.url()
  const manual = page.locator("#email-opt-out")
  const review = async all => {
    await manual.getByLabel("退订范围").selectOption(all ? "all" : "topic")
    await fill("单个主题的标识", all ? "" : "events")
    await manual.getByLabel("请求来源").selectOption(all ? "support" : "phone")
    await enter("核对邮件退订")
    await page.getByRole("heading", { name: "核对邮件退订" }).waitFor()
    await page.getByText("Fieldwork Studio · Sample reader", { exact: true }).waitFor()
    await page.getByText(all ? "全部营销邮件" : "仅退订主题「events」", { exact: true }).waitFor()
    await page.getByText(all ? "客服工单" : "电话", { exact: true }).waitFor()
    assert.deepEqual(await page.locator("main bdi").allTextContents(), ["reader@example.test", "alternate@example.test"])
    assert.doesNotMatch(await page.locator("main").innerText(), /sample-reader|translation missing/i)
    assert.equal(await page.getByRole("checkbox").isChecked(), false)
  }
  await review(false)
  await enter("取消并返回主题许可", "link")
  await page.waitForURL(permissions)
  await manual.waitFor()
  assert.equal(await manual.locator("li").count(), 0)
  for (const all of [false, true]) {
    await review(all)
    await capture(all ? "confirm-all-email" : "confirm-email-topic")
    const checkbox = page.getByRole("checkbox")
    await tabTo(page, checkbox)
    await page.keyboard.press("Space")
    assert(await checkbox.isChecked())
    await tabTo(page, page.getByRole("button", { name: all ? "确认退订全部营销邮件" : "确认退订此主题", exact: true }))
    await page.keyboard.press("Enter")
    await page.waitForURL(permissions)
    await page.getByText("已登记邮件退订，相关邮件序列已停止。", { exact: true }).waitFor()
    await manual.locator("li").filter({ hasText: /events.*电话.*操作账号 #/s }).waitFor()
    assert.equal(await page.getByLabel("主题标识", { exact: true }).count(), all ? 0 : 1)
    assert.equal(await add.count(), 0)
  }
  await manual.locator("li").filter({ hasText: /全部营销邮件.*客服工单.*操作账号 #/s }).waitFor()
  assert.equal(await manual.locator("form").count(), 0)
  assert.equal(await page.locator("#permission-links").count(), 0)
  console.log("PASS email section shortcuts moved focus locally, preserved independent inputs and followed withdrawals")
  await enter("Sample reader", "link")
  await page.getByRole("heading", { name: "Sample reader", exact: true }).waitFor()
  const shared = page.getByRole("list", { name: "此联系人的所有邮箱", exact: true })
  assert.equal(await shared.count(), 2)
  for (const list of await shared.all()) {
    assert.deepEqual(await list.locator("code").allTextContents(), ["events", "product-updates"])
    assert.equal(await list.getByText("全部营销邮件", { exact: true }).count(), 1)
  }
  assert.equal(await page.locator(".topic-opt-outs").count(), 2)
  await capture("contact-withdrawals")
  assert.deepEqual(rejected, [])
  console.log("PASS Chinese keyboard opt-out review, cancel and return, one topic then all email across two addresses")
} finally {
  await browser.close()
}
