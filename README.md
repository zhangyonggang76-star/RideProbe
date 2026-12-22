# RideProbe · 骑行助手

原生鸿蒙蓝牙检测工具，使用 ArkTS 和 ArkUI 编写。首版用于了解迈金 C506 SE 码表、PES 电变和踏频传感器通过低功耗蓝牙（BLE）提供了哪些 GATT 服务。项目与迈金、顽鹿无官方关联。

## 当前进度

v0.1 已通过本地调试构建，尚未签名或在 Mate 80 Pro 上完成真机验证。

- 扫描附近设备 15 秒，显示名称、设备标识和信号强度。
- 点选设备后尝试连接，列出服务和特征 UUID，完成后断开。连接超时为 20 秒。
- 只申请蓝牙访问权限。应用不写入设备参数，不上传扫描结果。

目前未实现踏频解码、档位和电量读取、变速控制、顽鹿账号同步、路书下发或手机通知转发。发现服务 UUID 只能说明设备公开了相应接口，具体数据格式和授权要求仍需验证。

## 构建与安装

本地验证环境为 Windows x64、DevEco Studio 26.0.0.851 和 HarmonyOS SDK 26.0.0。建议使用 IDE 自带的 JBR、Node.js 和 Hvigor。

1. 在 DevEco Studio 中打开包含 `AppScope` 和 `entry` 的仓库根目录，等待工程同步。
2. 使用 IDE 构建 HAP，或在 Windows PowerShell 中运行 `.\build.cmd`。如果安装位置不同，请将脚本中的 IDE 变量改为 DevEco Studio 安装目录。
3. 未签名产物位于 `entry/build/default/outputs/default/entry-default-unsigned.hap`。真机调试时请在 IDE 的 Project Structure → Signing Configs 中为自己的设备配置调试签名，再选择手机并运行。请勿提交自动签名写入的本地配置或密钥。

## 真机检查

1. 打开手机蓝牙，唤醒设备。若卓易通中的顽鹿运动正在连接该设备，先断开连接，无需解绑。
2. 打开骑行助手，点“扫描附近设备”并允许蓝牙访问。只点选自己的设备。
3. 查看服务和特征列表，可长按复制文本。分别测试码表、电变和踏频器，记录型号、固件版本、是否可连接及 UUID。分享日志前请隐去设备标识和个人信息。
4. 若无法发现电变，检查设备是否处于蓝牙配对模式。此工具不扫描 ANT+ 设备。

## 源码入口

- [扫描和服务发现](entry/src/main/ets/pages/Index.ets)
- [应用启动](entry/src/main/ets/EntryAbility.ets)
- [权限声明](entry/src/main/module.json5)
- [构建配置](build-profile.json5)

