# Multi-stage build for production Elixir application
FROM elixir:1.15-alpine AS builder

# Install build dependencies
RUN apk add --no-cache \
    build-base \
    git \
    nodejs \
    npm \
    python3 \
    py3-pip \
    curl \
    ca-certificates

# Set up working directory
WORKDIR /app

# Install Hex and Rebar
RUN mix local.hex --force && \
    mix local.rebar --force

# Copy mix files and install dependencies
COPY mix.exs mix.lock ./
RUN mix deps.get --only prod

# Copy assets and build them
COPY assets ./assets
RUN cd assets && npm install && npm run build

# Copy application source
COPY . .

# Compile application
RUN mix compile

# Build release
RUN mix release

# Production stage
FROM alpine:3.18

# Install runtime dependencies
RUN apk add --no-cache \
    openssl \
    ncurses-libs \
    libstdc++ \
    ca-certificates \
    curl \
    python3 \
    py3-pip \
    py3-numpy \
    py3-scipy \
    py3-scikit-learn

# Install Python ML dependencies
RUN pip3 install --no-cache-dir \
    dspy>=2.0.0 \
    torch>=2.0.0 \
    transformers>=4.30.0 \
    fastapi>=0.100.0 \
    uvicorn>=0.23.0 \
    ortools>=9.0.0

# Create app user
RUN addgroup -g 1000 app && \
    adduser -u 1000 -G app -s /bin/sh -D app

# Set up working directory
WORKDIR /app

# Copy release from builder stage
COPY --from=builder --chown=app:app /app/_build/prod/rel/my_app ./

# Create necessary directories
RUN mkdir -p /app/logs /app/ml_models /app/tmp && \
    chown -R app:app /app

# Switch to app user
USER app

# Set environment variables
ENV HOME=/app \
    TERM=xterm \
    MIX_ENV=prod \
    PHX_SERVER=true \
    PORT=4000

# Expose port
EXPOSE 4000

# Health check
HEALTHCHECK --interval=30s --timeout=10s --start-period=60s --retries=3 \
  CMD curl -f http://localhost:4000/health || exit 1

# Start the release
CMD ["bin/my_app", "start"]
