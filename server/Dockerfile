# UNVERIFIED: not built in the authoring environment (no Docker run, macOS host).
# `dart compile exe` cannot carry kicksdk's native library, so this uses
# `dart build cli`, which bundles bin/relay plus lib/libkicksdk_ffi.so.
FROM dart:stable AS build
WORKDIR /app
COPY pubspec.yaml ./
RUN dart pub get
COPY . .
RUN dart pub get --offline && dart build cli --target bin/relay.dart -o /out

# dart:stable is Debian-based; the library is glibc-linked, so a glibc runtime
# with CA certificates (TLS to Kick) is enough.
FROM debian:stable-slim
RUN apt-get update \
    && apt-get install -y --no-install-recommends ca-certificates \
    && apt-get clean
COPY --from=build /out/bundle /app
ENV HOST=0.0.0.0 PORT=8787
EXPOSE 8787
# Mount the built Flutter web app and set STATIC_DIR=/web for single-host mode.
USER nobody
ENTRYPOINT ["/app/bin/relay"]
