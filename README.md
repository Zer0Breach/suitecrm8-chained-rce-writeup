# SuiteCRM 8.10.2 — Chained Impact: Low-Privilege to Unauthenticated RCE

Author: Zer0Breach
Tested: SuiteCRM 8.10.2, official Docker lab, unmodified core

---

I spent a few days pulling apart SuiteCRM 8.10.2 and ended up with a path that
starts from a plain low-privilege account and finishes at an unauthenticated
HTTP request executing commands as `www-data`. Nothing here is a single
vulnerability. It is four things that are individually unremarkable and become
interesting when you stack them in the right order.

The repo has the lab scripts I used so you can reproduce the whole thing.

## The path

1. `saveRecord` over GraphQL against the `employees` module. The `Employee`
   save path never got the hardening that `User` got in this release, so the
   `is_admin` flag you pass on create sticks. Any account with a valid session
   can do this. You end up with a new row in `users` where `is_admin = 1`.

2. That new admin has to clear the first-login wizard (`SaveUserWizard`). Until
   that happens the Administration area stays closed. After it, Module Loader
   is reachable.

3. Module Loader runs packages through `ModuleScanner`, which blacklists a
   stack of dangerous functions — `exec`, `shell_exec`, `file_put_contents` and
   so on. It does not blacklist `Symfony\Component\Process`, which is already
   sitting in vendor because SuiteCRM uses it. A package built around `Process`
   scans clean and commits.

4. The package registers an `entryPoint` and declares it with `auth => false`.
   The entry-point registry takes that flag at face value. Send the request
   with no cookie at all and you get command output back.

The last variant worth mentioning: the same installed package also exports a
function the Schedulers subsystem can call. A low-privilege user who can create
an active scheduler job gets that function executed by cron as `www-data`. No
`auth => false` needed, but the package has to be installed first.

## What actually works and what doesn't

Worth being precise about, because this is where chain write-ups usually drift.

Things I confirmed on the lab:

- GraphQL create on `employees` lands `is_admin = 1` in the database. The same
  call against `users` comes back "Not authorized". The gap is specific to
  `Employee`.
- A package using `Process` produces zero findings from `scanPackage`.
  `shell_exec` in the same spot is flagged immediately.
- After the install commits, an `entryPoint` declared `auth => false` returns
  command output with no session cookie.

Things I did not get working, and am not going to pretend I did:

- There is no version of this that needs no precondition at all. Step 3 always
  requires an admin to install something, or a malicious package that is
  already there from a supply chain compromise or an insider. If you have
  neither, the chain stops.
- Step 1 gives you an admin *account*, not an admin *session*. GraphQL does
  not let you set a password on create, and I never found a remote way to take
  that account over. In the lab I set the password from the DB side, which is
  not something an attacker with a low-priv web session can do. So what this
  actually buys you is "an admin account now exists that the attacker
  influenced", not "the attacker is logged in as admin". If you find the
  missing link here I would genuinely like to hear about it.

`scripts/step-1-privesc.sh` carries that DB-side password step, commented as
lab-only. It is there so the demo can keep moving, nothing more.

## Running it

You need the SuiteCRM 8.10.2 Docker lab up at `$SUITECRM_BASE` (default
`http://localhost:8104`), plus `docker`, `curl`, `python3` and `zip` on the
host.

```
git clone https://github.com/Zer0Breach/suitecrm8-chained-rce-writeup.git
cd suitecrm8-chained-rce-writeup
chmod +x scripts/*.sh

./scripts/demo-all-chains.sh
```

Or one step at a time:

```
./scripts/step-1-privesc.sh         # low-priv -> is_admin, prints the new credentials
./scripts/step-2-install.sh         # admin Module Loader commit
./scripts/step-3-unauth-trigger.sh  # no-cookie request, expect command output
./scripts/chain-a-scheduler.sh      # scheduler variant, needs the module installed
```

Everything is driven by environment variables declared in `scripts/lib.sh`:

| Variable | Default |
|----------|---------|
| `SUITECRM_BASE` | `http://localhost:8104` |
| `SUITECRM_CONTAINER` | `suitecrm8-suitecrm-1` |
| `MARIA_CONTAINER` | `suitecrm8-mariadb-1` |
| `DB_NAME` / `DB_USER` / `DB_PASS` | `suitecrm` / `suitecrm` / lab default |
| `LOW_USER` / `LOW_PASS` | `auditor8` / lab default |
| `NEW_USER` / `NEW_PASS` | generated per run |
| `PAYLOAD_DIR` | `payloads/cvelabmod_rce_unauth` |

The defaults are the ones from my compose file. Change them if yours differ.

## Fixing it

If you run 8.10.x, in rough order of how much I would care:

1. Lock down who can create `employees` records, and make sure `is_admin` on
   create is handled the same way `User` handles it. Do not assume the `users`
   module guardrail covers the `employees` path — it does not.

2. Treat Module Loader as break-glass. It is an admin-only code execution
   primitive by design. Restrict it to a named role, put it behind change
   control, and actually review what is installed.

3. Go through installed packages looking for `entrypoints` with `auth => false`
   and for process execution classes. Assume the scanner will not catch the
   latter.

4. Restrict Schedulers write access for non-admin roles. Check active jobs
   pointing at `function::` or `class::` targets.

5. Watch web logs for direct `entryPoint=` requests that come back with
   something like `uid=…(` in the body, especially with no session cookie.

## Legal

Only run this against systems you own or have written permission to test.

---

## 中文摘要

这几天把 SuiteCRM 8.10.2 拆了一遍，拼出一条从普通低权账号走到无鉴权命令执行的路径。
单独看每一步都不算严重，串起来才有意思：GraphQL 打 `employees` 能带出 `is_admin`，
新管理员过一遍首登向导就能进 Module Loader，装的包里用 `Symfony\Component\Process`
不会被扫描器拦，装完再挂一个 `auth => false` 的 entryPoint，不带 Cookie 直接就能执行命令。

有一点说清楚：装包这步始终需要管理员操作，或者本来就有恶意包。第 1 步拿到的是管理员
账号，不是管理员会话，实验室里那个密码是数据库侧写进去的，远程攻击者做不到。别把它当
成零前提利用。

脚本在 `scripts/`，跑法见上面。完整中文说明见 [`docs/zh-summary.md`](docs/zh-summary.md)。
