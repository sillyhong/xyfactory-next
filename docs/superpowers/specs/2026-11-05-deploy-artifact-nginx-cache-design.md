# Artifact Deployment Nginx Cache Design

## Goal

Extend `ssh/deploy-artifact.js` so a successful artifact deployment also clears the configured Nginx proxy cache and reloads Nginx. The success message must mean that artifact replacement, PM2 restart, Nginx cache refresh, Nginx reload, and the HTTP health check all succeeded.

## Deployment flow

Keep the existing archive validation, backup, extraction, PM2 restart, health check, and cleanup flow. After extracting the new artifacts and restarting PM2:

1. Clear the contents of the Nginx cache directory while preserving the directory itself.
2. Validate Nginx configuration with the configured binary.
3. Reload Nginx with that binary.
4. Run the existing HTTP health check.
5. On full success, remove the stage and backup directories.

Default paths match the current server setup: cache directory `/www/server/nginx/proxy_cache_dir` and Nginx binary `/www/server/nginx/sbin/nginx`. Allow `DEPLOY_NGINX_CACHE_DIR` and `DEPLOY_NGINX_BIN` environment overrides.

## Failure and rollback

If cache cleanup, Nginx configuration validation, Nginx reload, PM2 restart, or health check fails after artifact replacement, restore the backed-up artifacts and restart PM2, then report deployment failure. Do not print the deployment success message. Nginx cache contents may remain cleared after rollback; Nginx will repopulate them as requests arrive.

## Alternatives considered

- Reuse `su nginx -s reload` verbatim. Rejected because `-s` selects a shell for `su`, so this is not a clear or reliable Nginx reload invocation.
- Clear cache and reload as best-effort warnings. Rejected because the deployment result would not guarantee the requested cache refresh.
- Use the configured Nginx binary to test configuration and reload, with cache and binary paths configurable. Selected because it validates reload readiness and supports this server's panel-managed Nginx installation.

## Acceptance criteria

- Deployment clears entries under the cache directory without removing the directory itself.
- Nginx configuration is tested before reload.
- Cache cleanup or Nginx reload failure causes rollback and a non-zero deployment result.
- Successful deploy output appears only after Nginx reload and the existing health check pass.
- Temporary archive and backup directories are removed after success or completed rollback.
