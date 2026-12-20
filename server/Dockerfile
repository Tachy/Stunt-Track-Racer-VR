# Stunt Track Racer VR online server: a few MB, no physics.
#   docker build -t stunt-racer-server server/
#   docker run -d --restart=unless-stopped -p 27015:27015/udp -v stunt-racer:/data stunt-racer-server
FROM golang:1.22-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY *.go tracks.json ./
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /stunt-racer-server . && mkdir /data

FROM scratch
COPY --from=build /stunt-racer-server /stunt-racer-server
# the leaderboards; a new volume takes over the owner
COPY --from=build --chown=65534:65534 /data /data
VOLUME /data
EXPOSE 27015/udp
USER 65534:65534
ENTRYPOINT ["/stunt-racer-server", "-port", "27015", "-data", "/data", "-v"]
