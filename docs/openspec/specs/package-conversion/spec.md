# package-conversion Specification

## Purpose
TBD - created by archiving change accept-mixed-case-package-id. Update Purpose after archive.

## Requirements

### Requirement: 转换时接受混合大小写包标识
转换器 SHALL 接受合法字符范围内含 ASCII 大写的包标识，以小写身份校验安装请求及产物，保留源文件。

#### Scenario: WCRefine 请求与归档仅标识大小写不同
- **WHEN** 输入包标识为 `com.qimiao.WCRefine`，请求标识为原拼写或全小写，版本与架构相符
- **THEN** 转换成功，dpkg 查询产物标识为 `com.qimiao.wcrefine`，产物通过转换后的身份验证

#### Scenario: 请求属于另一个软件包
- **WHEN** 输入与请求的标识转为小写后仍不同
- **THEN** 转换失败，不能把该包交给安装队列

### Requirement: Convert queued upgrades on RootHide
Sileo SHALL offer RootHide conversion for an explicit install of an eligible package queued as an upgrade, using the same eligibility rules and mode choices as a fresh install.

#### Scenario: Upgrade an installed package with a local rootless deb
- **WHEN** the user selects Upgrade for an installed package and the new deb has architecture `iphoneos-arm64` on a RootHide build
- **THEN** the conversion mode choices appear and the converted output enters the install queue instead of the "Not Updated" notice.

#### Scenario: Upgrade from a restricted host
- **WHEN** the explicit upgrade comes from `apt.procurs.us` or `ellekit.space`
- **THEN** no conversion is offered and the existing update notice is shown.

#### Scenario: Fresh install keeps its behavior
- **WHEN** an uninstalled eligible package is queued for install
- **THEN** conversion is offered with the same mode choices as before.
