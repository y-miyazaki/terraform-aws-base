# Dockerfile
# Go 1.27: no fixed EOL date; each Go major release is supported until two newer major releases exist. Check before upgrading: https://go.dev/doc/devel/release#policy
FROM golang:1.27-bookworm@sha256:ce59b41415e2524ae99926fe1f37ce48ba8c194dcbd2a56a65436cdcefa2bd34 AS builder
WORKDIR /app

COPY test/go/server/main.go ./
RUN GOOS=linux GOARCH=amd64 go build -o server main.go

# Debian 12 (bookworm): regular support ended 2026-07-11, LTS ends 2028-06-30. Check before upgrading: https://www.debian.org/releases/
FROM debian:bookworm-slim@sha256:4724b8cc51e33e398f0e2e15e18d5ec2851ff0c2280647e1310bc1642182655d
WORKDIR /app
COPY --from=builder /app/server ./server
EXPOSE 8080
CMD ["/app/server"]
