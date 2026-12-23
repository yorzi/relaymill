import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { readFileSync } from "node:fs"
import { chromium } from "playwright"

assert.equal(process.env.RAILS_ENV, "test")
assert(process.argv.length === 2 || (process.argv.length === 3 && process.argv[2] === "--smtp"))
const received = process.argv[2] === "--smtp"
const { body, headers } = JSON.parse(received ? readFileSync(0, "utf8") : execFileSync("bundle", [
  "exec", "bin/rails", "runner", "test/support/studio_letter_layout.rb"
], { encoding: "utf8" }))
const unsubscribe = headers.find(header => header.name === "List-Unsubscribe").value.slice(1, -1)
assert.equal(new URL(unsubscribe).origin, received ? "https://studio.example.test" : "https://example.test")
const email = received ? "secondary@example.test" : "reader@example.test"
const address = "Studio " + "A".repeat(155)
for (const text of [address, email, "工作记录", "Unsubscribe: " + unsubscribe]) {
  assert(body.text.data.includes(text))
}

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ offline: true, javaScriptEnabled: false, serviceWorkers: "block" })
  const requests = []
  page.on("request", request => requests.push(request.resourceType()))
  await page.setContent(body.html.data)
  // The reading pane has its own width inside a desktop viewport. Like
  // the inline-only viewer, it keeps the body and drops the style sheets.
  for (const mode of ["full", "inline only", "reading pane"]) {
    const pane = mode === "reading pane"
    if (mode !== "full") await page.locator("style").evaluateAll(nodes => nodes.forEach(node => node.remove()))
    if (pane) {
      await page.evaluate(() => {
        const main = document.createElement("main")
        main.append(...document.body.childNodes)
        document.body.removeAttribute("style")
        document.body.append(main)
      })
    }
    const optOut = page.getByRole("link", { name: "Unsubscribe", exact: true })
    assert(await optOut.getAttribute("href") === unsubscribe)
    assert.equal(await page.locator("pre code").textContent(), 'sample = "' + "x".repeat(120) + '"\n  keep indentation\n')
    const content = await page.locator("body").innerText()
    assert(content.includes(address) && content.includes(email) && content.includes("工作记录"))
    const notes = page.getByRole("link", { name: "L".repeat(120), exact: true })
    const path = received ? "/notes?issue=7&lang=zh" : "/notes"
    assert.equal(await notes.getAttribute("href"), "https://example.test" + path)
    assert.equal(await page.locator("a[href]").count(), 2)
    for (const width of [320, 390, 600, 1024]) {
      await page.setViewportSize({ width: pane ? 1440 : width, height: 720 })
      if (pane) await page.locator("main").evaluate((node, size) => { node.style.width = size + "px" }, width)
      const overflow = await page.evaluate(() => [document.documentElement, ...document.querySelectorAll("main, table, pre, p")]
        .filter(node => node.scrollWidth > node.clientWidth + 1)
        .map(node => [node.tagName, node.scrollWidth, node.clientWidth]))
      assert.deepEqual(overflow, [], mode + " at " + width + "px")
      const left = pane ? (await page.locator("main").boundingBox()).x : 0
      const bounds = await optOut.boundingBox()
      assert(bounds && bounds.x >= left && bounds.x + bounds.width <= left + width)
    }
    await notes.focus()
    await page.keyboard.press("Tab")
    assert(await optOut.evaluate(node => document.activeElement === node))
    console.log("PASS " + mode + " · 320/390/600/1024 · code, address and unsubscribe link")
  }
  assert.deepEqual(requests, [])
} finally {
  await browser.close()
}
