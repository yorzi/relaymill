---
name: relaymill-audience
description: Check RelayMill workspace totals or preview the eligible count for a saved email. 核对工作区总数或已保存邮件的合格受众人数。
---

## English

1. Confirm the workspace ID shown under **MCP access** and whether the question concerns all contacts or one saved draft. Use only tools listed for this connection. Never ask for a token or a contact export.
2. For totals, call `workspace_summary` with `workspace_id` and read `contacts`, `segments` and `broadcasts`. A contact count says nothing about permission for a topic.
3. For a draft, confirm the saved `broadcast_id`. Only an editor or administrator with read, write and separate submission access may call `preview_broadcast_approval` with both IDs. Return `count` and flag `requires_confirmation` for a human to check the entire selected list. Leave the review digest out of the answer.
4. If unavailable, ask the editor to check the saved audience, address versions and topic permissions in the draft. A blocked preview is not a count of zero. Stop before submission, approval, scheduling or sending.

Example answer — 120 contacts in this workspace. The saved email preview counted 68 eligible recipients. Check the entire selected list before requesting review.

## 简体中文

1. 在「MCP 访问」核对工作区编号，先区分联系人总数和某封草稿的受众。只用当前连接列出的工具。不要索取令牌或联系人导出文件。
2. 查总数时，向 `workspace_summary` 传入 `workspace_id`，读取 `contacts`、`segments` 和 `broadcasts`。联系人数量不能证明主题许可。
3. 查草稿时，先核对已保存的 `broadcast_id`。只有编辑或管理员同时具备读取、写入和单独提审权限时，才把两个编号传给 `preview_broadcast_approval`。报告 `count`，按 `requires_confirmation` 提醒人工核对完整的手选名单。答复中省略复核摘要。
4. 预览不可用时，请编辑在草稿中核对受众、地址版本和主题许可。受阻不能算作零人。到此停止，不提审、不审批、不排期、不发送。

示例答复 — 工作区共 120 位联系人。这封已保存邮件预览时有 68 人符合条件。提审前请核对完整的手选名单。
