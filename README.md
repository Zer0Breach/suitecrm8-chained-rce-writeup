# SuiteCRM 8.10.2: Chaining a GraphQL Privilege Issue into Unauthenticated RCE

Author: Zer0Breach  
Tested on: SuiteCRM 8.10.2, unmodified official Docker lab

I was looking at the GraphQL save paths in SuiteCRM 8.10.2 and noticed that creating an Employee behaved differently from creating a User. That turned into a longer chain: a low-privilege session can create a row with `is_admin = 1`, and a separately installed package can expose command execution through an unauthenticated entry point.

There is an important gap in the middle, though. Creating that row does not give you an administrator session. I could not set its password through GraphQL, so in the lab I set it directly in the database. The rest of the chain demonstrates what happens once an admin can install a package; it does not show a low-privilege attacker getting that access remotely.

## What happens

1. **Create an admin-marked Employee.** A GraphQL `saveRecord` against `employees` accepts `is_admin = 1`. The equivalent attempt against `users` is rejected as “Not authorized.” The Employee create path appears to have missed the hardening applied to User in this release.

2. **Complete the first-login wizard.** The new account has to pass `SaveUserWizard` before the Administration area, including Module Loader, is available.

3. **Install a package that uses Symfony Process.** Module Loader scans packages with `ModuleScanner`. Calls such as `shell_exec` are flagged, but `Symfony\Component\Process` is already present in SuiteCRM's vendor tree and is not on the scanner's blacklist. In my lab, a package using Process passed the scan and installed.

4. **Call the package's entry point.** The package registers an entry point with `auth => false`. Once installed, a request to it without a session cookie returns command output as `www-data`.

The scheduler script in this repo shows another way to trigger the installed package: export a function for Schedulers and create an active job. That route does not use an unauthenticated entry point, but it still depends on the package having been installed first and on being able to create the job.

## What I verified

- GraphQL creation through `employees` leaves `is_admin = 1` in the database. The comparable `users` request returns “Not authorized.”
- `scanPackage` reports no findings for the package using Process. Replacing it with `shell_exec` gets flagged.
- After installation, the entry point returns command output with no cookie.

These checks were against the 8.10.2 Docker lab. I have not verified this on other releases or on a production deployment.

## Where the chain stops

The Module Loader step needs an administrator to install the package. That could mean an admin installs it, or a malicious package is already introduced through some other route. Without one of those conditions, the chain stops before RCE.

The GraphQL issue alone does not log the attacker in as that new administrator. GraphQL would not let me set the password during creation, and I did not find a remote way to take over the account. For the lab demo, `scripts/step-1-privesc.sh` sets the password from the database; that part is explicitly lab-only. A low-privilege web session cannot perform that database step.

## Run the lab

Start the SuiteCRM 8.10.2 Docker lab first. The scripts use `http://localhost:8104` by default and need `docker`, `curl`, `python3` and `zip` on the host.

```sh
git clone https://github.com/Zer0Breach/suitecrm8-chained-rce-writeup.git
cd suitecrm8-chained-rce-writeup
chmod +x scripts/*.sh

./scripts/demo-all-chains.sh
```

To run the pieces separately:

```sh
./scripts/step-1-privesc.sh         # create the admin-marked account (password step is lab-only)
./scripts/step-2-install.sh         # install the package through Module Loader
./scripts/step-3-unauth-trigger.sh  # request the entry point without a cookie
./scripts/chain-a-scheduler.sh      # scheduler variant; package must already be installed
```

Settings live in `scripts/lib.sh` and can be overridden with environment variables:

| Variable | Default |
|----------|---------|
| `SUITECRM_BASE` | `http://localhost:8104` |
| `SUITECRM_CONTAINER` | `suitecrm8-suitecrm-1` |
| `MARIA_CONTAINER` | `suitecrm8-mariadb-1` |
| `DB_NAME` / `DB_USER` / `DB_PASS` | `suitecrm` / `suitecrm` / lab default |
| `LOW_USER` / `LOW_PASS` | `auditor8` / lab default |
| `NEW_USER` / `NEW_PASS` | generated per run |
| `PAYLOAD_DIR` | `payloads/cvelabmod_rce_unauth` |

Only test systems you own or have written permission to assess.

---

## 中文摘要

我在看 SuiteCRM 8.10.2 的 GraphQL 保存逻辑时，发现 `employees` 和 `users` 两条路径不太一样。用低权账号创建 Employee，可以把 `is_admin = 1` 一起写进去；对 `users` 做类似请求则会返回 “Not authorized”。后面我又发现 Module Loader 的包扫描会拦 `shell_exec`，但不会拦 SuiteCRM vendor 里已有的 `Symfony\Component\Process`。包安装后再注册一个 `auth => false` 的 entryPoint，不带 Cookie 请求它，就能拿到以 `www-data` 执行命令的结果。

这里有个容易被说过头的地方：GraphQL 创建出来的是管理员标记的账号，不是攻击者已经能登录的管理员会话。我没法通过 GraphQL 给它设密码；实验室演示里是从数据库侧设的，低权 Web 会话做不到这一步。装包也需要管理员操作，或有别的途径先把恶意包放进去。所以这份复现展示的是几个问题如何组合，并不表示仅凭低权账号就能远程打到 RCE。

详细说明和运行方式见本文；脚本在 `scripts/`。仅在自己拥有或获得书面授权的环境中测试。
