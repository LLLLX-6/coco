# Coco iPhone 云端编译包

适用于只有 Windows 的个人用户。此目录是独立 Flutter 应用工程，目标为 iOS 15 及以上的真机。编译结果为未签名的 Coco-unsigned.ipa，安装前需要另行签名。云端编译不需要提供 Apple ID、证书、电脑的配对码或 DeepSeek 密钥。

## 私人云同步

1. 在 iPhone 或 Windows 的「私人云同步」中连接坚果云。首次使用勾选创建并保存同步密钥。已有数据请使用原密钥连接。
2. iPhone 在今日右上角设置进入 Coco AI，填写个人 DeepSeek API Key，测试成功后保存在本机钥匙串。手机直连模型，日程、记忆与当前对话用于回答，手动润色时会提交所选正文。
3. 私人云通过坚果云的 CocoSync-v1 目录交换加密记录和照片。请保留该目录以及其中所有设备文件。两端打开时自动检查更新，亦可点击「立即同步」。设备断开后保留本机与云端数据。需要撤销设备访问时在坚果云删除对应的应用密码。

## 推荐使用 GitHub Actions

1. 将压缩包完整解压到一个空文件夹。打开后应直接看到 pubspec.yaml、ios、lib、.github 和本说明。
2. 用 GitHub Desktop 在该文件夹创建本地仓库。若选择 File → Add local repository 后提示没有仓库，点击 create a repository here。检查提交列表中包含 .github/workflows/ios.yml。只提交解压目录，避免带上 Windows 软件目录。
3. 首次提交后点 Publish repository，勾选 Keep this code private。建议先在账户 Billing 页面核对 Actions 用量及预算。macOS 运行器会消耗私有仓库额度。
4. 在网页打开仓库，点 Actions → Coco iPhone → Run workflow，选择默认分支并运行。工作流只接受手动触发。若没有按钮，请检查工作流文件在默认分支的根目录 .github/workflows 下，且仓库已启用 Actions。
5. 等运行显示绿色对勾，打开该次运行，在 Artifacts 下载 Coco-iPhone。解压下载的制品，里面是 Coco-unsigned.ipa 和对应的 SHA-256 校验文件。制品保留 7 天。
6. 在下载文件所在目录打开 PowerShell，运行 `Get-FileHash .\Coco-unsigned.ipa -Algorithm SHA256`，与 .sha256 文件的首段比对。

## 也可以选用 Codemagic

把同一私有仓库接入 Codemagic，选用仓库根目录的 codemagic.yaml 配置，手动运行 Coco iPhone，在此次构建的 Artifacts 下载 IPA。任选一个平台运行一次即可。

## 安装与数据

- 这份工程采用 Flutter 3.47.2，在云端 Mac 上编译真机 Release。脚本检查 iPhoneOS、arm64、Coco 资源及 IPA 完整性。编译通过不代表已签名或通过真机验收。
- 安装前请用自己信任的签名方式在本地为设备签名。请勿把密码、令牌、证书或配对二维码提交至仓库。保留原有手机版，确认新应用数据完整后再决定是否移除。
- 首次可选「先在本机使用」。手机数据保存在应用的本地目录，卸载可能丢失未同步内容。独立应用不能直接读取 Safari 或主屏幕网页版的本地缓存。请先在旧版把待同步项目传到电脑。
- 同步时，在 Windows Coco 的「设置 → 手机同步」中配对新设备。手机点同步状态 → 连接电脑，粘贴电脑给出的完整配对链接，或填可访问的 HTTPS 地址与 8 位配对码。确认主机地址后会补传本机待同步记录。仅连接自己的电脑。
- 私人云与手机 AI 可以独立使用。电脑配对供旧版直连同步使用。iPhone 提醒仅在前台运行。
- 若运行失败，请在对应任务中打开第一个失败步骤，保留报错附近的日志。分享前请遮住账号、私人地址与凭据。

[Flutter iOS 构建](https://docs.flutter.dev/deployment/ios) · [手动触发 GitHub Actions](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/manually-run-a-workflow) · [下载制品](https://docs.github.com/en/actions/how-tos/manage-workflow-runs/download-workflow-artifacts) · [GitHub Actions 用量](https://docs.github.com/en/billing/concepts/product-billing/github-actions) · [Codemagic 配置](https://docs.codemagic.io/yaml-quick-start/first-signed-build/)
