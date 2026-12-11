# SuiteCRM 8.10.2: Privilege Escalation to Unauthenticated RCE

Author: Zer0Breach
Tested: SuiteCRM 8.10.2, official Docker lab, unmodified core

---

I spent a few days on SuiteCRM 8.10.2 and came out with a path that starts from a
plain low-privilege account and ends at an unauthenticated HTTP request running
commands as `www-data`. There is no single vulnerability here. It is four
separate things, none of which is worth a headline on its own, that fit together
in one particular order.

The scripts I used are in this repo.

## The path

1. `saveRecord` over GraphQL against the `employees` module. The `Employee` save
   path never got the hardening `User` got in this release, so `is_admin` passed
   on create sticks. Any account with a valid session can do it. You get a new
   row in `users` with `is_admin = 1`.

2. That new admin has to clear the first-login wizard (`SaveUserWizard`). The
   Administration area stays shut until it does. After that, Module Loader is
   reachable.

3. Module Loader runs packages through `ModuleScanner`, which blacklists
   `exec`, `shell_exec`, `file_put_contents` and a pile of others. It does not
   blacklist `Symfony\Component\Process`, which is already in vendor because
   SuiteCRM itself uses it. A package built on `Process` scans clean and commits.

4. The package registers an `entryPoint` with `auth => false`. The entry-point
   registry takes that flag as given. Fire the request with no cookie and you get
   command output back.

There is a variant: the same installed package exports a function the Schedulers
subsystem can call. A low-privilege user who can create an active scheduler job
gets that function run by cron as `www-data`. No `auth => false` required, but
the package has to be installed first.

## What I got working

- GraphQL create on `employees` puts `is_admin = 1` in the database. The same
  call against `users` returns "Not authorized". The gap is `Employee`-specific.
- A package using `Process` returns zero findings from `scanPackage`. `shell_exec`
  in the same spot gets flagged immediately.
- After the install commits, an `entryPoint` declared `auth => false` returns
  command output with no session cookie.

## What I did not get working

- There is no version of this without a precondition. Step 3 always needs an
  admin to install something, or a malicious package already sitting there from
  a supply chain compromise or an insider. Without either, the chain stops at
  step 2.
- Step 1 hands you an admin account, not an admin session. GraphQL will not set
  a password on create, and I did not find a remote way to take that account
  over. In the lab I set the password from the DB side. A low-priv web session
  cannot do that. So what step 1 gives you is an admin account that exists and
  that you influenced, not a logged-in admin.

`scripts/step-1-privesc.sh` has that DB-side password step in it, commented as
lab-only. It is there to keep the demo moving.

## Running it

You need the SuiteCRM 8.10.2 Docker lab up at `$SUITECRM_BASE` (default
`http://localhost:8104`), plus `docker`, `curl`, `python3` and `zip` on the host.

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

Those defaults come from my compose file. Change them if yours differ.

## Fixing it

On 8.10.x, roughly in order of how much it would worry me:

1. Lock down who can create `employees` records, and make sure `is_admin` on
   create is handled the way `User` handles it. The `users` module guardrail does
   not cover the `employees` path.

2. Treat Module Loader as break-glass. It is an admin-level code execution
   primitive by design. Restrict it to a named role, put it behind change
   control, and review what is installed.

3. Go through installed packages for `entrypoints` with `auth => false` and for
   references to process execution classes.

4. Restrict Schedulers write access for non-admin roles. Look at active jobs
   pointing at `function::` or `class::` targets.

5. Watch web logs for direct `entryPoint=` requests coming back with something
   like `uid=…(` in the body, especially with no session cookie.

## Legal

Only run this against systems you own or have written permission to test.

---

## 中文摘要

这几天把 SuiteCRM 8.10.2 拆了一遍，拼出一条从普通低权账号走到无鉴权命令执行的路径。
单独看每一步都不算严重，串起来才有意思：GraphQL 打 `employees` 能带出 `is_admin`，
新管理员过一遍首登向导就能进 Module Loader，装的包里用 `Symfony\Component\Process`
不会被扫描器拦，装完再挂一个 `auth => false` 的 entryPoint，不带 Cookie 直接就能执行命令。

装包这步始终需要管理员操作，或者本来就有恶意包。第 1 步拿到的是管理员账号，不是管理员
会话，实验室里那个密码是数据库侧写进去的，远程攻击者做不到。

脚本在 `scripts/`，跑法见上面。完整中文说明见 [`docs/zh-summary.md`](docs/zh-summary.md)。
