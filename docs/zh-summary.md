# 中文说明 — SuiteCRM 8.10.2 组合攻击链

## 这条链是什么

从普通低权账号开始，最后走到一个不带 Cookie 的 HTTP 请求就能以 `www-data` 执行系统命令。
四步：GraphQL 打 `employees` 带出 `is_admin`、新管理员过首登向导打开 Module Loader、
装一个用 `Symfony\Component\Process` 的包绕过扫描、包里挂 `auth => false` 的 entryPoint。

每一步单独看都不算新闻，串起来才有意思。

## 四步展开

| 步 | 环节 | 根因 | 前提 | 结果 |
|----|------|------|------|------|
| 1 | GraphQL `saveRecord` → `employees` | `Employee` 新建路径没同步 8.10.2 对 `User` 的加固 | 任意有效低权会话 | `users` 表多一行 `is_admin=1` |
| 2 | Legacy `SaveUserWizard` | 首次登录向导对新管理员可直接走完 | 第 1 步 | Module Loader 等管理面打开 |
| 3 | Module Loader / `ModuleScanner` | 黑名单没覆盖 `Symfony\Component\Process`（vendor 自带） | 第 2 步，或任意管理员 | 扫描干净的包被装进去并 commit |
| 4 | 包内 `entryPoint` 声明 `auth => false` | entryPoint 注册表直接信任包里的 `auth` 标志 | 第 3 步 | 无 Cookie 请求即执行系统命令 |

另外有个变体：同一个包还可以导出一个给 Schedulers 调用的函数。低权用户能建 Active 调度任务的话，
cron 会以 `www-data` 跑那个函数。这个变体不需要 `auth => false`，但同样要求包已经装好。

## 跑通了什么，没跑通什么

分开说，因为这类文章最容易在这里把话说大。

Lab 上确认过的：

- `employees` 走 GraphQL create，DB 里确实是 `is_admin = 1`。同样的调用打到 `users` 会返回
  "Not authorized"。差异确实只在 `Employee` 这条路径上。
- 用 `Process` 的包 `scanPackage` 出来是 0 issues。同样位置换成 `shell_exec` 立刻被拦。
- 安装 commit 之后，`auth => false` 的 entryPoint 不带任何 Cookie 就能拿到命令回显。

没跑通、也不打算含糊过去的：

- 没有「不需要任何前提」的版本。第 3 步始终要有管理员去装东西，或者本来就有个恶意包躺在那里
  （供应链或内部人）。两样都没有，链就断在这里。
- 第 1 步给的是管理员**账号**，不是管理员**会话**。GraphQL 创建时不让设密码，我也没找到远程接管
  这个账号的办法。Lab 里那个密码是我从数据库侧写进去的，只有低权 Web 会话的攻击者做不到这一步。
  所以准确说法是「系统里多了一个受攻击者影响的管理员账号」，不是「攻击者已经是管理员了」。
  这里缺的那一环要是有人补上，我很想听。

`scripts/step-1-privesc.sh` 末尾那步设密在脚本里注释成了 lab-only，就是为了让演示能继续往下走。

## 怎么跑

需要 SuiteCRM 8.10.2 的 Docker Lab 起着（默认 `http://localhost:8104`），本机有
`docker` / `curl` / `python3` / `zip`。

```bash
git clone https://github.com/Zer0Breach/suitecrm8-chained-rce-writeup.git
cd suitecrm8-chained-rce-writeup
chmod +x scripts/*.sh

./scripts/demo-all-chains.sh        # 一次跑完
```

也可以一步步来：

```bash
./scripts/step-1-privesc.sh         # 低权 → is_admin，打印新账号口令
./scripts/step-2-install.sh         # 管理员 Module Loader 装包
./scripts/step-3-unauth-trigger.sh  # 无 Cookie 请求，看命令回显
./scripts/chain-a-scheduler.sh      # 调度器变体，需模块已装
```

配置都在 `scripts/lib.sh` 里走环境变量：`SUITECRM_BASE`、`SUITECRM_CONTAINER`、
`MARIA_CONTAINER`、`DB_NAME`/`DB_USER`/`DB_PASS`、`LOW_USER`/`LOW_PASS`。
默认值是我这边 compose 里的，你那边不一样就改掉。

## 怎么修

跑 8.10.x 的话，按我在意的程度排：

1. 收紧 `employees` 记录的新建权限，确认 `is_admin` 的处理跟 `User` 一致。别以为 `users` 那边的
   门禁能盖住 `employees`，盖不住。

2. Module Loader 当 break-glass 用。它本身就是管理员级别的代码执行入口，限定角色、走变更审批、
   定期看装了什么。

3. 翻一遍已装的包，找 `auth => false` 的 `entrypoints` 和进程执行类的引用。后一种假定扫描器拦不住。

4. 限制非管理员角色的 Schedulers 写权限，排查指向 `function::` / `class::` 的活跃任务。

5. 盯 Web 日志里直接命中 `entryPoint=` 且回显像 `uid=…(` 的请求，尤其是没带 Cookie 的。

## 许可

MIT，见 [`LICENSE`](LICENSE)。只在自己有或拿到书面授权的系统上跑。
