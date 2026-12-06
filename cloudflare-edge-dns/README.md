# Cloudflare 优选 IP 管理页

先在 Cloudflare 建一条 `edge.mouwei.dpdns.org` 的 DNS 记录，之后可随时登录网页更改为一个 IPv4 或 IPv6 优选 IP。记录使用 **仅 DNS（灰云）**，DNS 查询会返回你填写的地址。登录管理页使用 Worker 的 `workers.dev` 地址。[Cloudflare DNS 代理状态](https://developers.cloudflare.com/dns/proxy-status/)

## 1. 准备 DNS 记录、Zone ID、令牌和密码

1. 在 Cloudflare 控制台找到**实际管理** `edge.mouwei.dpdns.org` 的 DNS 区域，并从该区域的 **Overview / 概述 → API** 复制 **Zone ID**。如果服务商已经委派 `mouwei.dpdns.org`，用下面的命令核对 NS 与 Cloudflare 控制台分配的服务器是否一致。如果实际由父区域提供 DNS，则核对父区域的权威 NS，并使用父区域的 Zone ID。如果区域仍由服务商管理，需先取得该区域的 Cloudflare DNS 编辑权限，或请服务商委派可自行管理的 DNS 区域。[查找 Zone ID](https://developers.cloudflare.com/fundamentals/account/find-account-and-zone-ids/)

   ```powershell
   nslookup -type=ns mouwei.dpdns.org 1.1.1.1
   ```

2. 在该区域的 **DNS → Records** 添加一条 `edge.mouwei.dpdns.org` 记录。填入你实际要用的优选 IP，IPv4 选 **A**，IPv6 选 **AAAA**，代理状态选 **DNS only / 仅 DNS**，TTL 设为 **1 分钟**。同名已有一条灰云 A 或 AAAA 时可沿用。若有 CNAME、橙云或多条同名 A / AAAA，先核对这些记录的用途，并确认保留一条灰云地址记录。
3. 进入 **My Profile → API Tokens → Create Token**，选择 **Edit zone DNS** 模板。权限设为 **Zone → DNS → Edit**，在 **Zone Resources** 里仅包含第一步的区域。创建后复制令牌。[创建 API 令牌](https://developers.cloudflare.com/fundamentals/api/get-started/create-token/)
4. 用密码管理器生成至少 24 个可见 ASCII 字符且不含空格的随机密码。有 Node.js 时也可以运行下方命令生成 32 个字符。

   ```powershell
   node -e "console.log(require('node:crypto').randomBytes(24).toString('base64url'))"
   ```

## 2. 部署 Worker

### 方法一　Cloudflare 控制台

1. 打开 **Workers & Pages → Create application → Create Worker**，部署一个初始 Worker，例如命名为 `edge-dns-admin`。首次使用 Workers 时按控制台提示设置账户的 `workers.dev` 子域。
2. 打开 Worker 的 **Edit code / 编辑代码**，用 [src/index.js](src/index.js) 的全部内容替换默认代码，再点 **Deploy / 部署**。
3. 打开 **Settings / 设置 → Variables and Secrets / 变量和密钥**，按下表添加配置。点击部署应用设置。
4. 在 **Settings → Domains & Routes** 中打开 Worker 的 `workers.dev` 地址。保持 `edge.mouwei.dpdns.org` 作为被管理的 DNS 记录，管理页通过独立的 Worker 地址访问。[通过控制台创建 Worker](https://developers.cloudflare.com/workers/get-started/dashboard/) · [Worker 密钥](https://developers.cloudflare.com/workers/configuration/secrets/) · [workers.dev 地址](https://developers.cloudflare.com/workers/configuration/routing/workers-dev/)

| 名称 | 类型 | 值 |
| --- | --- | --- |
| `CF_API_TOKEN` | Secret | 第 1 节创建的 DNS API 令牌 |
| `CF_ZONE_ID` | Secret | 实际管理该记录的 Zone ID |
| `ADMIN_PASSWORD` | Secret | 第 1 节生成的网页登录密码 |
| `DNS_RECORD_NAME` | Text | `edge.mouwei.dpdns.org` |
| `DNS_TTL` | Text | `60` |

### 方法二　用 Wrangler 部署

安装 Node.js 后，从仓库根目录进入 `cloudflare-edge-dns`。部署配置已包含域名和 TTL。CLI 会在每条 `secret put` 命令运行后提示输入对应值。首次部署要填齐配置后才能登录管理页。[通过 CLI 部署 Worker](https://developers.cloudflare.com/workers/get-started/guide/) · [Worker 密钥](https://developers.cloudflare.com/workers/configuration/secrets/)

```powershell
cd cloudflare-edge-dns
npx.cmd wrangler login
npx.cmd wrangler deploy
npx.cmd wrangler secret put CF_API_TOKEN
npx.cmd wrangler secret put CF_ZONE_ID
npx.cmd wrangler secret put ADMIN_PASSWORD
```

打开部署输出中的 HTTPS 地址，例如 `https://edge-dns-admin.你的账户子域.workers.dev`。以后更新代码时，在项目目录重新运行 `npx.cmd wrangler deploy`。macOS 和 Linux 将命令中的 `npx.cmd` 换成 `npx`。

## 3. 设置并验证优选 IP

1. 在浏览器的登录提示中输入用户名 `admin` 和设置的密码。页面会读取当前记录。
2. 输入单个 IPv4 或 IPv6 地址并保存。输入框填写 IP 本身，端口在客户端配置中填写。
3. 页面显示保存成功后，检查公共 DNS。下面两条命令从 Cloudflare 公共解析器查询 A 和 AAAA，只有当前所选地址族应返回记录。

```powershell
nslookup -type=A edge.mouwei.dpdns.org 1.1.1.1
nslookup -type=AAAA edge.mouwei.dpdns.org 1.1.1.1
```

旧地址可能保留到解析器或客户端缓存过期。60 秒是新记录的 TTL，之前缓存的旧记录仍受原 TTL 影响。切换 IPv4 / IPv6 时，Cloudflare 会在同一批次删除旧类型并创建新类型，两个结果的 DNS 传播时间可能不同。[Cloudflare DNS TTL](https://developers.cloudflare.com/dns/manage-dns-records/reference/ttl/) · [DNS 批量操作](https://developers.cloudflare.com/api/resources/dns/subresources/records/methods/batch/)

如果页面提示找不到记录，请从第 1 节创建初始记录。若报告 CNAME、橙云或多条同名 A / AAAA，请先到 **DNS → Records** 核对用途并确认保留一条仅 DNS 的 A 或 AAAA。若保存失败，核对 Zone ID、令牌的区域范围与权限。

用于 Argo / WS TLS 客户端时，把 `edge.mouwei.dpdns.org` 填到**连接地址**。TLS SNI 和 WebSocket Host 仍填实际服务的域名，例如 Cloudflare Tunnel 的 Public Hostname。连接是否可用还取决于所填优选 IP、服务域名、端口和客户端网络。

## 本地测试

在 `cloudflare-edge-dns` 目录运行 `npm test`。测试使用模拟的 Cloudflare DNS API。
