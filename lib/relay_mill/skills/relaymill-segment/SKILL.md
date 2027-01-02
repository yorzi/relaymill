---
name: relaymill-segment
description: Turn a RelayMill audience brief into segment rules an editor can check locally. 把受众需求整理为编辑可在本地核对的分群条件。
---

## English

1. Ask for inclusion and exclusion rules. Resolve ambiguous “and” and “or” with one fictional match and one counterexample. Never request addresses, contact samples, exports or credentials.
2. Return a named rule tree for **Segments** → **Build a segment**. Use All for AND and Any for OR. Keep groups within three levels and 1–20 entries each. Use known field names and operators. Ask about unknown fields instead of inventing them.
3. Have an editor use **Refresh matches**. Keep the first ten samples on the host. If zero match, verify language codes and grouping before changing any rule. Leave **Save segment** to the human editor or administrator.
4. The match count and an active email channel cannot establish topic permission. Check that separately in the saved draft. Never create permissions, approve, schedule or send. This task needs no model call or MCP write.

Example — “Chinese workshop readers” requires both Language is `zh-CN` and Tags contains `workshop`. A reader with that tag and language `en` must stay out.

## 简体中文

1. 询问纳入和排除条件。用一个虚构的正例和一个反例确认“并且”和“或者”的含义。不要索取地址、联系人样本、导出文件或凭据。
2. 给出分群名称以及可在「联系人分群」→「创建分群」中录入的条件树。“并且”选全部满足，“或者”选满足任一条件。最多三层，每组 1 至 20 项。只用已有字段和运算符，遇到未知字段先询问。
3. 请编辑选择「刷新人数」，前十人的样本留在本机。零匹配时先核对语言代码和条件分组，再决定是否修改。由编辑或管理员人工选择「保存分群」。
4. 匹配人数和邮件通道活跃都不能证明主题许可，请在已保存的草稿中另行核对。不得创建许可、审批、排期或发送。此流程无需额外调用模型或写入 MCP。

示例 — “中文工作坊读者”要同时满足语言等于 `zh-CN`、标签包含 `workshop`。有这个标签但语言为 `en` 的读者不应匹配。
