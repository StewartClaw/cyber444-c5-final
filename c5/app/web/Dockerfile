FROM nginxinc/nginx-unprivileged:mainline-alpine
# the base image is behind on alpine fixes, so pull them in at build time
USER root
RUN apk upgrade --no-cache
USER 101
COPY default.conf /etc/nginx/conf.d/default.conf
HEALTHCHECK CMD wget -q -O /dev/null --no-check-certificate https://localhost:8443/health || exit 1
