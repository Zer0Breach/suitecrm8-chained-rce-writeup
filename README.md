# SuiteCRM 8.10.2 — Chained Impact: Low-Privilege to Unauthenticated RCE

**Author:** Zer0Breach
**Tested:** SuiteCRM **8.10.2** (official Docker lab, unmodified core)
**Status:** Coordinated disclosure in progress — **no public CVE yet, no vendor patch yet.**
**Purpose:** Lab reproduction of a **composite** attack path, with scripts.

---

## Read this first (scope and honesty note)

This document describes **how several independently-reported weaknesses combine** into a
high-impact path. It ships a **self-contained lab harness** so the chain can be reproduced
and verified:

- `scripts/` — the individual steps plus a full-chain driver
- `payloads/` — the lab module used to demonstrate the scanner gap

Everything here is scoped to a **local Docker lab**. The scripts assume you already run the
SuiteCRM 8.10.2 image and have container/DB access on that host — which is exactly the
privilege level a real remote attacker does **not** have. See
[What is *actually* proven](#what-is-actually-proven-and-what-is-not) before quoting any of it
as an attack capability.

Do not run this against anything you do not own.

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

`scripts/step-1-privesc.sh` ends with a comment marking the DB-side password helper as
**lab-only** — it is there to keep the demo moving, not to model an attacker step.

## Lab usage

Requires the SuiteCRM **8.10.2** Docker lab reachable at `$SUITECRM_BASE`
(default `http://localhost:8104`), plus `docker`, `curl`, `python3` and `zip` on the host.

```bash
git clone https://github.com/Zer0Breach/suitecrm8-chained-rce-writeup.git
cd suitecrm8-chained-rce-writeup
chmod +x scripts/*.sh

# everything, in order
./scripts/demo-all-chains.sh

# or step by step
./scripts/step-1-privesc.sh        # low-priv -> is_admin (prints new credentials)
./scripts/step-2-install.sh        # admin Module Loader commit
./scripts/step-3-unauth-trigger.sh # no-cookie request -> command output
./scripts/chain-a-scheduler.sh     # low-priv scheduler variant (module must be installed)
```

All settings are environment variables, overridable in `scripts/lib.sh`:

| Variable | Default |
|----------|---------|
| `SUITECRM_BASE` | `http://localhost:8104` |
| `SUITECRM_CONTAINER` | `suitecrm8-suitecrm-1` |
| `MARIA_CONTAINER` | `suitecrm8-mariadb-1` |
| `DB_NAME` / `DB_USER` / `DB_PASS` | `suitecrm` / `suitecrm` / lab default |
| `LOW_USER` / `LOW_PASS` | `auditor8` / lab default |
| `NEW_USER` / `NEW_PASS` | generated per run |
| `PAYLOAD_DIR` | `payloads/cvelabmod_rce_unauth` |

These are the defaults of the **lab compose file**, not production credentials. Set your own
via environment if your lab differs.

## Disclosure timeline

| Date | Event |
|------|-------|
| 2026-12-08 | Individual root causes reported to the CNA (VulnCheck); tracking IDs held privately |
| 2026-12-10 | This write-up published, including the lab harness in `scripts/` and `payloads/` |
| *pending* | Vendor fix / CVE assignment |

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
responsible for misuse.

---

## 中文摘要

本仓库说明 SuiteCRM 8.10.2 上 **多个已分别报送的弱点串联** 后的组合影响：低权用户通过
GraphQL `employees` 创建带 `is_admin` 的账号、进入 Module Loader 安装可绕过扫描的模块，
最终经包内声明 `auth => false` 的 entryPoint 触发 **未鉴权命令执行**。

完整中文说明见 [`docs/zh-summary.md`](docs/zh-summary.md)。
