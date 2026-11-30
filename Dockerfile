# The web app: Flutter web build + the relay that serves it (docs/web.md).
FROM ghcr.io/cirruslabs/flutter:stable AS web
WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
RUN tool/fetch_ivs.sh \
    && flutter build web -t lib/web/main.dart --release --wasm

FROM dart:stable AS relay
WORKDIR /app
COPY server/pubspec.yaml ./
RUN dart pub get
COPY server/ .
RUN dart pub get --offline && dart build cli -t bin/relay.dart -o /out

FROM debian:stable-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && apt-get clean
COPY --from=relay /out/bundle /app
COPY --from=web /src/build/web /web
ENV HOST=0.0.0.0 PORT=8787 STATIC_DIR=/web
EXPOSE 8787
USER nobody
ENTRYPOINT ["/app/bin/relay"]
