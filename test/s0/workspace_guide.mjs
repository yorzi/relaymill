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
  const check = async (locale, help, note) => {
    await page.locator("html[lang='" + locale + "'] main.workspace-guide").waitFor()
    const notice = page.locator("#guide-language")
    if (locale === "zh-CN") {
      assert.match(await notice.innerText(), /账号语言（英语）/)
    } else {
      assert.equal(await notice.count(), 0)
    }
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
  await link("Broadcast guide and help").click()
  await check("en", "How do I ask for help?", "RelayMill · Administrator · No approval rights\nDispatch is paused\nTime (UTC)\nStep\nExpected result\nObserved result")
  await link("Check the email channel").click()
  await heading("Email channel")
  await page.goBack()
  await link("Check contacts").click()
  await heading("Contacts")
  await page.goBack()
  await link("Open broadcast drafts").click()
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
  await button("显示连接详情").press("Enter")
  await page.getByText("已连接 RelayMill Core。", { exact: true }).waitFor()
  await button("收起连接详情").press("Enter")
  assert.equal(await button("显示连接详情").getAttribute("aria-expanded"), "false")
  await link("联系人").click()
  await heading("联系人")
  await page.goBack()
  await button("English").press("Enter")
  await link("Broadcast guide and help").waitFor()
  assert.equal(await page.locator("html").getAttribute("lang"), "en")
  assert.deepEqual(unexpected, [])
  console.log("PASS workspace language saved across reload, temporary guide language isolated, Chinese connection details and contacts, returned to English")
  console.log("PASS paused administrator, channel, contacts, draft, return, keyboard, en/1280, zh-CN/360, local-only note")
} finally {
  await browser.close()
}
