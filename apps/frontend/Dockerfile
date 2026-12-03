FROM node:22-alpine AS build
ARG APP_VERSION=dev
WORKDIR /site
COPY src ./src
RUN sed -i "s/__APP_VERSION__/${APP_VERSION}/g" src/index.html

FROM nginxinc/nginx-unprivileged:1.29-alpine
COPY nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /site/src /usr/share/nginx/html
USER 101
EXPOSE 8080
