import assert from "node:assert/strict"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
const folder = process.env.RELAYMILL_SCREENSHOT_DIR
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 1280, height: 870 } })
  page.setDefaultTimeout(7000)
  const unexpected = []
  await page.route("**/*", route => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    unexpected.push(route.request().method())
    return route.abort()
  })
  const link = name => page.getByRole("link", { name, exact: true })
  const button = name => page.getByRole("button", { name, exact: true })
  const home = async (locale, label) => {
    await page.locator("html[lang='" + locale + "'] main.workspace-home").waitFor()
    await link(label).waitFor()
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    if (folder) {
      await mkdir(folder, { recursive: true })
      await page.screenshot({ path: join(folder, "workspace-" + locale + ".png"), fullPage: true })
    }
  }
  const heading = name => page.getByRole("heading", { name, exact: true }).waitFor()
  const receiptAdvice = async (language, account) => {
    const chinese = language === "zh-CN"
    const question = page.getByText(chinese ? "邮件发出去了吗？" : "Did the email go out?", { exact: true })
    await question.press("Enter")
    const answer = page.locator(".guide-faq details").filter({ has: question })
    const label = answer.locator("span[lang='" + account + "']")
    assert(await label.isVisible())
    assert.equal(await label.innerText(), account === "en" ? "Local preparation only" : "仅在本地准备")
    assert.match(await answer.innerText(), chinese ? /切勿重发[\s\S]+收件服务器/ : /Do not resend[\s\S]+mail server/)
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await question.press("Enter")
  }
  const check = async (locale, help, note) => {
    await page.locator("html[lang='" + locale + "'] main.workspace-guide").waitFor()
    const notice = page.locator("#guide-language")
    if (locale === "zh-CN") {
      assert.match(await notice.innerText(), /账号语言（英语）/)
    } else {
      assert.equal(await notice.count(), 0)
    }
    await receiptAdvice(locale, "en")
    const summary = page.getByText(help, { exact: true })
    await summary.press("Enter")
    const draft = page.locator("#guide-note")
    await draft.waitFor()
    assert.equal(await draft.inputValue(), note)
    assert.equal(await page.locator("main form, main button").count(), 0)
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    if (folder) {
      await mkdir(folder, { recursive: true })
      await page.screenshot({ path: join(folder, "guide-" + locale + ".png"), fullPage: true })
    }
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password", { exact: true }).fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  await page.getByText("Dispatch is paused", { exact: true }).waitFor()
  await home("en", "Broadcast guide and help")
  await page.locator(".workspace-skip").press("Enter")
  assert.ok(await page.locator("#workspace-content").evaluate(el => el === document.activeElement))
  await link("Broadcast guide and help").click()
  await check("en", "How do I ask for help?", "RelayMill · Administrator · No approval rights\nDispatch is paused\nTime (UTC)\nStep\nExpected result\nObserved result")
  await link("Check the email channel").click()
  await heading("Email channel")
  await page.goBack()
  await link("Check contacts").click()
  await heading("Contacts")
  await page.goBack()
  await link("Open email broadcasts").click()
  await page.getByLabel("Draft name").fill("First letter")
  await page.getByLabel("Topic key").fill("updates")
  await page.getByRole("button", { name: "Create draft" }).click()
  await heading("First letter")
  await link("Broadcast guide and help").click()
  await page.setViewportSize({ width: 360, height: 780 })
  await link("简体中文").press("Enter")
  await check("zh-CN", "怎么求助？", "RelayMill · 管理员 · 无审批权限\n已暂停投递\n时间（UTC）\n操作步骤\n预期结果\n实际结果")
  await link("返回工作区").click()
  await link("Broadcast guide and help").waitFor()
  await button("简体中文").press("Enter")
  await link("广播操作与帮助").waitFor()
  await page.reload()
  await home("zh-CN", "广播操作与帮助")
  await link("广播操作与帮助").press("Enter")
  await receiptAdvice("zh-CN", "zh-CN")
  await link("English").press("Enter")
  await receiptAdvice("en", "zh-CN")
  await link("Back to workspace").press("Enter")
  await link("广播操作与帮助").waitFor()
  console.log("PASS four account and guide language pairs, original approval label and receipt advice by keyboard")
  await button("显示连接详情").press("Enter")
  await page.getByText("已连接 RelayMill Core。", { exact: true }).waitFor()
  await button("收起连接详情").press("Enter")
  assert.equal(await button("显示连接详情").getAttribute("aria-expanded"), "false")
  await link("联系人").click()
  await heading("联系人")
  const menu = button("菜单")
  const directory = page.locator("#workspace-menu")
  await menu.press("Enter")
  assert.equal(await menu.getAttribute("aria-expanded"), "true")
  assert.equal(await directory.locator("[aria-current=page]").innerText(), "联系人")
  await directory.locator("[aria-current=page]").press("Escape")
  assert.equal(await menu.getAttribute("aria-expanded"), "false")
  assert.ok(await menu.evaluate(el => el === document.activeElement))
  await page.setViewportSize({ width: 1280, height: 870 })
  await directory.waitFor()
  assert.equal(await menu.isVisible(), false)
  await page.setViewportSize({ width: 360, height: 780 })
  await directory.waitFor({ state: "hidden" })
  console.log("PASS phone menu opens by keyboard, Escape restores focus and resize restores the desktop rail")
  await page.goBack()
  await button("English").press("Enter")
  await link("Broadcast guide and help").waitFor()
  assert.equal(await page.locator("html").getAttribute("lang"), "en")
  let workspacePrefetches = 0
  page.on("request", request => {
    if (request.headers()["x-sec-purpose"] === "prefetch" && new URL(request.url()).pathname.startsWith("/workspaces/")) {
      workspacePrefetches++
    }
  })
  const reviews = new URL(await link("Approval requests").getAttribute("href"), origin)
  reviews.search = "kind=broadcasts&view=history&inactive=1"
  await page.getByLabel("New workspace name", { exact: true }).fill("Second studio")
  // Exercise the hover window before switching. A late prefetch would run
  // with the next workspace selected and fail the original membership check.
  await link("Contacts").hover()
  await page.waitForTimeout(350)
  assert.equal(workspacePrefetches, 0, "unexpected workspace prefetch while changing workspace")
  await button("Create workspace").press("Enter")
  await heading("Second studio")
  await page.goto(reviews.href)
  await heading("Switch workspaces to open this link?")
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await link("Stay in the current workspace").press("Enter")
  await heading("Second studio")
  await button("简体中文").press("Enter")
  await link("审批请求").waitFor()
  await page.goto(reviews.href)
  await heading("切换工作区并打开链接？")
  await button("切换并打开").press("Enter")
  await page.locator("main #inactive-filter").waitFor()
  const final = new URL(page.url())
  assert.equal(final.pathname, reviews.pathname)
  assert.deepEqual(Object.fromEntries(final.searchParams), Object.fromEntries(reviews.searchParams))
  await page.goto(origin)
  await button("English").press("Enter")
  await link("Approval requests").waitFor()
  await button("Second studio").waitFor()
  console.log("PASS stayed in the current workspace, then confirmed in Chinese and retained the inactive history filter")
  assert.deepEqual(unexpected, [])
  console.log("PASS workspace language saved across reload, temporary guide language isolated, Chinese connection details and contacts, returned to English")
  console.log("PASS paused administrator, channel, contacts, draft, return, keyboard, en/1280, zh-CN/360, local-only note")
} finally {
  await browser.close()
}
