# LIFE OS (PWA) за Caddy с автоматическим HTTPS. Сервер отдаёт только файлы приложения:
# данные пользователя живут на iPhone и сюда не приходят.
FROM caddy:2-alpine
COPY Caddyfile /etc/caddy/Caddyfile
COPY index.html manifest.webmanifest sw.js /srv/
COPY icons /srv/icons
