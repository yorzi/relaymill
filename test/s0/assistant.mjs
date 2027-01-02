import assert from "node:assert/strict"
import { checkToolPreview } from "../support/mcp_tool_preview.mjs"
import { mkdir, readFile } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 390, height: 844 } })
  page.setDefaultTimeout(6000)
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  const click = name => page.getByRole("button", { name }).click()
  const expandTools = async (root, locale, scheduling) => {
    const tools = root.locator(".mcp-tools")
    const expected = scheduling ? ["workspace_summary", "suggest_email_draft", "schedule_broadcast"] : ["workspace_summary"]
    const summary = tools.locator("summary")
    assert.equal(await summary.innerText(), locale === "en" ? `Available tools (${expected.length})` : `可调用的工具（${expected.length}）`)
    assert(await tools.locator("dl").isHidden())
    await summary.press("Enter")
    await tools.locator("dl").waitFor()
    assert.deepEqual(await tools.locator("dt").allInnerTexts(), expected)
    assert.equal(await tools.locator("dd").count(), expected.length)
    assert.equal(await tools.locator("dd").first().innerText(), locale === "en"
      ? "Count contacts, segments and broadcasts" : "查看联系人、分群和广播数量")
  }
  const personalTimes = async (root, locale) => {
    const info = root.locator(".mcp-origin")
    await info.locator("time[datetime]").waitFor()
    assert.match(await info.innerText(), locale === "en" ? /Personal token · Issued / : /个人令牌 · 签发时间 /)
    const times = await root.locator("time").evaluateAll(items => items.map(time => time.dateTime))
    assert.equal(times.length, 2)
    assert(times.every(value => value.endsWith("Z")))
    assert(Date.parse(times[0]) < Date.parse(times[1]))
    return times
  }
  const issued = async (locale, scheduling) => {
    // Never capture a screenshot while the one-time value is visible.
    const details = page.locator(".mcp-issued")
    const times = await personalTimes(details, locale)
    assert.equal(await details.locator("bdi").innerText(), "Workspace")
    assert.equal(await details.locator(".not-granted").count(), scheduling ? 1 : 2)
    assert.equal(await details.locator(".granted").count(), scheduling ? 1 : 0)
    if (scheduling) await details.locator(".granted").filter({ hasText: /Granted · Schedule an approved/ }).waitFor()
    await expandTools(details, locale, scheduling)
    for (const width of [320, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 844 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    }
    await page.setViewportSize({ width: 390, height: 844 })
    return times
  }
  const accessList = async (locale, title, label, scheduling, times) => {
    await page.getByRole("heading", { name: title, exact: true }).waitFor()
    assert.equal(await page.locator("html").getAttribute("lang"), locale)
    assert.equal(await page.title(), title + " · RelayMill")
    assert.equal(await page.getByLabel(label).inputValue(), "read")
    assert.deepEqual(await personalTimes(page.locator("li"), locale), times)
    assert.equal(await page.locator("main code").count(), 0)
    const hint = await page.locator("#mcp-native-access").innerText()
    assert.match(hint, locale === "en" ? /OAuth is off on this instance/ : /此实例未启用 OAuth/)
    await expandTools(page.locator("li"), locale, scheduling)
    const skills = page.locator("#assistant-skills")
    const summary = skills.locator("summary")
    assert.match(await summary.innerText(), locale === "en" ? /Download assistant skills/ : /下载中英双语助手技能/)
    const links = skills.getByRole("link")
    assert.equal(await links.count(), 0)
    await summary.press("Enter")
    await page.setViewportSize({ width: 320, height: 844 })
    const names = ["relaymill-audience", "relaymill-draft", "relaymill-segment", "relaymill-recap"]
    assert.equal(await links.count(), names.length)
    for (const [i, name] of names.entries()) {
      const link = links.nth(i)
      assert.match(await link.innerText(), locale === "en" ? /^[A-Z]/ : /^\p{Script=Han}/u)
      assert.equal(await link.getAttribute("href"), new URL(page.url()).pathname + "/skills/" + name)
      const [download] = await Promise.all([page.waitForEvent("download"), link.press("Enter")])
      assert.equal(download.suggestedFilename(), "SKILL.md")
      const original = new URL("../../lib/relay_mill/skills/" + name + "/SKILL.md", import.meta.url)
      assert.deepEqual(await readFile(await download.path()), await readFile(original))
      await download.delete()
    }
    assert.equal(await page.getByLabel(label).inputValue(), "read")
    for (const width of [320, 768, 1280]) {
      await page.setViewportSize({ width, height: 844 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
      const folder = process.env.RELAYMILL_SCREENSHOT_DIR
      if (folder) {
        await mkdir(folder, { recursive: true })
        await page.screenshot({ path: join(folder, "access-" + locale + "-" + width + ".png"), fullPage: true })
      }
    }
    await page.setViewportSize({ width: 390, height: 844 })
  }
  const visit = async name => {
    await page.goto(origin)
    await page.getByRole("link", { name, exact: true }).click()
  }
  const checkSchedules = async (name, empty) => {
    const reminder = page.getByRole("status").locator("#schedule-reminder")
    await reminder.waitFor()
    assert.equal(await page.locator("#schedule-reminder").count(), 1)
    await page.setViewportSize({ width: 320, height: 844 })
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await reminder.getByRole("link", { name, exact: true }).press("Enter")
    await page.locator("#scheduled-broadcasts").getByText(empty, { exact: true }).waitFor()
    assert.equal(new URL(page.url()).hash, "#scheduled-broadcasts")
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    await page.setViewportSize({ width: 390, height: 844 })
  }
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await click("Sign in")
  await page.getByRole("link", { name: "MCP access" }).click()
  const choice = page.getByLabel("Token access")
  const submit = page.getByRole("checkbox", { name: /human approval/ })
  const schedule = page.getByRole("checkbox", { name: /Schedule an approved/ })
  await page.locator(".mcp-choices:disabled").waitFor()
  assert(await submit.isDisabled() && await schedule.isDisabled())
  const read = ["workspace_summary"]
  const write = [...read, "suggest_email_draft"]
  const review = ["preview_broadcast_approval", "request_broadcast_approval"]
  await checkToolPreview(page, "en", read)
  await choice.selectOption("write")
  assert(!await submit.isChecked() && !await schedule.isChecked())
  await checkToolPreview(page, "en", write)
  await submit.check()
  await checkToolPreview(page, "en", [...write, ...review])
  await schedule.check()
  await checkToolPreview(page, "en", [...write, ...review, "schedule_broadcast"])
  await choice.selectOption("read")
  assert(await submit.isDisabled() && !await submit.isChecked())
  assert(await schedule.isDisabled() && !await schedule.isChecked())
  await checkToolPreview(page, "en", read)
  await choice.selectOption("write")
  await schedule.focus()
  await page.keyboard.press("Space")
  assert(!await submit.isChecked() && await schedule.isChecked())
  await checkToolPreview(page, "en", [...write, "schedule_broadcast"])
  const workspace_id = Number(new URL(page.url()).pathname.split("/")[2])
  await click("Create token")
  const writerTimes = await issued("en", true)
  const bearer = await page.locator("code").innerText()
  const call = async (name, args) => {
    const response = await fetch(origin + "/mcp", {
      method: "POST", headers: { Authorization: "Bearer " + bearer, Accept: "application/json, text/event-stream",
        "MCP-Protocol-Version": "2025-11-25", "Content-Type": "application/json" },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: { workspace_id, ...args } } })
    })
    assert.equal(response.status, 200)
    return JSON.parse((await response.json()).result.content[0].text)
  }
  assert.equal((await call("workspace_summary")).broadcasts, 0)
  const args = { topic: "notes", subject: "First issue", body_markdown: "Hello readers", request_id: "one" }
  assert.ok((await call("suggest_email_draft", args)).proposal_id)
  assert.equal((await call("workspace_summary")).broadcasts, 0)
  await visit("Draft suggestions")
  await page.getByText("First issue", { exact: true }).waitFor()
  await click("Save as draft")
  await page.getByLabel("Subject", { exact: true }).waitFor()
  assert.equal((await call("workspace_summary")).broadcasts, 1)
  await visit("MCP access")
  await accessList("en", "MCP access", "Token access", true, writerTimes)
  await page.locator("li").getByText(/Schedule an approved/).waitFor()
  assert.equal(await page.locator("li").getByText(/human approval/).count(), 0)
  assert.equal(await page.getByRole("button", { name: /Revoke token/ }).getAttribute("aria-describedby"), "schedule-reminder")
  await click(/Revoke token/)
  await page.getByRole("status").filter({ hasText: /revoked/ }).waitFor()
  await checkSchedules("Review saved broadcast schedules", "This workspace has no approved email broadcasts waiting to start.")
  await page.goto(origin)
  await page.getByRole("button", { name: "简体中文" }).press("Enter")
  await page.getByRole("link", { name: "MCP 访问" }).press("Enter")
  await page.getByText("你在此工作区暂无有效令牌。").waitFor()
  const access = page.getByLabel("令牌权限")
  assert.equal(await access.inputValue(), "read")
  await access.focus()
  await page.keyboard.press("Tab")
  assert(await page.locator(".mcp-tool-preview summary").evaluate(el => el === document.activeElement))
  await checkToolPreview(page, "zh-CN", read)
  await page.keyboard.press("Tab")
  assert.equal(await page.getByRole("button", { name: "创建令牌" }).evaluate(el => el === document.activeElement), true)
  await page.keyboard.press("Enter")
  await page.getByRole("heading", { name: "请立即保存令牌" }).waitFor()
  const readerTimes = await issued("zh-CN", false)
  assert.equal(await page.locator("html").getAttribute("lang"), "zh-CN")
  assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await page.getByRole("link", { name: "返回 MCP 访问" }).press("Enter")
  await accessList("zh-CN", "MCP 访问", "令牌权限", false, readerTimes)
  await page.getByText(/仅查看数量/).waitFor()
  const schedules = page.getByRole("link", { name: "核对已保存的广播排期", exact: true })
  assert.equal(await schedules.count(), 1)
  assert.equal(await page.locator("#schedule-reminder").count(), 0)
  await page.getByRole("button", { name: /撤销令牌/ }).press("Enter")
  await page.getByRole("status").filter({ hasText: /已撤销/ }).waitFor()
  await page.getByText("你在此工作区暂无有效令牌。").waitFor()
  assert.equal(await page.locator("#schedule-reminder").count(), 0)
  await schedules.press("Enter")
  await page.locator("#scheduled-broadcasts").getByRole("link", { name: "审批历史", exact: true }).press("Enter")
  await page.getByRole("link", { name: "审批历史", exact: true }).and(page.locator('[aria-current="page"]')).waitFor()
  await visit("MCP 访问")
  await access.selectOption("write")
  await page.getByRole("checkbox", { name: /按已保存的时间/ }).press("Space")
  await page.getByRole("button", { name: "创建令牌" }).press("Enter")
  await page.getByRole("heading", { name: "请立即保存令牌" }).waitFor()
  await page.getByRole("link", { name: "返回 MCP 访问" }).press("Enter")
  await page.getByRole("button", { name: /撤销令牌/ }).press("Enter")
  await checkSchedules("核对已保存的广播排期", "本工作区暂无已审批且等待执行的邮件广播。")
  console.log("PASS both schedule revocations linked to the workspace queue at 320 px, read-only access kept the history route without a warning")
  console.log("PASS bilingual access list at three widths and Chinese keyboard return to an empty list")
  console.log("PASS personal preview clears both operations on read-only and matches issued tools")
  console.log("PASS personal token source and both UTC times matched the active list in English and Chinese")
  console.log("PASS English schedule-only and Chinese read-only token summaries at four widths")
  console.log("PASS keyboard tool lists on issuance and return, with only effective methods in each language")
  await page.goto(origin)
  await page.getByRole("button", { name: "English" }).press("Enter")
  await page.getByRole("link", { name: "Draft suggestions" }).waitFor()
  await visit("Draft suggestions")
  await page.getByLabel("Topic key").fill("studio")
  await page.getByLabel("Language").selectOption("zh-CN")
  await page.getByLabel("Facts to send").fill("冬季工作坊 12 月 14 日开课")
  await click("Send brief and suggest copy")
  await page.getByRole("heading", { name: "冬季工作坊" }).waitFor()
  assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  await click("Save as draft")
  assert.equal(await page.getByLabel("Subject", { exact: true }).inputValue(), "冬季工作坊")
  console.log("Chromium " + browser.version() + " verified eight skill downloads, MCP suggestion, revocation and simulated Chinese draft review.")
} finally {
  await browser.close()
}
