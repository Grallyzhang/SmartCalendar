# Coolify / Docker 部署（单阶段，保证 Prisma Client 生成可靠）
FROM node:22-alpine
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci
COPY prisma ./prisma
COPY tsconfig.json tsconfig.build.json nest-cli.json ./
COPY src ./src
RUN npx prisma generate && npm run build
ENV NODE_ENV=production
EXPOSE 3000
# 单实例启动时先执行迁移再启动
CMD ["sh", "-c", "npx prisma migrate deploy && node dist/main.js"]
