# Paperclip for Railway.
# Builds on the official Paperclip image, pinned to a release. The update
# workflow (.github/workflows/update.yml) bumps PAPERCLIP_VERSION after a smoke test.
#
# The additions are railway-entrypoint.sh and seed-admin.ts. Before the server
# starts, they apply database migrations and create the first admin from
# ADMIN_EMAIL and ADMIN_PASSWORD, so nobody can claim a fresh instance from the
# browser. Then Paperclip's own entrypoint fixes volume ownership and starts the
# server as the unprivileged node user.
ARG PAPERCLIP_VERSION=2026.1207.0
FROM ghcr.io/paperclipai/paperclip:${PAPERCLIP_VERSION}
ARG PAPERCLIP_VERSION

USER root
# seed-admin.ts lives inside the server package so its imports resolve there.
COPY seed-admin.ts /app/server/railway-seed-admin.ts
COPY railway-entrypoint.sh /usr/local/bin/railway-entrypoint.sh
RUN chmod +x /usr/local/bin/railway-entrypoint.sh \
    && echo "$PAPERCLIP_VERSION" > /app/.paperclip-version

# authenticated/private is upstream's Docker default. It keeps local Claude and
# Codex sign-in and local MCP servers working; public exposure turns them off.
ENV PORT=8080 \
    PAPERCLIP_DEPLOYMENT_MODE=authenticated \
    PAPERCLIP_DEPLOYMENT_EXPOSURE=private \
    PAPERCLIP_MIGRATION_AUTO_APPLY=true

EXPOSE 8080
ENTRYPOINT ["/usr/bin/tini", "-s", "--", "railway-entrypoint.sh"]
CMD ["node", "server/dist-runtime/index.mjs"]
