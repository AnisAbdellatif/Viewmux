FROM dart:stable AS build
WORKDIR /app
COPY pubspec.yaml ./
RUN dart pub get
COPY . .
RUN dart pub get --offline && dart compile exe bin/relay.dart -o /out/relay

FROM debian:stable-slim
# CA bundle: the server fetches kick.com and *.live-video.net over TLS.
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && apt-get clean
COPY --from=build /out/relay /app/relay
ENV HOST=0.0.0.0 PORT=8787
EXPOSE 8787
USER nobody
ENTRYPOINT ["/app/relay"]
