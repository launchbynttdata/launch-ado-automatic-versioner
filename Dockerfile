FROM golang:1.27.4@sha256:5e8afd493a7124a8586e134d9b532731161d4b9becf9dee5a5956b107426f93d AS builder

ARG BINARY_NAME=aav

WORKDIR /src

COPY . .

RUN go build -o /${BINARY_NAME} ./cmd/aav/

FROM ubuntu:25.10@sha256:7cc5e35f6567ee8c66d2abb4aab0fd866669e6207c237c3a8f0947a5c7f17092 AS final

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
