# 网站证书自动更新

网站目前由服务器上的 Nginx 终止 HTTPS。此方案使用免费 Let’s Encrypt 证书和 HTTP-01 验证，覆盖 `xyglassaccessories.com` 与 `www.xyglassaccessories.com`，不需要每次在腾讯云手动申请和上传。两域名必须继续指向本服务器，公网 80/443 端口必须可用；通配符证书不适用此方法。

- `configure-http.py` 与 `enable-http-challenge.sh` 为现有 80 端口虚拟主机增加仅用于验证的路径，其余请求继续 301 到 HTTPS；配置不匹配或检查失败时恢复旧配置。
- `deploy-certificate.sh` 检查证书链、两个域名、密钥匹配和有效期；备份旧证书，测试并重载 Nginx，再验证实际 HTTPS 证书与网页。失败时恢复旧证书。
- `renew-certificate.sh` 执行 acme.sh 续期并重试部署已签发证书；证书不足 7 天时返回失败。`xyglass-cert-renew.timer` 每日两次检查，状态和错误通过 `systemctl status xyglass-cert-renew.service` 与 `journalctl -u xyglass-cert-renew.service` 查看。此方案不自动发送到期提醒。

安装使用签名已验证的 [acme.sh 3.1.7](https://github.com/acmesh-official/acme.sh/releases/tag/3.1.7)，独立目录为 `/opt/xyglass-acme`，不修改系统 Python。初次应先以独立的 staging 目录执行测试签发，验证成功后再正式签发。签发后的暂存证书在 `/root/ssl/acme-staging`，实际 Nginx 文件仍为 `/root/ssl/xyglassaccessories.com.crt` 和 `.key`；账户密钥及私钥只能由 root 访问。更新脚本或迁移服务器前，请备份 `/opt/xyglass-acme`、`/root/ssl`、Nginx 配置和 systemd 单元。

本地验证：`python3 ops/tls/test-configure-http.py`、`bash ops/tls/test-enable-http.sh`、`bash ops/tls/test-deploy.sh`。后两个测试需要隔离容器内运行，不应直接在生产服务器执行。
