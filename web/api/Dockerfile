# LIFE OS API: финансы (monobank, Millennium CSV, Freedom24, Binance). Без внешних npm-зависимостей.
FROM node:22-alpine
WORKDIR /app
COPY server.js .
RUN mkdir -p /data && chown node:node /data
USER node
ENV LIFEOS_DATA=/data PORT=8787
EXPOSE 8787
HEALTHCHECK --interval=60s --timeout=5s CMD wget -qO- http://127.0.0.1:8787/api/health || exit 1
CMD ["node", "server.js"]
