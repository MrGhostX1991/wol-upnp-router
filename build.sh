#!/bin/sh
# 从 src/ 重新生成单文件 install.sh
#
# 原理：
#   1. 把 src/payload 打成 tar.gz
#   2. base64 编码并按 76 字符折行
#   3. 替换 src/install.sh.tpl 里的 __PAYLOAD_B64__ 占位符
#
# 依赖：sh、tar、gzip、base64、awk（busybox 亦可）

set -e
cd "$(dirname "$0")"

rm -rf .build
mkdir -p .build

echo "==> 打包 payload"
tar -czf .build/payload.tgz -C src/payload .

echo "==> base64 编码"
{
    if base64 -w0 </dev/null >/dev/null 2>&1; then
        # GNU coreutils
        base64 -w0 .build/payload.tgz
    else
        # macOS / busybox
        base64 .build/payload.tgz | tr -d '\n'
    fi
} | awk '{ for (i = 1; i <= length($0); i += 76) print substr($0, i, 76) }' > .build/payload.b64

echo "==> 注入模板"
awk '
    BEGIN { while ((getline line < ".build/payload.b64") > 0) p = p line "\n" }
    { if (index($0, "__PAYLOAD_B64__")) gsub("__PAYLOAD_B64__", p); print }
' src/install.sh.tpl > install.sh

chmod +x install.sh
echo "==> 完成：install.sh ($(wc -c < install.sh) 字节)"
