### 更新说明 (v1.3.1)

- **遥测开关默认关闭**：`TelemetryConfig.analyticsEnabled` 默认值改为 `false`，未开启遥测或未同步配置前不再上报统计请求。
- **平台标识完善**：请求头 `User-Agent` 按平台区分为 `EcoHub-Android/<version>` 与 `EcoHub-iOS/<version>`，便于服务端准确识别客户端与系统类型。
- **去重首页埋点**：移除首页初始化阶段重复的 `IndexPage` 浏览上报，避免首屏 PV 重复计数。
