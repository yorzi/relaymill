import assert from "node:assert/strict"
import { execFileSync } from "node:child_process"
import { chromium } from "playwright"

assert.equal(process.env.RAILS_ENV, "test")
const { body, headers } = JSON.parse(execFileSync("bundle", [
  "exec", "bin/rails", "runner", "test/support/studio_letter_layout.rb"
], { encoding: "utf8" }))
const unsubscribe = headers.find(header => header.name === "List-Unsubscribe").value.slice(1, -1)
assert.equal(new URL(unsubscribe).origin, "https://example.test")
const address = "Studio " + "A".repeat(155)
for (const text of [address, "reader@example.test", "工作记录", "Unsubscribe: " + unsubscribe]) {
  assert(body.text.data.includes(text))
}

const browser = await chromium.launch()
try {
  const page = await browser.newPage({ offline: true, javaScriptEnabled: false, serviceWorkers: "block" })
  const requests = []
  page.on("request", request => requests.push(request.resourceType()))
  await page.setContent(body.html.data)
  // Also check a viewer which keeps inline styles but strips the style sheets.
  for (const mode of ["full", "inline only"]) {
    if (mode === "inline only") await page.locator("style").evaluateAll(nodes => nodes.forEach(node => node.remove()))
    const optOut = page.getByRole("link", { name: "Unsubscribe", exact: true })
    assert.equal(await optOut.getAttribute("href"), unsubscribe)
    assert.equal(await page.locator("pre code").textContent(), 'sample = "' + "x".repeat(120) + '"\n  keep indentation\n')
    assert((await page.locator("body").innerText()).includes(address))
    for (const width of [320, 390, 600, 1024]) {
      await page.setViewportSize({ width, height: 720 })
      const overflow = await page.evaluate(() => [document.documentElement, ...document.querySelectorAll("table, pre, p")]
        .filter(node => node.scrollWidth > node.clientWidth + 1)
        .map(node => [node.tagName, node.scrollWidth, node.clientWidth]))
      assert.deepEqual(overflow, [], mode + " at " + width + "px")
      const bounds = await optOut.boundingBox()
      assert(bounds && bounds.x >= 0 && bounds.x + bounds.width <= width)
    }
    console.log("PASS " + mode + " · 320/390/600/1024 · code, address and unsubscribe link")
  }
  assert.deepEqual(requests, [])
} finally {
  await browser.close()
}
