import assert from "node:assert/strict"
import { chromium } from "playwright"
import { checkWidths } from "./broadcast_checks.mjs"

const origin = process.env.RELAYMILL_BROWSER_ORIGIN
assert.equal(new URL(origin).hostname, "127.0.0.1")
assert.equal(process.env.RELAYMILL_PAUSE_DISPATCH, "1")
const chinese = process.argv[2] === "--paused-draft-zh"
const text = (en, zh) => chinese ? zh : en
const readers = ["Alder", "Birch"]
const address = name => name.toLowerCase() + "@example.test"
const topic = "studio-notes"
const browser = await chromium.launch()
try {
  const page = await browser.newPage({ viewport: { width: chinese ? 360 : 1280, height: 800 } })
  page.setDefaultTimeout(6000)
  const external = []
  await page.route("**/*", route => {
    if (new URL(route.request().url()).origin === origin) return route.continue()
    external.push(route.request().method())
    return route.abort()
  })
  const link = name => page.getByRole("link", { name, exact: true }).press("Enter")
  const button = name => page.getByRole("button", { name, exact: true })
  const field = name => page.getByLabel(name, { exact: true })
  const contacts = text("Contacts", "联系人")
  const permissions = text("Topic permissions", "主题许可")
  const recorded = text("Permission recorded", "已记录许可")

  await page.goto(origin)
  await field("Email").fill("operator@example.test")
  await field("Password").fill(process.env.RELAYMILL_BROWSER_PASSWORD)
  await button("Sign in").click()
  if (chinese) await button("简体中文").press("Enter")
  await page.getByText(text("Dispatch is paused", "已暂停投递"), { exact: true }).waitFor()
  for (const name of readers) {
    await link(contacts)
    await field(text("Contact name (optional)", "联系人姓名（选填）")).fill(name)
    await field(text("Channel address or ID", "通道地址或账号 ID")).fill(address(name))
    await button(text("Create contact", "创建联系人")).click()
    await link(permissions)
    await field(text("Topic key", "主题标识")).fill(topic)
    await field(text("Consent source", "订阅来源")).fill("rehearsal")
    await field(text("Consent time (UTC)", "许可时间（UTC）")).fill(new Date(Date.now() - 120000).toISOString().slice(0, 16))
    await button(text("Save consent record", "保存订阅许可")).click()
    await page.getByText(recorded, { exact: true }).waitFor()
    await page.locator("#permission-drafts").waitFor()
    await link(text("Broadcast drafts", "广播草稿"))
    await page.locator("#permission-drafts:target:focus").waitFor()
    assert.equal(await page.locator("#permission-drafts form").count(), 0)
    if (name !== readers.at(-1)) await link(name)
  }
  await link(text("Email broadcasts", "邮件广播"))
  await field(text("Draft name", "草稿名称")).fill("December")
  const key = field(text("Topic key", "主题键"))
  assert.equal(await key.getAttribute("aria-describedby"), "broadcast-topic-help")
  assert.match(await page.locator("#broadcast-topic-help").innerText(), chinese ? /主题标识.*创建后不能修改/ : /Topic permissions.*cannot be changed/)
  await key.fill(topic)
  await button(text("Create draft", "创建草稿")).click()
  await page.locator("#choose-address").waitFor()
  const draft = new URL(page.url()).pathname
  const id = draft.split("/").at(-1)
  const reference = text("Email broadcast #", "邮件广播 #") + id
  assert.equal(await page.locator("#choose-address").innerText(), reference + " · " + topic)
  for (const name of readers) {
    await link(text("Choose a contact", "选择联系人"))
    await link(name)
    await link(permissions)
    const add = button(text("Add to December", "加入《December》"))
    assert.equal(await add.getAttribute("aria-describedby"), "draft-context-" + id + " audience-change")
    const context = page.locator("#draft-context-" + id)
    assert.equal(await context.getByRole("link", { name: reference, exact: true }).getAttribute("href"), draft)
    assert.equal(await context.locator("code").innerText(), topic)
    await checkWidths(page)
    await add.press("Enter")
    await page.locator(".recipient-review").filter({ hasText: address(name) }).getByText(recorded).waitFor()
  }
  const greeting = text("Hello ", "你好，")
  await field(text("Subject", "邮件标题")).fill("December notes")
  await field(text("Email format", "邮件格式")).selectOption({ label: text("Studio letter · HTML and plain text", "工作室信笺 · HTML 和纯文本") })
  await field(text("Message body (Markdown)", "邮件正文（Markdown）")).fill(greeting + "{{ contact.name }}")
  await button(text("Save draft details", "保存草稿")).click()
  await page.locator('input[name="broadcast[subject]"][value="December notes"]').waitFor()
  assert.equal(await field(text("Sender", "发件人")).inputValue(), "")
  assert.match(await page.locator("#draft-sender-help").innerText(), chinese ? /保存并预览.*邮件通道/ : /save and preview.*email channel/)
  assert(await button(text("Submit for approval", "提交审批")).isDisabled())
  await checkWidths(page)
  await link(text("Preview saved email", "预览已保存的邮件"))
  await page.locator(".identity-choice").first().waitFor()
  assert.equal(await page.locator(".identity-choice").count(), readers.length)
  for (const name of readers) {
    await page.locator(".identity-choice").filter({ hasText: address(name) }).press("Enter")
    await page.locator('.identity-choice[aria-current="true"]').getByText(address(name)).waitFor()
    // The preview also supports workspace examples outside the selected audience.
    assert.match(await page.locator("#preview-scope").innerText(), chinese ? /^此地址当前符合/ : /^Currently eligible/)
    await page.locator("article").getByText(address(name), { exact: true }).waitFor()
    await page.frameLocator(".letter-frame").getByText(greeting + name, { exact: true }).waitFor()
    await checkWidths(page)
    await link(text("Plain text", "纯文本"))
    assert.equal((await page.locator(".mail-body").innerText()).trim(), greeting + name)
    await link("HTML")
    await page.locator(".letter-frame").waitFor()
  }
  assert.deepEqual(external, [])
  console.log("Chromium", browser.version(), text("en", "zh-CN"), "paused draft, two consented addresses, HTML and plain text")
} finally {
  await browser.close()
}
