# R29 可选算法 SDK

本目录完整保留 `E:\AI耳机\乃胜\DiaryOne_Algorithms_Only_20261112`，用于算法复用和来源追溯，不是正式 App 或 BFF 的启动目录。

## 与主服务的关系

- 正式 App 打包入口仍是包根目录 `nexleap-native-integrated`。
- 主后端和算法仍是 `diary-one-version3--4/services`。
- 产品默认合同仍是 `native_v08`。
- `DiaryOne_Algorithms_Only_20261112/cloud/diary_one_ci/direct_vlm.py` 是独立变体：中文语言校验失败时对整个输入做有限重试。
- 主服务 Direct VLM 允许在不重复发送图片的情况下执行文本修复。两种策略均保留，但不能互相覆盖或在同一运行模式中混用。

SDK 中的 `mobile` 是算法适配源码，不是最终前端，不得替代 `nexleap-1029-main`，也不得作为本次 Xcode 打包入口。

原始完整性以 SDK 内 `CHECKSUMS.sha256` 为准；60 条记录已在 R29 合并时逐项核验。

完整 OneCall 交接的 API、集成、图库及测试边界文档保存在 `../docs/naisheng-onecall-20261112`。其 415 个服务端源码文件已全部映射到主 `services`，缺失 0；旧 Expo App 未进入正式前端，避免形成第二个打包入口。
