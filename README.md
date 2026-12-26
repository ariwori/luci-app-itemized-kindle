# luci-app-itemized-kindle

给 ImmortalWrt / OpenWrt 的 LuCI 添加一个 **Itemized 冰箱看板管理页**，把 Itemized 中选定位置树里的在库物品生成适合 Kindle 浏览器查看的黑白静态页面。

数据全部通过 Itemized HTTP API 获取，不直接读取 Itemized 数据库。

![Itemized 冰箱看板](screenshots/itemized-kindle.png)

## 功能

- 查看看板是否启用、页面是否已生成、自动刷新和最近生成时间
- 查看看板 Web 后端（Nginx 或 uhttpd）和监听端口
- 启用、停用看板，并同步启停后台定时服务
- 立即重新生成看板页面
- 可调看板页面自动刷新和后台数据重新生成间隔（1–1440 分钟），由看板插件直接管理定时服务
- 选择看板显示的根位置及其所有子位置
- 配置 Itemized API 地址和 HTTPS 自签证书选项
- 直接粘贴 Itemized Personal API Token，或通过浏览器配对获取
- 修改看板监听端口；端口冲突时拒绝切换并恢复原端口
- Nginx 不可用时自动切换到 uhttpd；Nginx 恢复后自动切回
- Token 配对链接优先使用非回环的 Itemized API 地址，否则回退到反向代理检测和 8080 直连
- 看板状态每 10 秒自动刷新

## 前提

- 路由器上已经部署 Itemized，并有可用的 Itemized API（默认 `http://127.0.0.1:8080`）
- 已安装 LuCI，使用 JS 视图（在 ImmortalWrt 25.12.2 / LuCI 上测试）
- 至少有一个可用的 Web 服务：
  - 已安装并运行的 Nginx（优先）
  - 已安装的 uhttpd（LuCI 通常由它提供，可作为看板兜底）
- 已安装 `curl` 和 `jq`
- Itemized API Token：可以在页面中直接粘贴或通过配对获取，也可以手动写入 `/etc/itemized-kindle/api-token`

