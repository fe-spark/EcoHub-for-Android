# EcoHub for Android

[![Release](https://img.shields.io/github/v/release/fe-spark/EcoHub-for-Android)](https://github.com/fe-spark/EcoHub-for-Android/releases)
[![Download APK](https://img.shields.io/badge/Download-.apk-green?logo=android&logoColor=white)](https://github.com/fe-spark/EcoHub-for-Android/releases/latest)
[![Flutter](https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white)](https://flutter.dev/)

[EcoHub](https://github.com/fe-spark/EcoHub) 的 Android 原生客户端（基于 Flutter 构建，当前版本 `1.2.2+14`）。

> [!NOTE]
> 本仓库是 EcoHub 的客户端，不提供、不存储任何影视资源。安装后需配置并接入 EcoHub 软件源（服务端 v3.4+），方可浏览与观影。

相关项目：[EcoHub 主仓库（服务端 + Web）](https://github.com/fe-spark/EcoHub) · [EcoHub for OHOS](https://github.com/fe-spark/EcoHub-for-OHOS)

---

## 下载安装

- [下载最新版本 APK](https://github.com/fe-spark/EcoHub-for-Android/releases/latest)
  - 主流设备下载 `*-arm64-v8a.apk`
  - 较旧设备下载 `*-armeabi-v7a.apk`
  - 另有 `*-x86_64.apk`
- [查看历史版本与更新说明](https://github.com/fe-spark/EcoHub-for-Android/releases)

---

## 核心能力

- **源配置与登录解耦**：`ServerConfigPage` 仅负责配置与探测软件源地址（`GET /api/config/basic`）；站点开启前台登录访问时跳转独立 `LoginPage`（`POST /api/login`，Cookie 会话）。
- **云端收藏与观看历史**：
  - **已登录**：收藏走 `/api/account/favorites`，历史走 `/api/account/history` 分页接口（支持 `baseRevision` 与 HTTP `409` 冲突重试、下架占位展示与手动删除）。
  - **未登录**：隐藏收藏入口与角标；观看历史使用本地按源隔离存储（`film_history@<scope>`）。
  - **切换源 / 账户**：显式重置内存缓存，不同源与账号相互隔离。
- **多线路静默测速**：进入多线路影片时后台串行测速（单源上限 `512 KB` / `1800ms`），支持 301/302 重定向链与 query 鉴权透传，不自动切源、不中断进行中的测速；选集后自动单独重测当前线路并聚焦。
- **观影体验**：支持弹幕、画中画（PiP）、DLNA 投屏、倍速与缩放、云端 M3U8 广告过滤（实验性）以及站点心跳与异常重连守卫。

---

## 配置软件源

客户端的影视列表、分类、搜索和播放地址均由 EcoHub 软件源提供。

### 获取地址

- **自建部署（推荐）**  
  按照 [EcoHub 部署与运维指南](https://github.com/fe-spark/EcoHub/blob/main/docs/deploy.md) 部署 EcoHub 服务端，直接使用站点根地址：

  ```text
  http://<服务器 IP 或域名>:3000
  ```

  若已配置 HTTPS 或反向代理，格式为 `https://<域名>`。

- **他人分享**  
  亦可填入他人已部署或公开的 EcoHub 站点地址。示例：`https://eco.fe-spark.cn`。

### 在 App 中配置

1. 打开应用。首次启动、未配置源或连接失效时，将进入「软件源配置页」。
2. 在「软件源地址」中输入站点根地址（未填写协议时默认补全为 `https://`，末尾 `/api` 会自动裁剪），或点击下方历史记录快速填入。
3. 点击「开始观影」（重连模式为「重新接入」），应用将请求 `GET /api/config/basic` 探测连通性与登录要求。
4. 若站点公开可直接进入首页；若开启前台需登录访问，将自动跳转独立「登录页」，使用账号与密码登录（`POST /api/login`，不再支持地址拼接 `?key=` 方式）。
5. 接入后可在「我的」页查看站点卡片与独立账号卡片，随时切换软件源或登录 / 退出账号。

---

## 页面与目录概览

路由定义见 [lib/main.dart](lib/main.dart)：

| 路由 | 页面文件 | 说明 |
| --- | --- | --- |
| `/` | `lib/pages/splash_page.dart` | 启动页，校验本地源与会话有效性 |
| `/server_config` | `lib/pages/server_config_page.dart` | 独立软件源配置页（含内联快捷历史与管理弹窗） |
| `/login` | `lib/pages/login_page.dart` | 独立账号登录页（展示目标站点名称与 Logo） |
| `/main` | `lib/pages/main_scaffold_page.dart` | 主框架（推荐、榜单/片库、更新、我的） |
| `/search` | `lib/pages/search_page.dart` | 搜索页 |
| `/filter` | `lib/pages/filter_page.dart` | 分类筛选页 |
| `/daily_updates` | `lib/pages/daily_updates_page.dart` | 每日更新页 |
| `/play` | `lib/pages/play_page.dart` | 播放页（多线路测速、选集、弹幕、投屏、PiP） |
| `/history` | `lib/pages/history_page.dart` | 观看历史页（云端分页 / 本地双模式） |
| `/favorite` | `lib/pages/favorite_page.dart` | 我的收藏页（仅登录后可用） |
| `/custom_player` | `lib/pages/custom_player_page.dart` | 自定义播放链接页 |
| `/settings` | `lib/pages/settings_page.dart` | 设置页（画中画、连播、弹幕、广告过滤、缓存） |
| `/tip` | `lib/pages/tip_page.dart` | 赞赏页 |
| `/about` | `lib/pages/about_page.dart` | 关于页 |

核心服务与工具：
- `lib/api/http_client.dart`、`lib/api/film_api.dart`、`lib/services/server_compat.dart`：统一接口映射与 `GET/POST/PUT/DELETE` Cookie 会话客户端。
- `lib/utils/auth_cookie_util.dart`、`lib/utils/server_config_manager.dart`：Cookie 解析与按源隔离会话持久化。
- `lib/utils/favorite_manager.dart`、`lib/utils/history_manager.dart`：收藏与历史状态管理、缓存隔离与 `409` 并发重试。
- `lib/services/play_source_probe_utils.dart`、`lib/services/play_source_probe.dart`、`lib/utils/play_source_prefer_controller.dart`：多线路静默测速与切源单测。
- `lib/utils/site_heartbeat.dart`、`lib/utils/source_guard.dart`：站点状态心跳与异常拦截。

---

## 推荐

### 服务器

| 服务商 | 说明 | 链接 |
| --- | --- | --- |
| CloudCone | 1. 演示站点所用服务商<br>2. 高性价比 VPS，磁盘 I/O 不受限 | [前往选购](https://app.cloudcone.com/?ref=14393) |

### 网络服务

| 服务商 | 特点 / 价格 | 链接 |
| --- | --- | --- |
| 良心云 | 低至 2 元/月<br>新用户注册即获体验流量 | [前往注册](https://xn--9kqz23b19z.com/#/register?code=xAmvfdic) |
| 赔钱机场 | 低至 1.5 元/月<br>适合高流量与备用需求 | [前往注册](https://xn--mes358aby2apfg.com/register?code=FA4xlzHD&cover=sfw) |
| 轻语机场 | 适合长期稳定 | [前往注册](https://www.lajiaoyun.xyz/#/register?code=oLA3JOfG) |

---

## 本地开发

本地需安装 [Flutter SDK](https://flutter.dev/docs/get-started/install)。

```bash
flutter pub get
flutter analyze --no-pub
flutter test --no-pub
flutter run
flutter build apk --release --split-per-abi
```

历史复刻规格归档见 [docs/OHOS-parity-implementation.md](docs/OHOS-parity-implementation.md)（架构变更前基线，最新现状以本文档为准）。

---

## 开源许可

本项目遵循 [PolyForm Noncommercial 1.0.0](./LICENSE) 协议。
