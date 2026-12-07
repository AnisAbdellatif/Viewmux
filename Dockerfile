# The web app: Flutter web build + the relay that serves it (docs/web.md).
# Flutter is installed at a pinned version: the cirruslabs images lag the stable channel, and pubspec.yaml needs a
# recent Dart SDK. Keep in step with the Flutter CI uses (bump this when pubspec.yaml's sdk constraint moves).
FROM debian:stable-slim AS web
ARG FLUTTER_VERSION=3.50.1
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates curl git unzip xz-utils \
    && apt-get clean
RUN git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git /flutter
ENV PATH=/flutter/bin:$PATH
RUN flutter config --no-analytics --no-cli-animations >/dev/null && flutter precache --web
WORKDIR /src
COPY pubspec.yaml pubspec.lock ./
RUN flutter pub get
COPY . .
RUN tool/fetch_ivs.sh \
    && tool/fetch_kicksdk.sh \
    && flutter build web -t lib/web/main.dart --release --wasm --web-content-hash --no-deprecated-js-interop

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
