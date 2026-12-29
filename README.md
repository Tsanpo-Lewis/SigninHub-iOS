# SigninHub-iOS

基于 [Ayanguser/SigninHub](https://github.com/Ayanguser/SigninHub) 的非官方 iOS 移植版。已编译为 iOS，并在 iPhone 真机安装和启动。

## 来源与修改
原项目及版权归 Ayanguser。此版本对原项目进行了 iOS 适配，并添加 WorkBuddy 授权入口和豆包工作电脑端手动记录入口。

## 构建
在 Xcode 中打开 `SigninHub.xcodeproj`，在 Signing & Capabilities 中选择自己的开发团队，并按需设置唯一的 Bundle ID。真机运行需要自行完成设备信任和签名。

## 当前状态
WorkBuddy 授权入口已实现；完整签到流程尚未端到端验证。令牌不会自动续期，过期后需重新授权。

豆包工作仅提供手动记录入口，不提供自动签到。官方活动仅支持在豆包电脑版参与。

## 许可
上游采用 [CC BY-NC-SA 4.0](https://creativecommons.org/licenses/by-nc-sa/4.0/)，要求署名、非商业使用和相同方式共享。请保留并参阅 LICENSE 与 NOTICE.txt；第三方素材说明见 NOTICE.txt。
## 爱思助手安装（未签名 IPA）

未签名 IPA 不能直接安装到 iPhone，需要使用自己的有效证书和描述文件签名。自行签名需要自己的 Apple 账号或开发团队；免费个人团队可用于个人设备，但有部署和有效期限制，并非所有情况都必须加入付费开发者计划。证书、密码和描述文件不要公开。

第一步：如取得本项目的未签名 IPA，打开爱思助手的“工具箱 → IPA 签名”。

第二步：添加 IPA 文件，添加自己的签名证书和对应描述文件，按提示输入证书密码；选择文件和证书后点击“立即签名”。

第三步：用数据线连接并解锁 iPhone，按提示信任电脑。在爱思助手的应用管理中选择安装本地应用，选取签名后的 IPA；如设备要求，再在设置中信任相应开发者。

具体界面和签名有效期以爱思助手及 Apple 的实际要求为准。此流程尚未在本项目的 IPA 上测试，不能保证兼容，也不能绕过 iOS 签名要求。参考：[爱思助手 IPA 签名教程](https://m.i4.cn/article/38195.html)。
