# 原生 Apple 与 Google 登录接入

本轮新增 V4PlatformSignIn，并注入既有 V4IdentityGateway。现有登录按钮、页面、文案和导航保持原样。Apple 通过系统 AuthenticationServices 获取身份令牌，Google 通过 GoogleSignIn 8.0.0 获取身份令牌；随后调用 BFF /v1/auth/oauth，并以 /v1/auth/session 返回的账号作用域写入 Keychain。平台令牌不会作为日记上传凭据，也不会放入页面模型。

Apple 请求带随机 state，返回 state 不匹配时拒绝继续。取消登录会清理待完成的 Apple 回调并使当前授权失效；授权或换取会话晚返回时，已有代次和取消检查阻止其写入新会话。Google 回调在接入根视图的 onOpenURL 转交 SDK。未安装 SDK、缺少公开配置或缺少回调 scheme 时明确不可用，不退回演示登录。取消操作不会冒充成功，也不等于可以强制关闭已经打开的平台系统界面。

## 当前平台配置

用户确认 Apple／Google 尚未配置。本次没有填写真实 Client ID，没有开通 Apple Developer 能力，没有运行配置脚本修改本工程的实际登录开关。原生 SDK 和授权代码尚未在 Mac 编译，未在真实平台账号上完成授权。代码接入与平台可用需要分开看。

## 配置方法

在本集成目录复制 Configurations/NativeIdentity.example.json 为 NativeIdentity.local.json。apple_enabled 只有在实际 App ID 已启用 Sign in with Apple、签名资料已更新时才设为 true。google_ios_client_id 填 Google 控制台为实际 iOS Bundle ID 创建的公开 Client ID，不填 API Key、Client Secret 或服务端密钥。没有准备好的平台保持默认值即可，邮箱登录继续独立使用。

执行以下命令，只配置本集成副本。

```sh
python3 scripts/configure_native_identity.py --config Configurations/NativeIdentity.local.json
pod install
bash scripts/verify_native_integration_mac.sh
```

脚本维护本集成副本的登录开关、Google Client ID 和专用回调 scheme，保留其他已注册 scheme，并生成可选 Apple entitlement 配置。再次运行不会重复添加回调。关闭某个平台会移除脚本负责的对应配置，不修改原始 nexleap-1029-main。脚本只接受公开配置字段，不能代替平台控制台、签名或后端部署。

后端 GOOGLE_CLIENT_IDS 应包含实际使用的 Google iOS Client ID。APPLE_CLIENT_IDS 应包含实际签名 App 的 Bundle ID，逗号分隔可用于明确列出的多个 App。当前集成 scheme 使用内部 target，已有 Bundle ID 为 com.nexleap.diaryone.internal；如果之后正式更改 Bundle ID，平台控制台、签名、回调配置和后端受众必须同步核对，不能沿用不匹配的 ID。

模拟器验证脚本显式使用 NativeIntegratedDebug.xcconfig，包含对应的 CocoaPods 配置和可选签名输入。签名归档使用以下脚本，显式使用 Release 对应配置，避免自定义 xcconfig 漏掉 SDK 搜索及链接参数。

```sh
bash scripts/archive_native_integration_mac.sh
```

手动在 Xcode 构建时，也必须为内部 target 配置对应的 NativeIntegratedDebug／NativeIntegratedRelease 输入；仅选择 scheme 不代表已正确导入 CocoaPods 与登录签名配置。项目的证书、团队和描述文件必须真实有效。归档脚本不创建这些资料、不导出 IPA，也不上传 TestFlight。

## 后端核验调整

Apple 登录现在要求显式配置允许的 App ID。不再默认接受通用 Expo 或历史开发 ID。验签仍使用 Apple 公钥，检查发行方、受众、有效期，并要求 exp、iat、sub 存在。只有 Apple 明确验证过的非空邮箱才能创建现有邮箱账号体系中的会话。缺少邮箱时拒绝登录，不再用截断 subject 编造私密中继邮箱。以后若要支持完全没有邮箱的 Apple 身份，需要增加持久的 provider／subject 账号映射与迁移规则，不能直接退回旧的猜测实现。

新环境未配置 APPLE_CLIENT_IDS 时返回 503，不获取公钥、不创建会话。已有服务部署升级前须确认是否存在依赖旧受众或旧虚构邮箱的历史账号；本次没有执行线上迁移或回收已有会话。Google 继续按配置的受众核验身份令牌，保持既有账号作用域机制。

## 已执行与待验证

后端完整回归为 213 项通过，最新报告 backend-regression-20261109-oauth.xml。Apple 专项使用本地临时 RSA 密钥做真实签名及验签，覆盖有效令牌、其他 App、签名错误、过期、缺少必要声明、错误发行方、未验证或缺少邮箱及未来签发时间，没有访问 Apple 服务。配置脚本的四项测试通过，覆盖无效配置不落盘、原始目录保护、回调保留及幂等更新、Apple 签名按需开启。

这些测试没有执行原生编译、SDK 授权、Apple 公钥联网获取、Google 实际令牌交换、取消系统界面或真机回跳。Mac 联调还需覆盖两种平台的首次及重复登录、取消后重试、回到前台、邮箱登录切换、网络中断、登录后原生上传及账号隔离。Google SDK 和新增依赖的发行许可声明也需在正式分发前核对。

本轮没有云端部署、Git 推送、签名归档或 TestFlight 发布。
