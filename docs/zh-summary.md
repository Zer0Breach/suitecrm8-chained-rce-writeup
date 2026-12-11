# SuiteCRM 8.10.2：从 GraphQL 权限问题到未认证 RCE

测试环境：SuiteCRM 8.10.2 官方 Docker Lab，核心代码未修改。

我检查 SuiteCRM 8.10.2 的 GraphQL 保存逻辑时，发现 `employees` 和 `users` 两条路径不太一样。用低权账号创建 Employee，可以把 `is_admin = 1` 一起写进去；对 `users` 做类似请求则会返回 “Not authorized”。后面我又发现 Module Loader 的包扫描会拦 `shell_exec`，但不会拦 SuiteCRM 自带的 `Symfony\Component\Process`。包安装后再注册一个 `auth => false` 的 entryPoint，不带 Cookie 请求它，就能拿到以 `www-data` 执行命令的结果。

## 复现过程

1. **通过 GraphQL 创建 Employee。** `saveRecord` 走 `employees` 模块时接受 `is_admin = 1`。相同思路用于 `users` 会被拒绝。看起来 8.10.2 对 User 创建路径做了加固，但 Employee 路径没有跟上。

2. **完成首次登录向导。** 新账号需要通过 `SaveUserWizard`，之后 Administration 和 Module Loader 才能访问。

3. **安装使用 Symfony Process 的包。** `ModuleScanner` 会扫描包里的代码。实验室里，用 `Process` 的包扫描结果是 0 个问题；把调用换成 `shell_exec` 就会被标记。Process 类已经在 SuiteCRM 的 vendor 目录中。

4. **请求包的 entryPoint。** 包声明 `auth => false`，安装完成后，不带会话 Cookie 的请求仍会返回命令输出。

仓库里还有一个调度器变体：包导出一个供 Schedulers 调用的函数，然后创建 Active job 触发它。这个方式不靠未认证 entryPoint，但包还是得先装好，而且需要能创建调度任务。

## 在 Lab 里确认过的结果

- 通过 `employees` 创建后，数据库记录的 `is_admin` 是 1；对 `users` 的相应请求会被拒绝。
- 使用 Process 的包通过扫描；在相同位置使用 `shell_exec` 会被拦截。
- 安装完成后，不带 Cookie 请求 entryPoint 能拿到命令回显。

以上是在 SuiteCRM 8.10.2 Docker Lab 上确认的结果，没有在其他版本或生产部署上验证。

## 这条链的边界

创建出管理员标记的账号，不等于拿到了管理员会话。GraphQL 创建时不允许设置密码，我也没有找到远程接管这个账号的办法。为了让 Lab 演示能继续，`scripts/step-1-privesc.sh` 会从数据库侧写入密码；这段是 lab-only，低权 Web 会话本身做不到。

此外，安装包这一步仍需要管理员操作，或先有其他途径把恶意包放进系统。缺少这类条件，链条会在 RCE 之前停下来。这次复现说明这些问题组合后会产生什么结果，不代表单凭一个低权账号就能远程完成整条攻击链。

## 运行

先启动 SuiteCRM 8.10.2 Docker Lab。脚本默认使用 `http://localhost:8104`，宿主机需要 `docker`、`curl`、`python3` 和 `zip`。

```sh
git clone https://github.com/Zer0Breach/suitecrm8-chained-rce-writeup.git
cd suitecrm8-chained-rce-writeup
chmod +x scripts/*.sh

./scripts/demo-all-chains.sh
```

也可以逐步运行：

```sh
./scripts/step-1-privesc.sh         # 创建管理员标记账号；设密码部分仅供 Lab 演示
./scripts/step-2-install.sh         # 通过 Module Loader 安装包
./scripts/step-3-unauth-trigger.sh  # 不带 Cookie 请求 entryPoint
./scripts/chain-a-scheduler.sh      # 调度器变体，需要先安装模块
```

配置项在 `scripts/lib.sh`，可通过环境变量覆盖：`SUITECRM_BASE`、`SUITECRM_CONTAINER`、`MARIA_CONTAINER`、`DB_NAME`/`DB_USER`/`DB_PASS`、`LOW_USER`/`LOW_PASS`、`NEW_USER`/`NEW_PASS` 和 `PAYLOAD_DIR`。

只在自己拥有或获得书面授权的系统上测试。
