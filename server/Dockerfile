FROM dart:stable AS build
WORKDIR /app
COPY pubspec.yaml ./
RUN dart pub get
COPY . .
# `dart build cli` (not `compile exe`): kicksdk ships a native library via a
# build hook, which it bundles into /out/bundle/lib next to the executable.
RUN dart pub get --offline && dart build cli -t bin/relay.dart -o /out

FROM debian:stable-slim
# CA bundle: the server fetches kick.com and *.live-video.net over TLS.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && apt-get clean
COPY --from=build /out/bundle /app
ENV HOST=0.0.0.0 PORT=8787
EXPOSE 8787
USER nobody
ENTRYPOINT ["/app/bin/relay"]
