# SuiteCRM 8.10.2 — Chained Impact: Low-Privilege to Unauthenticated RCE

**Author:** Zer0Breach
**Tested:** SuiteCRM **8.10.2** (official Docker lab, unmodified core)
**Status:** Coordinated disclosure in progress — **no public CVE yet, no vendor patch yet.**
**Purpose:** Narrative write-up of a **composite** attack path. **Defensive / audit reading only.**

---

## Read this first (scope and honesty note)

This document describes **how several independently-reported weaknesses combine** into a
high-impact path. It is deliberately published **without working exploit code**:

- No payload module, no upload/install automation, no one-command chain script.
- Root causes are described at the level needed to **understand and remediate** them.
- Reproduction scripts were run in a local lab and are **withheld until the vendor ships a fix**
  (see [Disclosure timeline](#disclosure-timeline)).

If you need the lab harness for a verified remediation test, contact the author privately.

## Why this write-up exists

The individual root causes were reported **separately** to a CNA (VulnCheck) in December 2026.
Under normal CNA policy, a **chain of several issues does not receive its own CVE** — each root
cause is tracked, not the composition.

But the composition is exactly what defenders need to reason about. A CRM that "only" has a
privilege-escalation bug, "only" has a module-scanner gap, and "only" has a legacy admin surface
can, when stacked, hand an attacker **unauthenticated OS command execution**.

This repository documents that **composite story**. It is **not** a duplicate vulnerability
submission, and it does **not** claim a new CVE for the chain.

## The chain at a glance

| # | Step | Root-cause class | Precondition | Result |
|---|------|------------------|--------------|--------|
| 1 | GraphQL `saveRecord` on the **`employees`** module | Authorization gap — the `Employee` save path is not hardened the way `User` is in 8.10.2 | Any authenticated low-privilege account | A new row in `users` **with `is_admin = 1`** |
| 2 | Legacy **SaveUserWizard** | First-login wizard is reachable by the freshly created admin | Step 1 | Admin surfaces (**Module Loader**) become reachable |
| 3 | Module Loader + `ModuleScanner` | Scanner blacklist does not cover `Symfony\Component\Process` (already vendored) | Step 2 (admin) **or** any admin | A scanner-clean package is installed and **committed** |
| 4 | Package-declared `entryPoint` with `auth => false` | Entry-point registry trusts the package's `auth` flag | Step 3 | **Unauthenticated** HTTP request executes OS commands as `www-data` |

Steps 1–2 are the **privilege escalation**; steps 3–4 are the **code delivery and trigger**.
Neither half is new on its own — the point is that **they compose with no admin password**.

### Variant: scheduler instead of internet-facing entry point

The same installed package can also expose a callable used by the **Schedulers** subsystem. A
low-privilege user able to create an active scheduler job can cause that callable to run under
cron as `www-data`. This variant does **not** require the `auth => false` entry point, but it does
require the package to already be installed.

## What is *actually* proven, and what is not

This is the part most chain write-ups get wrong, so it is stated explicitly:

**Proven in the lab**

- `employees` GraphQL create yields `is_admin = 1` in the database (precondition: valid session).
- The `users` module **rejects** the same operation — the gap is `Employee`-specific.
- A package whose code uses `Symfony\Component\Process` produces **zero findings** from the
  module scanner, while `exec`/`shell_exec`/`file_put_contents` are flagged.
- After a committed install, an `entryPoint` declared with `auth => false` returns command
  output **with no session cookie**.

**NOT proven / explicitly out of scope**

- **No "zero-precondition" unauthenticated RCE.** Steps 3–4 always require either an admin
  install action or a pre-installed malicious package (supply chain / insider).
- **The privilege-escalation step does not hand the attacker a usable admin session by itself.**
  The lab harness completes the login by setting a password **from the container/DB side**. An
  attacker holding only a low-privilege web session does **not** get that capability. Treat
  steps 1→2 as "an admin account now exists that the attacker influenced", **not** as
  "the attacker is logged in as admin". A fully remote 1→2 completion path was **not** verified
  and is **not claimed** here.
- No claim about whether a default install is exploitable without any of the above.

Anyone repeating this chain in a report should keep that distinction; overstating it is how
chain write-ups lose credibility.

## Disclosure timeline

| Date | Event |
|------|-------|
| 2026-12-08 | Individual root causes reported to the CNA (VulnCheck); tracking IDs held privately |
| 2026-12-10 | This narrative published **without exploit code**, to give defenders the mental model |
| *pending* | Vendor fix / CVE assignment |
| *after fix* | Lab reproduction scripts released in this repository |

The CNA tracking identifiers are intentionally **not** published here, to avoid attribution
mismatches between the report and this repository.

**Correction / takedown requests:** open an issue on this repository.

## Defensive guidance

Prioritized for operators on 8.10.x:

1. **Restrict who can create `employees` records.** Do not rely on the `users` module
   guardrail alone — verify the `employees` path enforces the same `is_admin` handling on create.
2. **Treat Module Loader as break-glass.** It is an admin-only code-execution primitive by
   design; restrict it to a named role, require change control, and review installed packages.
3. **Audit installed packages for `entrypoints` with `auth => false`** and for references to
   process-execution classes. Assume the scanner will not catch process APIs.
4. **Restrict Schedulers write access** for non-admin roles, and review active jobs referencing
   `function::` or `class::` targets.
5. **Monitor** web-server access logs for direct `entryPoint=` hits that return command-like
   output (e.g. `uid=…(`), especially with no session cookie.

## Legal

Use only on systems you own or have **written permission** to test. The author is not
responsible for misuse. No exploit code is provided in this repository.

---

## 中文摘要

本仓库说明 SuiteCRM 8.10.2 上 **多个已分别报送的弱点串联** 后的组合影响：低权用户通过
GraphQL `employees` 创建带 `is_admin` 的账号、进入 Module Loader 安装可绕过扫描的模块，
最终经包内声明 `auth => false` 的 entryPoint 触发 **未鉴权命令执行**。

几点必须说明清楚（也是本仓库刻意不做的）：

- **不冒充新 CVE**：各单点已分别报送 CNA，组合链通常不再单独分配 CVE。
- **不发布利用代码**：本仓库**不含**恶意模块源码、上传/安装脚本或一键链脚本；待厂商修复后再补。
- **不夸大前提**：链的安装/触发环节**始终**需要管理员装包或预先存在的恶意包（供应链/内部人）；
  仅持低权 Web 会话的攻击者**不能**自行完成提权到登录管理员这一步，实验室是通过容器/数据库侧
  设密走通的，这一点**不作为攻击能力声明**。

完整中文说明见 [`docs/zh-summary.md`](docs/zh-summary.md)。
