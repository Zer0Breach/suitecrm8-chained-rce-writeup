# 中文说明 — SuiteCRM 8.10.2 组合攻击链

## 一句话

**低权账号 → GraphQL `employees` 造管理员 → Module Loader 装模块 → `auth=>false` entryPoint → 未鉴权命令执行**，
四个环节各自是**已单独报送**的弱点，本条是它们的**组合影响**，不是新 CVE。

## 为什么发这个仓库

CNA 按「根因」立 CVE，不会为「多个洞串起来」再发一个总 CVE。但防守方需要的是组合视角：
三个「单独看没那么严重」的问题叠起来，就是一个能直接打穿的外网命令执行面。

所以本仓库只写**叙事 + 根因 + 缓解**，**不含可直接运行的利用代码**。

## 链的四步

| 步 | 环节 | 根因类别 | 前提 | 结果 |
|----|------|----------|------|------|
| 1 | GraphQL `saveRecord` → `employees` | 授权缺口：`Employee` 新建路径未同步 8.10.2 对 `User` 的加固 | 任意有效低权会话 | `users` 表新增 **`is_admin=1`** 行 |
| 2 | Legacy **SaveUserWizard** | 新管理员的首次登录向导可直接走完 | 第 1 步 | Module Loader 等管理面可达 |
| 3 | Module Loader / `ModuleScanner` | 黑名单未覆盖 `Symfony\Component\Process`（vendor 自带） | 第 2 步（或任意管理员） | 扫描干净的包被安装并 **commit** |
| 4 | 包内 `entryPoint` 声明 `auth => false` | entryPoint 注册表信任包内 `auth` 标志 | 第 3 步 | **无 Cookie** 请求即以 `www-data` 执行系统命令 |

变体：同一模块也可注册 Schedulers 可调用的函数，由低权用户创建 Active 调度任务，在 cron 下以
`www-data` 执行。该变体**不需要** `auth=>false`，但同样要求模块**已安装**。

## 已证实 / 未证实（重要）

**已在 Lab 证实**

- `employees` GraphQL create → DB `is_admin = 1`；同会话对 `users` 模块 → 拒绝（差异在 `Employee`）。
- 用 `Process` 的模块 **扫描 0 issues**；`exec` / `shell_exec` / `file_put_contents` 会被拦。
- commit 安装后，`auth => false` 的 entryPoint **无会话**直接返回命令回显。

**未证实，本仓库不声明**

- **不存在「零前提未鉴权 RCE」**。第 3、4 步始终需要管理员装包，或已存在恶意包（供应链 / 内部人）。
- **第 1→2 步不自动等于「攻击者登录成为管理员」**。Lab 里新管理员的口令是**从容器/数据库侧写入**的，
  仅持低权 Web 会话的远程攻击者**没有**这个能力。诚实口径是：「系统里出现了一个受攻击者影响的
  管理员账号」，而不是「攻击者已拿到管理员会话」。纯远程走通 1→2 的路径**未验证**，也**不作声明**。
- 不对「默认安装是否可打」下任何结论。

复现本文链条时请保留这层区分——把前提写大了，是这类文章最容易翻车的地方。

## 脚本用法

需要已经起好 SuiteCRM **8.10.2** Docker Lab（默认 `http://localhost:8104`），本机有
`docker` / `curl` / `python3` / `zip`。

```bash
git clone https://github.com/Zer0Breach/suitecrm8-chained-rce-writeup.git
cd suitecrm8-chained-rce-writeup
chmod +x scripts/*.sh

./scripts/demo-all-chains.sh        # 全部跑一遍

./scripts/step-1-privesc.sh         # 低权 → is_admin，打印新账号口令
./scripts/step-2-install.sh         # 管理员 Module Loader 装包
./scripts/step-3-unauth-trigger.sh  # 无 Cookie 请求 → 命令回显
./scripts/chain-a-scheduler.sh      # 调度器变体（需模块已装）
```

配置全部走环境变量（见 `scripts/lib.sh`）：`SUITECRM_BASE`、`SUITECRM_CONTAINER`、
`MARIA_CONTAINER`、`DB_NAME`/`DB_USER`/`DB_PASS`、`LOW_USER`/`LOW_PASS`。
表里的默认值是**实验室 compose 的默认值**，不是生产凭据。

**注意：** `step-1-privesc.sh` 末尾用数据库侧辅助脚本给新管理员设密，脚本内已注释标明这是
**Lab 专用**——真实远程攻击者没有这一步，它只是为了让演示能继续往下走。

## 披露节奏

| 日期 | 事件 |
|------|------|
| 2026-12-08 | 各单点已分别报送 CNA（VulnCheck），tracking id 不公开 |
| 2026-12-10 | 发布本文 + `scripts/` 与 `payloads/` Lab 复现材料 |
| 待定 | 厂商修复 / CVE 分配 |

**不公开 CNA tracking id**，避免报送身份与本仓库署名错位。

## 防守建议（按优先级）

1. 收紧 `employees` 记录的**新建**权限，并确认 `is_admin` 处理与 `users` 模块一致——不要只依赖
   `users` 侧的门禁。
2. 把 **Module Loader** 当作 break-glass 能力：限定角色、变更审批、定期审计已装包。
3. 审计已装包中 `auth => false` 的 `entrypoints` 及对进程执行类的引用；**假定扫描器拦不住进程 API**。
4. 限制非管理员角色的 **Schedulers** 写权限，排查 `function::` / `class::` 类型的活跃任务。
5. 监控 Web 日志中直接命中 `entryPoint=` 且返回命令回显特征（如 `uid=…(`）的请求，尤其是**无会话**请求。

## 许可与免责

MIT（见 [`LICENSE`](LICENSE)）。仅限自有系统或**获得书面授权**的测试使用；不提供利用代码。