本插件不管理 Itemized 主程序的服务本身，也不依赖 `luci-app-itemized`，不读取 Itemized 服务的环境变量。Itemized 主程序的启动、停止和开机自启可以用 [luci-app-itemized](https://github.com/ariwori/luci-app-itemized) 管理。

## 安装

### 直接部署

在仓库根目录执行：

```sh
./install.sh root@192.168.50.2
```

然后刷新 LuCI，菜单应该出现在 **服务 → Itemized 看板**。

首次安装后如果菜单没有出现，退出 LuCI 后重新登录一次。新插件的访问组需要重新登录才会进入当前会话。

如果之前安装过包含看板功能的旧版 `luci-app-itemized`，建议先更新旧插件到纯服务管理版本，再安装本插件，避免两个页面同时管理看板。

安装脚本会复制看板 UI、后端脚本、jq 模板、Nginx 模板和停用页，初始化 `/etc/config/itemized_kindle`，设置 Web 管理器 cron 任务，启用看板定时服务，并尝试应用 Web 后端。没有 Token 时不会中止安装，可以在页面里直接粘贴或通过配对获取。

### 通过 OpenWrt SDK 构建

```sh
cd openwrt/package
git clone https://github.com/ariwori/luci-app-itemized-kindle.git
cd ..
make menuconfig   # 选中 LuCI -> Applications -> luci-app-itemized-kindle
make package/luci-app-itemized-kindle/compile V=s
```

安装包在 postinst 中执行同一个 `setup.sh`。手动安装脚本和安装包都使用相同的运行文件。

### 手动复制

```sh
tar -C htdocs -cf - luci-static | ssh root@192.168.50.2 'tar -x -o -f - -C /www'
tar -C root -cf - . | ssh root@192.168.50.2 'tar -x -o -f - -C /'
ssh root@192.168.50.2 '/usr/share/luci-app-itemized-kindle/setup.sh'
ssh root@192.168.50.2 'rm -f /tmp/luci-indexcache*; /etc/init.d/rpcd reload'
```

## 使用

打开 **服务 → Itemized 看板**。

### 看板 URL

默认地址为：

```text
http://192.168.50.2:8081/
```

在 Kindle 上，将“冰箱看板”启动条目指向这个地址即可。修改端口后，Kindle 端的地址也要同步修改。

看板页面效果（示例数据）：

![示例看板](screenshots/preview-sample.png)

### API Token

可以直接在页面的 API Token 一行粘贴 Personal API Token，然后点击“保存 Token”。页面会把 Token 写入仅 root 可读的临时文件 `/etc/itemized-kindle/token.new`，由辅助脚本校验并原子替换 `/etc/itemized-kindle/api-token`（权限 `600`），随后立即重新生成看板。输入框不会回显已保存的 Token。

也可以点击“获取 Token”或“重新获取 Token”，通过浏览器配对获取：

1. 插件通过 Itemized 的 `/api/auth/pairing` 发起配对；
2. 页面显示一个 Itemized 批准链接和配对码；
3. 在 Itemized 中登录并批准；
4. 插件通过同一配对流程把 Token 写入 `/etc/itemized-kindle/api-token`（权限 `600`）；
5. 浏览器不会拿到 Token 明文。

配对 API 请求使用“Itemized API 地址”。浏览器配对链接优先使用该地址（如果它不是回环地址）；如果该地址是 `127.0.0.1`、`localhost` 等回环地址，则由看板插件检测反向代理地址，反向代理不可用时使用直连 `8080`。

直接保存或重新获取都会替换本地 Token。旧 Token 如需清理，可以在 Itemized 的 **Settings → API Tokens** 中吊销。

也可以手动写入：

```sh
ssh root@192.168.50.2 'umask 077; mkdir -p /etc/itemized-kindle; chmod 700 /etc/itemized-kindle'
ssh root@192.168.50.2 'umask 077; cat > /etc/itemized-kindle/api-token; chmod 600 /etc/itemized-kindle/api-token'
```

输入 Token 后按 Ctrl-D 结束。不要把 Token 提交到仓库、截图或聊天记录。

### 看板设置

| 设置 | 说明 |
| --- | --- |
| 显示位置 | 看板根位置；默认 `客厅 > 冰箱`。显示该位置及其所有子位置，标题自动生成 |
| Itemized API 地址 | Base URL，默认 `http://127.0.0.1:8080`；也可以填写 `https://192.168.50.2:9443`。非回环地址也会用于 Token 配对链接 |
| 看板端口 | 默认 `8081`。修改后立即切换监听端口；被占用时拒绝并恢复原端口 |
| 刷新间隔 | 页面自动刷新和后台定时服务重新生成数据的间隔（分钟），默认 `1`，范围 `1`–`1440` |
| HTTPS 证书 | 忽略证书校验，仅用于自签证书 |

保存设置后，如果看板处于启用状态且已有 Token，会立即重新生成页面；修改刷新间隔会同时重启后台定时服务。

### 启用/停用

- **停用看板**：创建 `/etc/itemized-kindle.disabled` 并停止后台定时服务。生成脚本立即停止更新页面；Nginx 在端口上返回 HTTP 503 和停用页，uhttpd 返回停用页。停用页每 60 秒自动重试。即使路由器重启，停用状态下定时服务也不会启动。
- **启用看板**：删除标记、立即重新生成，然后启动后台定时服务。如果 API 或 Token 出错，会恢复停用标记、停止服务并报错。
- 这里控制的是路由器端看板。Kindle 设备上已经打开的全屏应用不会被远程退出；下一次页面刷新时会显示停用页。Kindle 的睡眠和退出仍需在设备上操作。

![看板停用页](screenshots/board-disabled.png)

## Web 后端与端口

### Nginx / uhttpd 自动选择

看板管理器每 `web_backend` 选项决定使用哪个 Web 服务：

- `auto`：优先 Nginx；Nginx 不可用时使用 uhttpd。
- `nginx`：强制 Nginx。
- `uhttpd`：强制 uhttpd。

同一时间只允许一个后端监听看板端口。管理器每分钟由 cron 执行一次 `apply`；启用、停用、修改端口时也会立即触发。

- Nginx 模式把模板生成到 `/etc/nginx/conf.d/itemized-kindle.conf`。
- uhttpd 模式使用独立的 `uhttpd.itemized_kindle` 配置节，根目录为 `/srv/itemized-kindle-uhttpd`，其中 `index.html` 软链接到当前看板页或停用页。
- 切换时会移除另一个后端的配置，因此不会同时占用端口。

### 端口冲突

端口被其他程序占用时，管理器只检测并报告：

- 不会抢占端口，也不会结束占用端口的进程；
- 页面“看板 Web”显示“端口 X 被占用”；
- “立即刷新”和“启用看板”等操作暂时禁用；
- 可以在页面中修改端口；如果新端口仍被占用，插件会恢复原来的端口和 Web 配置。

如果直接修改 UCI，等价操作为：

```sh
uci set itemized_kindle.board.port='8081'
uci commit itemized_kindle
/usr/local/bin/itemized-kindle-web.sh apply
```

### 反向代理不可用

管理器会检查 Nginx 是否运行，以及 `/etc/nginx/conf.d/itemized.conf` 中定义的反向代理端口是否正在监听：

- 反向代理可用时，确保 LAN 到 `8080` 的防火墙规则存在，防止绕过 HTTPS 直接访问 Itemized。
- 反向代理不可用时，删除该规则，允许局域网直连 Itemized 的 `8080`，并把使用回环 API 地址时的 Token 配对链接回退到直连地址。

因此，**Nginx 不可用期间，Itemized 的 8080 会临时对局域网开放**。Nginx 恢复后管理器会自动恢复拦截规则。

![uhttpd 回退和直连 8080](screenshots/web-fallback.png)

## 数据来源

看板通过以下两个只读 API 获取数据：

- `GET /api/locations`
- `GET /api/items?status=in_stock`

在看板设置中选择的根位置及其所有子位置会被读取：

- 根位置默认为 `客厅 > 冰箱`。
- 所选根位置自身或子树中任意位置带有 `is_freezer=1`，则该位置及其以下归入“冷冻”，其余归入“冷藏”。
- 只统计 API 返回、状态为 `in_stock` 的物品。
- 同一商品、同一规格合并，数量为物品数，到期日取最早的非空日期。
- 分类字段不参与筛选。
- 标题由所选位置的父位置名和位置名拼接（例如 `客厅` + `冰箱` → `客厅冰箱`）。
- 没有在库物品的位置显示“暂无食材”。

看板页面按设置的刷新间隔自动刷新。后台由插件自有的 procd 定时服务 `itemized-kindle` 负责生成：服务启动时立即生成一次，成功后休眠 `刷新间隔 × 60` 秒再生成；如果 API 或 Token 暂时不可用，60 秒后重试。停用看板会停止服务，启用看板会启动服务；修改刷新间隔并保存会重启服务，使新间隔立即生效。默认刷新间隔为 1 分钟。

生成脚本先写临时 HTML，成功后原子替换，API 或 Token 出错时保留原页面。保存设置、启用看板、手动刷新、直接保存 Token 和 Token 配对成功后会立即重新生成页面。

## 文件

| 路径 | 用途 |
| --- | --- |
| `/www/luci-static/resources/view/itemized-kindle.js` | LuCI 页面 |
| `/usr/share/luci/menu.d/luci-app-itemized-kindle.json` | 菜单 |
| `/usr/share/rpcd/acl.d/luci-app-itemized-kindle.json` | 最小权限 ACL |
| `/usr/share/luci-app-itemized-kindle/setup.sh` | 安装/升级初始化脚本 |
| `/etc/init.d/itemized-kindle` | 看板定时服务（procd），随看板启停 |
| `/usr/local/bin/itemized-kindle-daemon.sh` | 定时服务循环：立即生成，成功后按刷新间隔休眠，失败 60 秒重试 |
| `/usr/local/bin/itemized-kindle-render.sh` | 调用 API、组装数据并原子生成页面 |
| `/usr/local/bin/itemized-kindle-web.sh` | Nginx / uhttpd 后端、端口和防火墙管理 |
| `/usr/local/bin/itemized-kindle-status.sh` | 插件状态汇总 |
| `/usr/local/bin/itemized-kindle-locations.sh` | 读取位置列表 |
| `/usr/local/bin/itemized-kindle-pair-start.sh` | 发起 Token 配对 |
| `/usr/local/bin/itemized-kindle-pair-poll.sh` | 检查配对并写入 Token |
| `/usr/local/bin/itemized-kindle-board-enable.sh` | 启用看板 |
| `/usr/local/bin/itemized-kindle-board-disable.sh` | 停用看板 |
| `/usr/local/bin/itemized-kindle-board-port.sh` | 修改端口并在冲突时回滚 |
| `/usr/local/bin/itemized-kindle-board-token.sh` | 校验并保存页面直接输入的 Token |
| `/usr/local/lib/itemized-kindle/luci-api.sh` | API 公共函数 |
| `/usr/local/lib/itemized-kindle/data.jq` | 位置树筛选、分区、合并与排序 |
| `/usr/local/lib/itemized-kindle/render.jq` | HTML 模板和渲染逻辑 |
| `/usr/local/lib/itemized-kindle/nginx-itemized-kindle.conf` | Nginx 配置模板 |
| `/srv/itemized-kindle/index.html` | 生成的看板 |
| `/srv/itemized-kindle/disabled.html` | 停用页 |
| `/srv/itemized-kindle-uhttpd/index.html` | uhttpd 兜底用的指向看板/停用页的软链接 |
| `/etc/nginx/conf.d/itemized-kindle.conf` | Nginx 模式下生成的配置 |
| `/etc/config/itemized_kindle` | 看板 UCI 配置 |
| `/etc/itemized-kindle/api-token` | Itemized API Token（权限 `600`） |
| `/etc/itemized-kindle/token.new` | 页面直接输入 Token 时的临时文件，保存后立即删除 |
| `/etc/itemized-kindle.disabled` | 存在时表示看板已停用 |

## 配置

配置文件为 `/etc/config/itemized_kindle`：

```text
config board 'board'
	option location '13'
	option api_url 'http://127.0.0.1:8080'
	option api_insecure '0'
	option port '8081'
	option web_backend 'auto'
	option refresh_interval '1'
```

| 选项 | 说明 |
| --- | --- |
| `location` | 看板根位置 ID；留空时回退到 `客厅 > 冰箱` |
| `api_url` | Itemized API 地址；非回环地址也会用于 Token 配对链接 |
| `api_insecure` | 为 `1` 时忽略 HTTPS 证书校验，仅用于自签证书 |
| `port` | 看板监听端口，默认 `8081` |
| `web_backend` | `auto`、`nginx` 或 `uhttpd` |
| `refresh_interval` | 页面自动刷新和后台重新生成间隔，单位分钟，默认 `1`，范围 `1`–`1440` |

环境变量 `ITEMIZED_API_URL`、`ITEMIZED_API_TOKEN`、`ITEMIZED_API_TOKEN_FILE` 和 `ITEMIZED_API_INSECURE` 可用于临时覆盖渲染配置，优先级高于 UCI。注意：定时服务执行时不会继承交互式 SSH 的环境变量。

## 诊断

```sh
ssh root@192.168.50.2 '/usr/local/bin/itemized-kindle-status.sh'
ssh root@192.168.50.2 '/usr/local/bin/itemized-kindle-web.sh status'
```

临时生成页面而不覆盖生产页面：

```sh
ssh root@192.168.50.2 'ITEMIZED_KINDLE_OUT=/tmp/kindle-test.html \
  /usr/local/bin/itemized-kindle-render.sh'
```

验证后删除 `/tmp/kindle-test.html`。

## 安全说明

- API Token 文件权限为 `600`，只由 root 运行的脚本读取；LuCI 页面不会显示明文。
- ACL 只授予看板页面需要的状态查询、脚本执行、`itemized_kindle` UCI 读写、Token 临时文件写入和定时服务重启权限。
- 看板 Nginx 配置默认只允许 `192.168.50.0/24` 和本机访问；uhttpd 兜底实例使用 `rfc1918_filter`。
- 本插件不直接访问 Itemized 数据库，也不修改 Itemized 的二进制文件或 `/etc/config/itemized`。
- Itemized 反向代理不可用时，8080 临时对局域网开放，详见“反向代理不可用”。恢复后会自动重新拦截。

## 许可

MIT
