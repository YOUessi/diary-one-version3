# DiaryOne 原生全集成 · V08

这个工程以 2026 年 11 月 15 日交付的 `DiaryOne_NativeIntegration_20261115.zip` 为底本。原生客户端位于 `nexleap-native-integrated`，服务端位于 `diary-one-method/services/bff` 和 `diary-one-method/services/algorithm/algorithm`。根目录的 R31 清单记录原附件的内容和历史测试。

## 运行原生 App

在 `nexleap-native-integrated` 运行 `pod install --deployment`，打开 `DiaryOne.xcworkspace` 并选择 `DiaryOneNativeIntegrated`。随包的 `Podfile.lock` 固定了本次构建的依赖，包括 ONNX Runtime 1.20.0 和 GoogleSignIn 8.0.0。

```sh
cd nexleap-native-integrated
python3 scripts/native_package_preflight.py --require-pods
DIARY_ONE_TEST_DESTINATION='platform=iOS,id=<iPhone UDID>' \
  bash scripts/verify_native_integration_mac.sh \
  DEVELOPMENT_TEAM='你的团队标识' DIARY_ONE_NATIVE_BUNDLE_ID='你的测试应用标识'
```

运行时填写实际的 iPhone UDID、团队标识和测试应用标识。测试应用标识可独立于已有 App。归档使用 `scripts/archive_native_integration_mac.sh`，通过 `DIARY_ONE_BUNDLE_ID` 和 `DIARY_ONE_BUILD_NUMBER` 指定应用标识与构建号。

## 云端 Chapter

BFF 和 worker 使用 `ALGORITHM_CONTRACT_MODE=native_v08`。启动算法服务前，将 `DIARY_ONE_X02_EDITOR=product_v1` 设置到该服务的进程环境中。BFF 的 `X02_BASE_URL` 应指向实际算法服务。部署参数见两个服务各自的 `.env.example`。

App 期望算法健康接口返回 `editorPolicy=EXPERIENCE_HIGHLIGHTS_NATURAL_COPY_V08` 和 `editorRevision=REGION_ACTIVITY_THEME_GROUPS_V08_R6_06`，成片入口为 `/x02/v0.4.1/preview`。线上生成需要服务端自己的模型凭据。
