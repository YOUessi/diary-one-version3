# APP119 真机安装回执

2026-10-23，已将 Nexleap 1.1（1023.39）原位安装并启动于用户连接的 iPhone 16 Plus。

- 应用身份：com.nexleap.diaryone.internal，与原安装一致。
- 构建使用离线前端标志 DEBUG、DIARY_ONE_INTERNAL、NEXLEAP_FRONTEND_REVIEW。
- codesign 验证通过，黑底开屏配置检查通过。
- devicectl install 返回 success，随后 launch 返回 success。
- 安装后 device info apps 读取到 Nexleap、版本 1.1、构建号 1023.39。
- 没有卸载应用、清空资料、扫描相册、上传素材或启动算法。
- 安装与启动成功不代表已代用户在真机完成全部交互；本批详细键盘与弹窗操作证据来自 iPhone 16 Pro 模拟器。

原始安装、启动和版本回读 JSON 保存在 artifacts/APP119。可回滚的已签名安装包为 artifacts/APP119/Nexleap-1.1-1023.39-iPhone.app.zip；证据索引记录源文件与安装包四项 SHA256。签名有效期受开发证书约束，长期回滚应从代码检查点重建，不依赖开发包永远可安装。

代码前置检查点为 1b2370d，本次源代码和证据一起形成 APP119 独立提交。新仓库 nexleap1023 的推送结果在设计工作区 UI-DEV-039 的 RELEASE_RECEIPT.json 中另存，不能把本记录的安装成功理解为 GitHub 已同步。旧 origin 不推送，历史 tag 不移动。
