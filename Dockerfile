FROM node:22-alpine

WORKDIR /app

ENV NODE_ENV=production

COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force

COPY hub-server.mjs ./
COPY db/init.sql ./db/init.sql
COPY scripts/render-init.sh ./scripts/render-init.sh
COPY tools/verify_cli.mjs tools/archive_cli.mjs ./tools/
COPY LICENSE COMMERCIAL-LICENSE.md THIRD-PARTY-NOTICES.md ./

RUN chown -R node:node /app
USER node

EXPOSE 11440

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:' + (process.env.HUB_HTTP_PORT || '11440') + '/health').then(r => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))"

CMD ["node", "hub-server.mjs", "--http"]
