ARG NODE_VERSION
ARG NGINX_VERSION

# Estágio 1: build do React
FROM node:${NODE_VERSION}-alpine AS build
WORKDIR /app
RUN corepack enable
COPY src/guess_game/frontend/ .
RUN yarn install --ignore-engines && TSC_COMPILE_ON_ERROR=true yarn build

# Estágio 2: único NGINX (proxy reverso, balanceador e servidor do React)
FROM nginx:${NGINX_VERSION}-alpine
COPY --from=build /app/build /usr/share/nginx/html
COPY gateway/nginx.conf /etc/nginx/conf.d/default.conf
EXPOSE 80