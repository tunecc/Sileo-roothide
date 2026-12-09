# WCRefine 混合大小写包标识兼容

WCRefine 的原始 Package 字段为 `com.qimiao.WCRefine`。Sileo 转换脚本只接受小写字母，解包后即报 Invalid package identity。RootHidePatcher 与 UmbraPatcher 均读取原始字段，使用 dpkg-deb 打包。对真实 WCRefine 复测同一打包步骤，包内字段保留大小写，dpkg-deb 按字段查询返回小写。

修复目标为接受仅大小写不同的合法 ASCII 包标识，保留原始输入文件，按 Debian 小写身份关联安装请求与转换产物。版本、架构和不同包标识的校验继续生效。
