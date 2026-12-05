ARG BUN_VERSION=1.4-alpine

# build / prod-deps 只处理纯 JS，固定构建机平台以避免多架构下的 QEMU 模拟
FROM --platform=$BUILDPLATFORM oven/bun:${BUN_VERSION} AS build
WORKDIR /app

COPY package.json bun.lock ./
RUN --mount=type=cache,id=bun-cache,target=/root/.bun/install/cache \
  bun install --frozen-lockfile --ignore-scripts

COPY . .
RUN bun run build \
  && mkdir -p storage/cache storage/tmp storage/uploads

FROM --platform=$BUILDPLATFORM oven/bun:${BUN_VERSION} AS prod-deps
WORKDIR /app

COPY package.json bun.lock ./
# 安装与瘦身须同一条 RUN（分层后删除只留 whiteout）；--omit=peer 剔除 Bun 连带装入的 optional peer。
# 额外剔除未使用项：文档 UI、gRPC OTel 导出器、prettier 与 @fig（仅 CLI 补全用）。
RUN --mount=type=cache,id=bun-cache,target=/root/.bun/install/cache \
  bun install --production --omit=peer --frozen-lockfile --ignore-scripts \
  && find node_modules -type f \( \
    -name "*.d.ts" -o -name "*.d.ts.map" -o -name "*.map" \
    -o -name "*.md" -o -name "*.markdown" -o -name "CHANGELOG*" -o -name ".npmignore" \
  \) -delete \
  && rm -rf node_modules/swagger-ui-dist \
    node_modules/@grpc \
    node_modules/@opentelemetry/otlp-grpc-exporter-base \
    node_modules/@opentelemetry/exporter-trace-otlp-grpc \
    node_modules/@opentelemetry/exporter-metrics-otlp-grpc \
    node_modules/@opentelemetry/exporter-logs-otlp-grpc \
    node_modules/prettier \
  && find node_modules -type d -name '@fig' -prune -exec rm -rf {} +

FROM oven/bun:${BUN_VERSION} AS production
WORKDIR /app

ENV NODE_ENV=production \
  APP_ENV=production \
  PORT=4400

COPY --from=prod-deps /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY --from=build /app/package.json ./package.json
# 目录由 build 阶段创建，避免目标平台 RUN（多架构需 QEMU）
COPY --from=build --chown=bun:bun /app/storage ./storage

USER bun

EXPOSE 4400

ENTRYPOINT ["bun", "run", "dist/cli.js"]
CMD ["serve"]
