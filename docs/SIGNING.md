# 签名配置（可选）

未签名 IPA 那条 workflow 不需要任何配置，产物用 Sideloadly / AltStore / TrollStore 重签即可安装。
如果你想让 CI 直接产出「装上就能用」的 IPA，配置下面 5 个 Secrets。

## 需要的 Secrets

| Secret | 内容 | 获取方式 |
|---|---|---|
| `IOS_CERT_P12_BASE64` | 开发者证书 .p12 的 base64 | 钥匙串导出证书 → `base64 -i cert.p12 \| pbcopy` |
| `IOS_CERT_PASSWORD` | 导出 .p12 时设的密码 | 你自己设 |
| `IOS_PROVISION_BASE64` | .mobileprovision 的 base64 | 开发者后台下载 → `base64 -i x.mobileprovision \| pbcopy` |
| `IOS_TEAM_ID` | 10 位 Team ID | 开发者后台 Membership |
| `IOS_PROFILE_NAME` | 描述文件的 Name 字段 | `security cms -D -i x.mobileprovision \| plutil -extract Name raw -` |

## 关键约束

1. **Bundle ID 必须匹配**：描述文件里的 App ID 必须是 `com.arcfox.passivekey`，
   或在 `project.yml` 里把 `PRODUCT_BUNDLE_IDENTIFIER` 改成你描述文件对应的 ID。
2. **免费开发者账号**：证书 7 天过期，描述文件里的设备 UDID 必须包含你的手机。
   个人账号每年需重签一次。
3. **能力（Capabilities）**：本工程需要 **Background Modes → Uses Bluetooth LE accessories / Location updates**。
   用 Xcode 手动签一次让 Xcode 自动创建 App ID 并开启能力，否则描述文件里没有这些 entitlement，装上也扫不到蓝牙。
4. 本工程不申请 `audio` 后台静音保活、不申请 `voip`，规避审核风险。

## 本地手动构建

```bash
cd ios-passive-key
xcodegen generate
xcodebuild -project ARCFOXPassiveKey.xcodeproj \
  -scheme ARCFOXPassiveKey \
  -configuration Release -sdk iphoneos \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build
./scripts/package_ipa.sh build/Build/Products/Release-iphoneos/ARCFOXPassiveKey.app out.ipa
```
