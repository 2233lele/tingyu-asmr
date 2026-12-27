# 听羽后端（自建服务器）

Server 版 App 需要一个自己的后端才能多设备同步。这里是一份可直接部署的
Cloudflare Worker 代码：[`worker.js`](worker.js)。免费额度够个人用，
不用自有域名，部署后用 Cloudflare 给的子域名即可。

## 部署步骤

1. 注册 [Cloudflare](https://dash.cloudflare.com/)（免费）。
2. 创建 KV 命名空间：控制台 → 存储和数据库 → KV → 创建命名空间，
   名字随便，如 `tingyu-data`。
3. 创建 Worker：控制台 → Workers 和 Pages → 创建 → Worker，
   把 `worker.js` 的内容粘贴进去并部署。
   （也可以用 Pages 高级模式：把文件改名为 `_worker.js` 放在项目根目录。）
4. 绑定 KV：Worker 设置 → 绑定 → 添加 KV 命名空间，
   **变量名填 `DATA`**，选第 2 步建的命名空间。
5. 设置初始密码：Worker 设置 → 变量和机密 → 添加机密，
   名称 `SYNC_PASSWORD`，值填你自己的同步密码（至少 6 位）。
   不要把密码写进代码或提交到仓库。
6. 部署后得到地址，如 `your-worker.your-name.workers.dev`。
7. 打开 Server 版 App → 管理页「云同步」，填地址（只填域名即可）
   和密码，点立即同步。之后可在 App 里改密码，
   新密码只存 SHA-256 哈希在 KV 里。

## 接口说明

| 接口 | 方法 | 说明 |
| --- | --- | --- |
| `/api/asmr-data` | GET | 校验密码头，返回 KV 里的数据 JSON |
| `/api/asmr-data` | PUT | 校验密码头，把请求体 JSON 存入 KV |
| `/api/password` | POST | 校验旧密码，更新密码哈希 |

- 密码头三选一：`X-Sync-Password`、`X-GalLog-Password`、
  `Authorization: Bearer <密码>`；无密码或错密码返回 401。
- 数据合并在 App 端做：记录按 id、更新时间新者胜，
  删除用墓碑同步，分类取并集；后端只负责存取整份 JSON。

## 注意

- 这是个人同步后端，不要公开你的地址和密码；
  谁拿到密码谁就能读写你的库。
- Local 版不需要后端，数据只存本机。
