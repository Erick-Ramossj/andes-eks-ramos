# ---------- Etapa 1: preparar estáticos (inyecta la versión) ----------
FROM alpine:3.20 AS build
ARG BUILD_VERSION=dev
WORKDIR /site
COPY index.html style.css app.js ./
RUN sed -i "s/__BUILD_VERSION__/${BUILD_VERSION}/g" index.html

# ---------- Etapa 2: Nginx sin privilegios (usuario no root, puerto 8080) ----------
FROM nginxinc/nginx-unprivileged:1.27-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /site /usr/share/nginx/html
EXPOSE 8080
