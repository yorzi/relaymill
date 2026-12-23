import assert from "node:assert/strict"
import { checkToolPreview } from "../support/mcp_tool_preview.mjs"
import { chromium } from "playwright"
import { createHash, randomBytes } from "node:crypto"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { createServer } from "node:http"
import { once } from "node:events"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
let received, callback
const receiver = createServer((req, res) => {
  const target = new URL(req.url, callback)
  if (target.origin + target.pathname !== callback) return res.writeHead(404).end()
  received = target.searchParams
  res.writeHead(200, { "Content-Type": "text/plain", "Cache-Control": "no-store" }).end("Returned")
})
const browser = await chromium.launch()
let step = "registration"
try {
  const context = await browser.newContext()
  const page = await context.newPage()
  page.setDefaultTimeout(8000)
  receiver.listen(0, "127.0.0.1")
  await once(receiver, "listening")
  callback = "http://127.0.0.1:" + receiver.address().port + "/return"
  await page.route("**/*", route => {
    const url = new URL(route.request().url())
    if (url.origin === origin || url.origin + url.pathname === callback) return route.continue()
    return route.abort()
  })
  const scope = "mcp:read mcp:write"
  const response = await page.request.post(origin + "/oauth/register", {
    data: { client_name: "Studio Desktop · 本地工作台", redirect_uris: [callback], scope }
  })
  assert.equal(response.status(), 201)
  const { client_id } = await response.json()
  const state = randomBytes(24).toString("hex")
  const verifier = randomBytes(36).toString("base64url")
  const fields = new URLSearchParams({
    client_id, scope, state, resource: origin + "/mcp", redirect_uri: callback, response_type: "code",
    code_challenge_method: "S256", code_challenge: createHash("sha256").update(verifier).digest("base64url")
  })
  let workspace_id
  const authorize = origin + "/oauth/authorize?" + fields
  step = "login and return"
  await page.goto(authorize)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).press("Enter")
  const base = ["workspace_summary", "suggest_email_draft"]
  const submission = ["preview_broadcast_approval", "request_broadcast_approval"]
  const schedule = "schedule_broadcast"
  await page.getByRole("heading", { name: "Review MCP access" }).waitFor()
  step = "limited scope previews"
  for (const [requested, name] of [["mcp:read", base[0]], ["mcp:write", base[1]]]) {
    const limited = new URL(authorize)
    limited.searchParams.set("scope", requested)
    await page.goto(limited.href)
    await checkToolPreview(page, "en", [name])
    const boxes = page.getByRole("checkbox")
    assert.equal(await boxes.count(), requested === "mcp:read" ? 0 : 1)
    if (requested === "mcp:write") {
      await boxes.press("Space")
      await checkToolPreview(page, "en", [name, schedule])
      const workspace = page.getByRole("combobox")
      await workspace.press("ArrowDown")
      assert(!await boxes.isChecked())
      await checkToolPreview(page, "en", [name])
      assert.match(await page.locator("#workspace-change").innerText(), /choose.*again/i)
    }
  }
  await page.goto(authorize)
  assert.equal(received, undefined)
  console.log("PASS read and write previews stay within scope before consent")
  for (const [locale, title, label, decision] of [
    ["en", "Review MCP access", "Workspace", "Deny"],
    ["zh-CN", "确认 MCP 访问权限", "工作区", "允许访问 15 分钟"]
  ]) {
    step = locale + " superseded consent"
    const zh = locale === "zh-CN"
    const limits = await page.locator("#access-limits").innerText()
    assert.match(limits, zh ? /5 分钟内.*15 分钟/ : /5 minutes.*15 minutes/)
    await page.getByRole("combobox").press("ArrowDown")
    await page.getByRole("checkbox").first().press("Space")
    const replacement = await page.request.get(authorize, { maxRedirects: 0 })
    assert.equal(replacement.status(), 200)
    await replacement.dispose()
    const invalid = page.waitForResponse(response => response.request().method() === "POST" && response.status() === 400)
    await Promise.all([invalid, page.locator("button[value=allow]").press("Enter")])
    await page.getByRole("heading", { name: zh ? "此请求已失效" : "This request is no longer valid" }).waitFor()
    assert.match(await page.getByRole("alert").innerText(), zh ? /未新增授权/ : /No new access/)
    assert.match(await page.locator("main").innerText(), zh ? /从原应用重新发起连接/ : /from the original app/)
    assert.equal(await page.locator("form, main a, main button").count(), 0)
    assert.equal(received, undefined)
    for (const width of [320, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 800 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
    }
    console.log("PASS", locale, "old consent page stopped without a callback and explained how to reconnect at four widths")
    await page.goto(authorize)
    step = locale + " consent"
    await page.getByRole("heading", { name: title }).waitFor()
    assert.equal(await page.locator("html").getAttribute("lang"), locale)
    const select = page.getByLabel(label, { exact: true })
    assert.equal(await select.inputValue(), "")
    assert.equal(await page.locator("main li").count(), 2)
    const choices = page.getByRole("checkbox")
    assert.equal(await choices.count(), 2)
    assert.equal(await page.locator("input:checked").count(), 0)
    await checkToolPreview(page, locale, base)
    await choices.first().press("Space")
    await checkToolPreview(page, locale, [...base, ...submission])
    await choices.last().press("Space")
    await checkToolPreview(page, locale, [...base, ...submission, schedule])
    for (const width of [320, 390, 768, 1280]) {
      await page.setViewportSize({ width, height: 800 })
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
      const folder = process.env.RELAYMILL_SCREENSHOT_DIR
      if (folder) {
        await mkdir(folder, { recursive: true })
        await page.screenshot({ path: join(folder, "consent-" + locale + "-" + width + ".png"), fullPage: true })
      }
    }
    await choices.first().press("Space")
    await checkToolPreview(page, locale, [...base, schedule])
    await choices.last().press("Space")
    await checkToolPreview(page, locale, base)
    step = locale + " change workspace before consent"
    assert.equal(await select.locator("option").count(), 3)
    await select.press("ArrowDown")
    const first = await select.inputValue()
    assert(first)
    for (const box of [choices.first(), choices.last()]) await box.press("Space")
    await checkToolPreview(page, locale, [...base, ...submission, schedule])
    await select.press("ArrowDown")
    const second = await select.inputValue()
    assert(second && second !== first)
    step = locale + " clear optional choices after changing workspaces"
    assert.equal(await page.locator("input:checked").count(), 0)
    await checkToolPreview(page, locale, base)
    const notice = page.locator("#workspace-change")
    assert.equal(await notice.getAttribute("role"), "status")
    assert.match(await notice.innerText(), locale === "en" ? /choose.*again/i : /重新勾选/)
    await choices.last().press("Space")
    assert.equal((await notice.innerText()).trim(), "")
    await checkToolPreview(page, locale, [...base, schedule])
    await select.press("ArrowUp")
    assert.equal(await select.inputValue(), first)
    assert.equal(await page.locator("input:checked").count(), 0)
    await checkToolPreview(page, locale, base)
    await choices.first().press("Space")
    await select.press("ArrowUp")
    assert.equal(await select.inputValue(), "")
    assert.equal(await page.locator("input:checked").count(), 0)
    await checkToolPreview(page, locale, base)
    assert.equal(received, undefined)
    console.log("PASS", locale, "workspace changes cleared both optional choices and refreshed the tool list locally")
    step = locale + " consent decision"
    await select.focus()
    if (locale === "zh-CN") {
      await select.press("ArrowDown")
      const selected = await select.locator("option:checked").innerText()
      workspace_id = Number(selected.match(/ID (\d+)/)[1])
    }
    for (const [index, language] of ["zh-CN", "en"].entries()) {
      await page.keyboard.press("Tab")
      const box = choices.nth(index)
      assert(await box.evaluate(el => el === document.activeElement))
      if (locale === language) await page.keyboard.press("Space")
      assert.equal(await box.isChecked(), locale === language)
    }
    await page.keyboard.press("Tab")
    assert(await page.locator(".mcp-tool-preview summary").evaluate(el => el === document.activeElement))
    await checkToolPreview(page, locale, locale === "zh-CN" ? [...base, ...submission] : [...base, schedule])
    await page.keyboard.press("Tab")
    if (locale === "zh-CN") await page.keyboard.press("Tab")
    assert(await page.getByRole("button", { name: decision }).evaluate(el => el === document.activeElement))
    received = undefined
    await page.keyboard.press("Enter")
    step = locale + " callback"
    await page.getByText("Returned").waitFor()
    assert(received.get("state") === state && received.get("iss") === origin)
    if (locale === "en") {
      assert(received.get("error") === "access_denied" && !received.has("code"))
      step = "language change"
      await page.goto(origin)
      await page.getByRole("button", { name: "简体中文" }).press("Enter")
      await page.getByRole("link", { name: "MCP 访问" }).waitFor()
      received = undefined
      await page.goto(authorize)
    } else {
      assert(received.has("code") && !received.has("error"))
    }
  }
  step = "exchange"
  const exchanged = await fetch(origin + "/oauth/token", {
    method: "POST", redirect: "error",
    body: new URLSearchParams({
      client_id, grant_type: "authorization_code", code: received.get("code"), redirect_uri: callback,
      resource: origin + "/mcp", code_verifier: verifier
    })
  })
  assert.equal(exchanged.status, 200)
  const access = await exchanged.json()
  assert(access.access_token && access.scope === scope && !access.refresh_token)
  step = "application tools"
  const tool = async (name, values) => {
    const result = await fetch(origin + "/mcp", {
      method: "POST", redirect: "error",
      headers: {
        authorization: "Bearer " + access.access_token, accept: "application/json, text/event-stream",
        "content-type": "application/json", "mcp-protocol-version": "2025-11-25"
      },
      body: JSON.stringify({ jsonrpc: "2.0", id: 1, method: "tools/call", params: { name, arguments: { workspace_id, ...values } } })
    })
    assert.equal(result.status, 200)
    const value = (await result.json()).result
    assert(!value.isError)
    return JSON.parse(value.content[0].text)
  }
  assert.equal((await tool("workspace_summary", {})).broadcasts, 0)
  const proposal = await tool("suggest_email_draft", {
    request_id: "workshop", topic: "studio", subject: "冬季工作坊", body_markdown: "合成测试"
  })
  assert(Number.isInteger(proposal.proposal_id))
  assert.equal((await tool("workspace_summary", {})).broadcasts, 0)
  step = "suggestion before revocation"
  const drafts = await context.newPage()
  drafts.setDefaultTimeout(8000)
  await drafts.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await drafts.goto(origin)
  await drafts.getByRole("link", { name: "草稿建议", exact: true }).press("Enter")
  await drafts.getByRole("heading", { name: "冬季工作坊" }).waitFor()
  const save = drafts.getByRole("button", { name: "保存为草稿" })
  await save.waitFor()
  step = "member revocation"
  await page.goto(origin)
  await page.getByRole("link", { name: "MCP 访问" }).press("Enter")
  await page.getByText("Studio Desktop · 本地工作台").waitFor()
  assert.match(await page.locator("#mcp-native-access").innerText(), /本机回调地址.*15 分钟.*无需创建个人令牌/)
  await page.locator("li .mcp-operations").getByText(/提交给人工审批/).waitFor()
  assert.equal(await page.locator("li").getByText(/广播排期/).count(), 0)
  await page.getByText("可调用的工具（4）", { exact: true }).press("Enter")
  assert.deepEqual(await page.locator(".mcp-tools dt").allInnerTexts(), [
    "workspace_summary", "suggest_email_draft", "preview_broadcast_approval", "request_broadcast_approval"
  ])
  for (const width of [320, 390, 768, 1280]) {
    await page.setViewportSize({ width, height: 844 })
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  }
  console.log("PASS submission-only OAuth tool names fit four widths, scheduling absent")
  await page.getByRole("button", { name: /撤销令牌/ }).press("Enter")
  await page.getByText("你在此工作区暂无有效令牌。").waitFor()
  step = "stale suggestion after revocation"
  const conflict = drafts.waitForResponse(response => response.request().method() === "POST" && response.status() === 409)
  await Promise.all([conflict, save.press("Enter")])
  await drafts.getByRole("alert").filter({ hasText: "未保存草稿" }).waitFor()
  for (const width of [320, 390, 768, 1280]) {
    await drafts.setViewportSize({ width, height: 844 })
    assert(await drafts.evaluate(() => document.documentElement.scrollWidth <= innerWidth))
  }
  await drafts.goto(origin)
  await drafts.getByRole("link", { name: "草稿建议", exact: true }).press("Enter")
  await drafts.getByText(/原 MCP 授权/).waitFor()
  await drafts.getByRole("heading", { name: "冬季工作坊" }).waitFor()
  assert.equal(await save.count(), 0)
  assert.equal(await drafts.getByRole("button", { name: "丢弃" }).count(), 1)
  await drafts.close()
  console.log("PASS stale save reported a conflict, revoked suggestion remained readable and discardable at four widths")
  console.log("PASS S256 exchange, counts, personal suggestion with no broadcast, and Chinese revocation")
  console.log("PASS all four consent previews in English and Chinese, no approval tool")
  console.log("PASS bilingual consent, login return, four widths and keyboard denial and approval")
} catch (error) {
  // A failed navigation may include the sensitive callback URL.
  console.error("FAIL", step, error.name)
  process.exitCode = 1
} finally {
  receiver.close()
  await browser.close()
}
