# 听羽网页版

纯 ASMR 网页版，与线上版 App 共用同步数据。部署到 Cloudflare Pages：

1. 创建 Pages 项目，上传本文件夹（`index.html` + `_worker.js`）。
2. 绑定 KV 命名空间，变量名 `DATA`（与 `server/` 后端可用同一个 KV）。
3. 设置机密 `SYNC_PASSWORD` 为同步密码（至少 12 位，与后端一致）。
4. 打开 Pages 地址，输入密码进入；右上角可退出（只清本机保存的密码）。

接口：`GET/PUT /api/asmr-data`、`POST /api/password`、`/api/dlsite` 搜索代理，
均校验密码头 `X-Sync-Password`，错密码返回 401。
