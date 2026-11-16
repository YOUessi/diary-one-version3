# 乃胜来源快照：仅追溯，不部署

`naisheng_snapshot_20261114` 是 `E:\AI耳机\乃胜` 的逐文件只读追溯副本，共 787 个文件。它用于证明没有遗漏来源内容，不是第二套运行时。

禁止从该目录执行以下操作：

- 不得从其中的 Expo App 打包本次 App；
- 不得从其中启动 BFF、Worker 或算法服务；
- 不得用其中同名文件覆盖主 `services`；
- 不得把 baseline 当成当前产品实现。

正式入口：

- App：包根目录 `nexleap-native-integrated`
- 最终前端基线：包根目录 `nexleap-1029-main`
- BFF／Worker／主算法：`diary-one-version3--4/services`
- 独立可选算法 SDK：`diary-one-version3--4/sdk/DiaryOne_Algorithms_Only_20261112`

完整逐文件映射、字节数与 SHA-256 位于包根目录 `NAISHENG_COVERAGE_MANIFEST_R30.json`。
