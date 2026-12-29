# ---- build stage: compile the SPA ----
FROM node:22-alpine AS build
WORKDIR /app
COPY package.json package-lock.json* ./
RUN npm ci
COPY . .
RUN npm run build

# ---- runtime stage: tiny server + static dist ----
FROM node:22-alpine AS runtime
WORKDIR /app
ENV NODE_ENV=production
# Only the deps the server needs at runtime (express + http-proxy-middleware).
COPY package.json package-lock.json* ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=build /app/dist ./dist
COPY server ./server
ENV PORT=8080
ENV ABS_BASE_URL=http://100.96.209.127:13378
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=5s --start-period=5s --retries=3 \
  CMD wget -qO- http://127.0.0.1:8080/healthz || exit 1
CMD ["node", "server/index.js"]
