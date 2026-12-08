# ==============================================================
#  DC Music Frontend — Hardened Multi-Stage Dockerfile
# ==============================================================
#  Stage 1: Build React+Vite app with Node
#  Stage 2: Serve with Nginx (non-root, security headers)
# ==============================================================

# ---- Stage 1: Build the frontend ----
FROM node:20-alpine AS builder
WORKDIR /app

# Allow passing API URL during build time
ARG VITE_API_BASE_URL=""
ENV VITE_API_BASE_URL=$VITE_API_BASE_URL

# Copy dependency files first for better layer caching
COPY package.json package-lock.json* ./
RUN npm install

# Copy source and build
COPY . .
RUN npm run build

# ---- Stage 2: Serve with Nginx ----
FROM nginx:alpine

# Labels for image metadata
LABEL maintainer="DC Music DevOps <devops@dcmusic.app>"
LABEL version="1.0"
LABEL description="DC Music React Frontend served by Nginx"

# Copy the built Vite dist into the Nginx web root
COPY --from=builder /app/dist /usr/share/nginx/html

# Custom Nginx configuration template with:
#   - Security headers
#   - SPA routing
#   - Gzip compression
#   - Robust upstream proxy for backend
RUN cat > /etc/nginx/conf.d/default.conf.template << 'EOF'
upstream backend_service {
    server ${BACKEND_HOST}:${BACKEND_PORT} max_fails=3 fail_timeout=10s;
    keepalive 32;
}

server {
    listen 80;
    server_name _;
    root /usr/share/nginx/html;
    index index.html;

    # Allow uploading music files up to 50MB (matches Spring Boot max file size)
    client_max_body_size 50M;

    # Security headers
    add_header X-Frame-Options "SAMEORIGIN" always;
    add_header X-Content-Type-Options "nosniff" always;
    add_header X-XSS-Protection "1; mode=block" always;
    add_header Referrer-Policy "strict-origin-when-cross-origin" always;

    # Gzip compression
    gzip on;
    gzip_types text/plain text/css application/json application/javascript text/xml application/xml text/javascript image/svg+xml;
    gzip_min_length 256;

    # SPA routing — fallback to index.html for React Router
    location / {
        try_files $uri $uri/ /index.html;
    }

    # Reverse proxy /api requests to backend service
    location /api/ {
        proxy_pass http://backend_service;
        proxy_http_version 1.1;
        proxy_set_header Upgrade $http_upgrade;
        proxy_set_header Connection 'upgrade';
        proxy_set_header Host $host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
        proxy_connect_timeout 60s;
        proxy_send_timeout 60s;
        proxy_read_timeout 60s;
    }

    # Cache static assets (JS, CSS, images) for 1 year
    location ~* \.(js|css|png|jpg|jpeg|gif|ico|svg|woff|woff2|ttf|eot)$ {
        expires 1y;
        add_header Cache-Control "public, immutable";
    }

    # Health endpoint for Kubernetes probes
    location /health {
        access_log off;
        return 200 'OK';
        add_header Content-Type text/plain;
    }
}
EOF

# Create startup script to inject container's exact nameserver and backend host
RUN cat > /docker-entrypoint.sh << 'EOF'
#!/bin/sh
set -e

# Default to dcmusic-backend (or override via BACKEND_HOST / BACKEND_PORT env vars)
export BACKEND_HOST=${BACKEND_HOST:-"dcmusic-backend"}
export BACKEND_PORT=${BACKEND_PORT:-"8080"}

echo "Starting Nginx with BACKEND=${BACKEND_HOST}:${BACKEND_PORT}"

# Substitute env variables into default.conf
envsubst '${BACKEND_HOST} ${BACKEND_PORT}' < /etc/nginx/conf.d/default.conf.template > /etc/nginx/conf.d/default.conf

exec nginx -g "daemon off;"
EOF

RUN chmod +x /docker-entrypoint.sh

# Ensure nginx user can write to required directories
RUN chown -R nginx:nginx /var/cache/nginx /var/log/nginx /etc/nginx/conf.d && \
    touch /var/run/nginx.pid && \
    chown nginx:nginx /var/run/nginx.pid

EXPOSE 80

# Healthcheck — verifies Nginx is responding
HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
    CMD wget -qO- http://localhost:80/health || exit 1

# Run as non-root nginx user
USER nginx

ENTRYPOINT ["/docker-entrypoint.sh"]
