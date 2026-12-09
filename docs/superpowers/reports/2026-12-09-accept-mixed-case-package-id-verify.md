# WCRefine 转换验收

真实 WCRefine 2.2-2beta18 原包在修复前被身份校验拒绝。修复后，在 macOS 通过项目内置引擎以 AutoPatches 模式转换时，原拼写和全小写请求都成功。产物 control 保留 com.qimiao.WCRefine，dpkg 按字段查询得到 com.qimiao.wcrefine。版本与目标架构符合预期，输入 SHA-256 一致。不同包名被拒绝，无输出文件。

自审核对了字符校验、版本和架构精确匹配、补丁依赖标识和队列中已确认操作的身份。模拟器队列覆盖失败重试后的计划匹配。设备安装和微信运行未验证。

<!-- comet-check-results -->

| 检查 | 结果 | 说明 |
| --- | --- | --- |
| 转换引擎回归 | passed | 7 项通过，含混合大小写回归。 |
| WCRefine 原包兼容模式 | passed | 原拼写和小写请求分别产包，错误包名拒绝；源文件哈希保持一致。 |
| 模拟器 PackageConversionTests | passed | 12 项通过，iOS 18.6。 |

<!-- /comet-check-results -->

## 真机补验（2026-12-09）

**WCRefine 2.2-2beta18 真机转换：通过。** iPhone 上的 `dpkg` 已确认安装 Sileo `2.5.1-15+conversion.10`。用户在该设备上完成 WCRefine 转换并确认成功。
