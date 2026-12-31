import assert from "node:assert/strict"
import { randomBytes } from "node:crypto"
import { mkdir } from "node:fs/promises"
import { join } from "node:path"
import { chromium } from "playwright"

const zh = process.argv.includes("--model-settings-zh")
const locale = zh ? "zh-CN" : "en"
const text = (en, cn) => zh ? cn : en
const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: 360, height: 800 } })
  page.setDefaultTimeout(6500)
  const errors = []
  page.on("console", message => {
    if (message.text().includes("Form responses must redirect")) errors.push("Turbo did not render the response")
  })
  page.on("pageerror", () => errors.push("page error"))
  await page.route("**/*", route => new URL(route.request().url()).origin === origin ? route.continue() : route.abort())
  await page.goto(origin)
  await page.getByLabel("Email", { exact: true }).fill("operator@example.test")
  await page.getByLabel("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await page.getByRole("button", { name: "Sign in" }).click()
  const title = text("Model settings", "模型设置")
  await page.getByRole("link", { name: title, exact: true }).click()
  await page.getByRole("heading", { name: title, level: 1 }).waitFor()
  assert.equal(await page.locator("html").getAttribute("lang"), locale)
  assert.equal(await page.title(), title + " · RelayMill")
  const settings = page.url()
  const openai = page.getByRole("region", { name: "OpenAI", exact: true })
  const anthropic = page.getByRole("region", { name: "Anthropic", exact: true })
  const model = panel => panel.getByLabel(text("Model ID", "模型 ID"), { exact: true })
  const key = panel => panel.getByLabel(text("API key", "API 密钥"), { exact: true })
  const button = (panel, en, cn) => panel.getByRole("button", { name: text(en, cn), exact: true })
  const keys = []
  for (const [panel, name, id] of [[openai, "OpenAI", "saved-first"], [anthropic, "Anthropic", "saved-second"]]) {
    await model(panel).fill(id)
    await page.keyboard.press("Tab")
    assert(await key(panel).evaluate(el => el === document.activeElement))
    keys.push(randomBytes(24).toString("hex"))
    await key(panel).fill(keys.at(-1))
    await page.keyboard.press("Tab")
    const save = button(panel, "Save " + name + " settings", "保存 " + name + " 设置")
    assert(await save.evaluate(el => el === document.activeElement))
    await page.keyboard.press("Enter")
    await panel.getByRole("status").waitFor()
    assert.equal(await key(panel).inputValue(), "")
    const html = await page.content()
    assert(!keys.some(value => html.includes(value)), "A synthetic key was echoed")
    assert.equal(await page.locator(".model-default").count(), 1)
  }
  await button(anthropic, "Use Anthropic by default", "将 Anthropic 设为默认").click()
  await anthropic.locator(".model-default").waitFor()
  assert.equal(await openai.locator(".model-default").count(), 0)
  assert.equal(await anthropic.getByRole("status").innerText(),
    text("Anthropic is now the default provider for this workspace.", "已将 Anthropic 设为工作区默认模型。"))
  const dir = process.env.RELAYMILL_SCREENSHOT_DIR
  for (const width of [360, 390, 1280]) {
    await page.setViewportSize({ width, height: 820 })
    const menu = page.locator('button[aria-controls="workspace-menu"]')
    await menu.waitFor({ state: width < 864 ? "visible" : "hidden" })
    assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth &&
      [...document.querySelectorAll('button:not([aria-controls="workspace-menu"][hidden]), input[type=submit]')]
        .every(el => el.scrollWidth <= el.clientWidth + 1 && el.clientHeight >= 42)))
    if (dir) {
      await mkdir(dir, { recursive: true })
      await page.screenshot({ path: join(dir, "models-" + locale + "-" + width + ".png"), fullPage: true })
    }
  }
  await model(openai).fill("unsaved-model")
  const checkResponse = page.waitForResponse(response => response.url().endsWith("/openai/check"))
  await button(openai, "Check saved OpenAI model", "检查 OpenAI 已保存的模型").click()
  const checked = await checkResponse
  assert.equal(checked.status(), 200)
  assert.match(checked.headers()["content-type"], /^text\/vnd\.turbo-stream\.html/)
  assert.deepEqual(errors, [])
  await openai.getByRole("status").waitFor()
  assert.match(await openai.getByRole("status").innerText(), zh ? /已从供应商/ : /returned metadata/)
  assert.equal(await openai.getByRole("status").locator("bdi").innerText(), "saved-first")
  assert.equal(await model(openai).inputValue(), "unsaved-model")
  assert.equal(await anthropic.getByRole("status").count(), 0)
  await button(anthropic, "Check saved Anthropic model", "检查 Anthropic 已保存的模型").click()
  await anthropic.getByRole("alert").waitFor()
  assert.match(await anthropic.getByRole("alert").innerText(), zh ? /请求上限/ : /rate limit/)
  assert.equal(await openai.getByRole("status").count(), 0)
  await page.goto(settings)
  await anthropic.locator(".model-default").waitFor()
  assert.equal(await model(openai).inputValue(), "saved-first")
  assert.equal(await page.locator("[role=alert], [role=status]").count(), 0)
  assert.deepEqual(errors, [])
  console.log("PASS " + locale + " keyboard saves, selected default, saved-only checks and scoped diagnostics at 360, 390 and 1280 px")
} finally {
  await browser.close()
}
