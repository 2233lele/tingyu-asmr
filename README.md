# 听羽

ASMR 音声作品记录 App。暖白界面，封面为中心，手机与平板适配。
标题有中文自动用中文（官方简中 > 官方繁中），没中文用日文原文，不机翻；
标签中文词典优先，没有保持原文。

## 两个版本

| 版本 | 源码 | 安装包 | 说明 |
| --- | --- | --- | --- |
| 本地版 | [`local/`](local/) | `tingyu-local.apk` | 数据只存本机，导入 / 导出备份，不需要服务器 |
| 线上版 | [`online/`](online/) | `tingyu-online.apk` | 连接自己搭建的服务器，多设备同步；管理页有「云同步」卡片直接填写 |

两个版本 App 名字都叫「听羽」，功能相同，区别只有线上版多云同步。
没有隐藏入口：本地版没有同步功能，线上版同步入口就在管理页明面上。

另有：
- [`web/`](web/)：网页版（纯 ASMR），部署到 Cloudflare Pages 后浏览器打开，
  与线上版 App 共用同一份同步数据。
- [`server/`](server/)：自建服务器后端代码（Cloudflare Worker + KV）。

## 功能

- 作品库：想听 / 在听 / 已听完 / 搁置 / 弃坑、收藏、自建分类、统计
- 搜索添加：一个搜索框，RJ 号直达、作品名、声优、社团
- 作品详情：社团 / 声优 / 标签可点，状态、10 星评分、收藏、分类、短评，
  试听、购买链接；打开详情自动更新，RJ 号变更自动跟随
- NSFW 红标仅详情页显示，开关默认关
- 简体中文 / 繁體中文 / 日本語 / English；浅色 / 深色 / 跟随系统；平板适配

## 线上版怎么用

线上版需要一个自己的服务器（后端），免费额度够个人用，不用自有域名：

1. 按 [`server/README.md`](server/README.md) 部署后端：
   Cloudflare 建 KV → 部署 `server/worker.js` → 绑定 KV（变量名 `DATA`）
   → 设置机密 `SYNC_PASSWORD` 为你的同步密码。
2. 部署后得到地址，如 `your-worker.your-name.workers.dev`。
3. 打开线上版 App → 管理页「云同步」→ 填地址（只填域名即可，自动补 https）
   和密码 → 点立即同步。之后自动同步，也可在 App 里改密码。
4. 网页版（可选）：把 [`web/`](web/) 部署到 Cloudflare Pages，
   同样绑定 KV（变量名 `DATA`）并设置 `SYNC_PASSWORD`，
   浏览器打开 Pages 地址，输入密码即可，与 App 数据互通。

注意：不要公开你的服务器地址和密码，谁拿到密码谁就能读写你的库。
本地版不需要以上任何步骤。

## 构建

```bash
cd local   # 或 online
flutter pub get
flutter build apk --release
```
