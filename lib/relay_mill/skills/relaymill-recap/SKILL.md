---
name: relaymill-recap
description: Interpret RelayMill email outcomes and compare aggregate rates without retrying delivery. 复盘邮件投递结果，按汇总人数比较比率，不重试投递。
---

## English

1. Guide the operator to **Compare recent emails** for the intended broadcast. A comparison requires at least one attempt and no pending claims. If unavailable, open the delivery report. Use only authorized aggregate counts. Keep identities, links, content and credentials out of the conversation.
2. Separate skipped recipients from attempts. Distinguish provider acceptance, confirmed delivery, failures and unknown outcomes. These measures can overlap. SMTP acceptance alone cannot establish delivery. Missing evidence stays unavailable.
3. For a delivery rate use confirmed deliveries divided by attempted recipients. Take the five most recent eligible earlier emails, or all if fewer. Within that set, pool only those with delivery metrics and a positive denominator. Give the sample size and percentage point change. Omit rates with a zero denominator. Treat a small sample as tentative.
4. Report one observation, one uncertainty and one human follow-up. Ask the operator to reconcile unknown attempts against receipts on the host. Never suggest resending an uncertain attempt. Do not approve, schedule or send.

Example — 8 confirmed deliveries in 10 attempts gives 80%. Earlier emails with 9 of 10 and 6 of 10 give a pooled 75%. The increase is 5 percentage points. Check the remaining two outcomes before drawing conclusions.

## 简体中文

1. 请操作员在目标广播中打开「对比近期邮件」。至少有一次投递尝试且已处理完所有待提交记录时才能对比。不可用时先看投递报告。只用获准提供的汇总人数，身份、链接、正文和凭据留在本机。
2. 区分跳过和尝试过的收件人。分开说明服务商受理、确认送达、失败及未知结果，各项可能重叠。仅凭 SMTP 受理无法证明送达。缺少证据时标为不可用。
3. 用确认送达人数除以尝试人数。先取此前最近的五封合格邮件，不足五封则取全部。在这组邮件中，只合计有送达指标且分母为正的分子和分母再计算。列出样本量和百分点变化。分母为零时省略比率。样本过少时保留判断。
4. 写出一个观察、一个不确定因素和一项人工跟进。请操作员在本机核对未知尝试和对应回执。不得建议重发结果不明的邮件。不审批、不排期、不发送。

示例 — 10 人中确认送达 8 人，送达率为 80%。此前两封分别为 9/10 和 6/10，合并为 75%。本次提高 5 个百分点。先核对另外两人的结果再下结论。
