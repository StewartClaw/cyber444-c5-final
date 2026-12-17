FROM postgres:16-alpine
RUN apk upgrade --no-cache
# gosu is only used when the entrypoint starts as root, and trivy flags its go libraries
RUN rm /usr/local/bin/gosu
USER postgres
HEALTHCHECK CMD pg_isready -U c5 -d c5 || exit 1
