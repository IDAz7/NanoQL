# NanoQL

![Platform](https://img.shields.io/badge/platform-iOS%2016%2B-blue)
![Swift](https://img.shields.io/badge/Swift-5.9-orange)
![License](https://img.shields.io/badge/license-MIT-green)

NanoQL 是 [青龙面板](https://github.com/whyour/qinglong) 的原生 iOS 客户端，使用 SwiftUI 从零编写，接口与青龙官方仓库对齐。

## 功能

- **定时任务**：服务端视图（筛选/排序规则与 Web 端一致）、运行/停止/启用/禁用、日志查看、置顶与拖动排序
- **环境变量**：增删改查、启用/禁用、批量导入、拖动排序
- **脚本管理**：文件浏览与编辑、运行脚本并实时查看输出
- **订阅管理**、**依赖管理**、**配置文件**、**应用管理**
- **仪表盘**：任务与系统状态概览（旧版面板自动降级）
- **备份与恢复**：本地导出/导入，支持 WebDAV 与 S3
- **多服务器**：多面板配置切换，登录状态持久化（Keychain）
- **主题**：多主题色、深色模式，iOS 26 Liquid Glass 适配
- **MCP 服务**：内置 MCP Server，可供 AI 工具调用面板能力

登录支持两种方式：面板账号密码（含两步验证）与 OpenAPI 应用令牌（Client ID / Secret）。

## 构建

### Xcode

```bash
git clone https://github.com/YoshichikaTokyo/NanoQL.git
cd NanoQL
open NanoQL.xcodeproj
```

选择 `NanoQL` scheme，配置自己的签名证书后即可真机运行。最低系统版本 iOS 16。

### GitHub Actions

仓库内置了云端构建工作流（`.github/workflows/build.yml`）：推送到 `main` 分支后自动在 macOS runner 上构建未签名 IPA，并上传为 `release-ipa` artifact，可自行下载后用任意签名工具安装。

也可以在本地用脚本构建（需要 macOS + Xcode）：

```bash
./scripts/build_ipa.sh
```

## 使用

1. 打开 App，添加你的青龙面板地址（如 `http://192.168.1.10:5700`）
2. 使用面板账号登录，或在面板「应用管理」中创建应用后使用 OpenAPI 令牌登录
3. 登录状态会保存在钥匙串中，下次打开自动恢复

## 致谢

- 功能设计参考 [AzureQL](https://github.com/Infinifar/AzureQL)
- 接口对齐青龙官方仓库 [whyour/qinglong](https://github.com/whyour/qinglong)

## 许可证

[MIT](LICENSE)
