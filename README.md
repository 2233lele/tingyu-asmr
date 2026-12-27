# 听羽（Server 版）

ASMR 音声作品记录 App，带云同步。暖白界面，封面为中心，手机与平板适配。

两个版本：
- **Local 版**（`main` 分支，`tingyu-local.apk`）：数据只存本机，导入 / 导出备份
- **Server 版**（`server` 分支，`tingyu-server.apk`）：可连接自建服务器，多设备同步

## 功能

- 作品库：状态筛选（想听 / 在听 / 已听完 / 搁置 / 弃坑）、收藏、自建分类、统计
- 搜索添加：RJ 号直达、作品名、声优、社团；标题有中文自动用中文，没中文用日文原文，不机翻
- 作品详情：社团 / 声优 / 标签可点，状态、10 星评分、收藏、分类、短评，试听、购买链接
- 管理页「云同步」卡片：填写服务器地址与密码，自动同步 / 立即同步 / 改密码
- 简体中文 / 繁體中文 / 日本語 / English；浅色 / 深色 / 跟随系统；平板适配

## 自建服务器

Server 版需要一个自己的后端，推荐 Cloudflare Pages + KV（免费额度够个人用）：

1. 注册 Cloudflare，创建一个 KV 命名空间（如 `tingyu-data`）
2. 创建 Pages 项目，把 KV 绑定到项目（绑定名自定，如 `DATA`）
3. 后端代码不用自己写：`main` 分支的 `server/worker.js` 就是现成的，部署步骤见 `main` 分支 `server/README.md`。它提供接口：
   - `GET /api/asmr-data`：校验密码头，返回 KV 里的数据 JSON
   - `PUT /api/asmr-data`：校验密码头，把请求体 JSON 存入 KV
   - `POST /api/password`：校验旧密码，更新密码哈希
4. 密码只存 SHA-256 哈希在 KV，不要明文；接口无密码或错密码返回 401
5. 部署后得到地址（如 `your-project.pages.dev`，不用自有域名）
6. App 管理页点「云同步」，填地址（只填域名即可）和密码，点立即同步

数据合并规则：记录按 id、更新时间新者胜，删除用墓碑同步，分类取并集。

## 构建

```bash
flutter pub get
flutter build apk --release
```
