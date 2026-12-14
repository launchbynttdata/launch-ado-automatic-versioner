FROM golang:1.27.5@sha256:69a66737734b5ce5a8fd0d5f4a6f2cfa052d4c5771d9617947b0603680551deb AS builder

ARG BINARY_NAME=aav

WORKDIR /src

COPY . .

RUN go build -o /${BINARY_NAME} ./cmd/aav/

FROM ubuntu:26.04@sha256:a8417def3fc37c2d8cf513fe69ef871d415a45a27847779fae461c5047710edd AS final

ARG BINARY_NAME=aav
# Install ca-certificates for HTTPS requests
RUN apt-get update && \
    apt-get install -y ca-certificates && \
    rm -rf /var/lib/apt/lists/* && \
    update-ca-certificates && \
    groupadd -g 1001 appgroup && \
    useradd -u 1001 -g appgroup -s /bin/false appuser

WORKDIR /app

# Copy binary from builder stage to a fixed path so exec-form ENTRYPOINT works
COPY --from=builder --chown=appuser:appgroup /${BINARY_NAME} /app/aav

# Switch to non-root user
USER appuser

# Run the application
ENTRYPOINT ["/app/aav"]
