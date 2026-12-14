# Zeabur / Docker 部署（单阶段，保证 Prisma Client 生成可靠）
FROM node:22-alpine
WORKDIR /app
RUN corepack enable
COPY package.json pnpm-lock.yaml ./
RUN pnpm install --frozen-lockfile
COPY prisma ./prisma
COPY tsconfig.json tsconfig.build.json nest-cli.json ./
COPY src ./src
RUN pnpm exec prisma generate && pnpm run build
ENV NODE_ENV=production
EXPOSE 3000
# 单实例启动时先执行迁移再启动
CMD ["sh", "-c", "pnpm exec prisma migrate deploy && node dist/main.js"]
