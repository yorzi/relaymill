// Drive a disposable, dispatch-paused broadcast with one optional grant.
// The Ruby host coordinates the synthetic editor, reviewer and scheduler.
import assert from "node:assert/strict"

export async function checkBroadcast({ session, operation, selected, other, receive, expect, send }) {
  async function call(name, args, error) {
    const result = await session.callTool({ name, arguments: args })
    assert.equal(result.isError ?? false, Boolean(error))
    assert.equal(result.content.length, 1)
    const data = JSON.parse(result.content[0].text)
    assert.deepEqual(data, result.structuredContent)
    if (error) assert.deepEqual(data, { code: error })
    return data
  }

  const { segmented, ...args } = await receive()
  assert.equal(args.workspace_id, selected)
  assert.equal(typeof segmented, "boolean")
  const confirmation = segmented ? {} : { confirm_all_contacts: true }
  if (operation === "submit") {
    const preview = "preview_broadcast_approval"
    const submit = "request_broadcast_approval"
    await call(preview, { ...args, workspace_id: other }, "unavailable")
    async function review() {
      const { review_digest, ...summary } = await call(preview, args)
      assert.deepEqual(summary, { count: 1, requires_confirmation: !segmented })
      assert.match(review_digest, /^[a-f0-9]{64}$/)
      return review_digest
    }

    let digest = await review()
    if (!segmented) await call(submit, { ...args, review_digest: digest }, "confirmation_required")
    send("preview")
    if (segmented) {
      await expect("changed")
      await call(submit, { ...args, review_digest: digest }, "review_changed")
      const fresh = await review()
      assert.notEqual(fresh, digest)
      digest = fresh
      send("refreshed")
    }
    await expect("confirm")
    const confirmed = { ...args, review_digest: digest, ...confirmation }
    const { approval_id, ...status } = await call(submit, confirmed)
    assert(Number.isSafeInteger(approval_id) && approval_id > 0)
    assert.deepEqual(status, { state: "pending" })
    await call(submit, confirmed, "review_active")
    send(String(approval_id))
    return
  }

  assert.equal(operation, "schedule")
  const schedule = "schedule_broadcast"
  await call(schedule, { ...args, workspace_id: other }, "unavailable")
  if (!segmented) await call(schedule, args, "confirmation_required")
  const confirmed = { ...args, ...confirmation }
  await call(schedule, confirmed, "approval_required")
  send("pending")

  // Wait for a different user to approve in Chromium. The second document
  // already has a past time and must stay with a human for review.
  const overdue = await receive()
  assert.equal(overdue.workspace_id, selected)
  assert.notEqual(overdue.broadcast_id, args.broadcast_id)
  assert.notEqual(overdue.approval_id, args.approval_id)
  await call(schedule, { ...overdue, ...confirmation }, "human_review_required")
  if (!segmented) await call(schedule, args, "confirmation_required")
  send("review")
  await expect("confirm")
  for (let i = 0; i < 2; i++) {
    assert.deepEqual(await call(schedule, confirmed), { approval_id: args.approval_id, state: "scheduled" })
  }
}
