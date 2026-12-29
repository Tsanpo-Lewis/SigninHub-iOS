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
