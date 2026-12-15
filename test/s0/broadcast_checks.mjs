import assert from "node:assert/strict"

export async function tabTo(page, locator) {
  await locator.waitFor()
  for (let step = 0; step < 20; step++) {
    if (await locator.evaluate(node => node === document.activeElement)) return
    await page.keyboard.press("Tab")
  }
  throw new Error("Control was not reachable by keyboard")
}

export async function checkWidths(page) {
  const previous = page.viewportSize()
  for (const width of [360, 768, 1440]) {
    await page.setViewportSize({ width, height: 640 })
    assert.equal(await page.locator("h1").count(), 1)
    assert.ok(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth),
      "Page overflow at " + width + " px")
  }
  await page.setViewportSize(previous)
}

export async function checkRefresh(page, panel, capture, chinese = false) {
  const link = panel.getByRole("link", { name: chinese ? "刷新报告" : "Refresh report" })
  const message = panel.locator(".report-message")
  const time = panel.locator(".report-refresh time")
  const url = new URL(await link.getAttribute("href"), page.url())
  assert.equal(url.hash, "")
  const lastRead = await time.getAttribute("datetime")
  const lastResults = await panel.locator(".report-data").innerText()
  const location = page.url()
  let requests = 0
  const offline = Promise.withResolvers()
  const simulate = async route => {
    assert.equal(route.request().method(), "GET")
    requests++
    if (requests === 1) {
      await offline.promise
      return route.abort("internetdisconnected")
    }
    if (requests === 2) return route.fulfill({ status: 503, body: "Unavailable" })
    if (requests === 3) return route.fulfill({ contentType: "text/html", body: "<main>Missing report</main>" })
    return route.continue()
  }
  await page.route(url.href, simulate)
  try {
    await link.press("Enter")
    await message.getByText(chinese ? "正在读取记录…" : "Loading records…").waitFor()
    await page.keyboard.press("Enter")
    offline.resolve()
    for (let attempt = 1; attempt <= 3; attempt++) {
      if (attempt > 1) await link.press("Enter")
      await panel.locator(".report-message[data-error]").waitFor()
      assert.match(await message.innerText(), chinese ? /未能更新报告，仍显示上一次的结果/ : /Could not update report/)
      assert.equal(requests, attempt)
      assert.equal(await time.getAttribute("datetime"), lastRead)
      assert.equal(await panel.locator(".report-data").innerText(), lastResults)
    }
    await checkWidths(page)
    await capture(page, (await panel.getAttribute("id")) + "-retry.png")
    await link.press("Enter")
    await panel.getByText(chinese ? "报告已更新。" : "Report updated.").waitFor()
    assert.equal(requests, 4)
    assert.equal(page.url(), location)
    assert.ok(await link.evaluate(node => document.activeElement === node))
    assert.equal(await panel.locator(".report-data").innerText(), lastResults)
  } finally {
    offline.resolve()
    await page.unroute(url.href, simulate)
  }
}
