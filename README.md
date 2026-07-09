# Caddy + dynv6 IPv6 Reverse Proxy

Expose any web service to the public internet via IPv6, using dynv6 for DDNS + HTTPS + reverse proxy in a single container.

## File Structure

```
caddy-dynv6/
├── .github/workflows/
│   └── build.yml        # GitHub Actions: multi-arch Docker build
├── Dockerfile           # Custom Caddy image (rfc2136 plugin)
├── Caddyfile            # Reverse proxy config + security hardening
├── entrypoint.sh        # Background DDNS update (dynv6) + start Caddy
└── README.md            # This file
```

## Architecture

```
Public users
  │
  └── https://app.example.dynv6.net:8443    (dynv6 domain, supports multi-level subdomains)
      │
      ▼
  [Public IPv6] :8443
      │  (Router firewall allows IPv6 on this port)
      ▼
  Caddy container (macvlan, dedicated public IPv6)
      │  ├── dualstack-net (macvlan)     ← Public entry
      │  │     DDNS: Updates dynv6 prefix every 30 minutes
      │  │     HTTPS: Let's Encrypt auto-issuance (rfc2136 DNS-01)
      │  │
      │  └── caddy-proxy (bridge)        ← Internal connection to upstream service
      │
      ▼
  Upstream service (e.g. app-server:3000)
```

## Environment Variables

All configuration is done via environment variables — no need to edit any files.

| Variable | Required | Default | Description |
|----------|----------|---------|-------------|
| `DOMAIN` | Yes | — | Your dynv6 domain (e.g. `app.example.dynv6.net`) |
| `PORT` | No | `8443` | HTTPS port to listen on |
| `UPSTREAM` | Yes | — | Upstream service address (e.g. `app-server:3000`) |
| `TSIG_KEY_NAME` | Yes | — | dynv6 TSIG key name |
| `TSIG_KEY` | Yes | — | dynv6 TSIG shared secret |
| `MAX_BODY_SIZE` | No | `500MB` | Max request body size |
| `DYNV6_ZONE` | No | — | dynv6 zone for DDNS updates (e.g. `example.dynv6.net`) |
| `DYNV6_TOKEN` | No | — | dynv6 HTTP token for DDNS updates |

> DDNS background update only runs when both `DYNV6_ZONE` and `DYNV6_TOKEN` are set.

## Prerequisites

### 1. dynv6

1. Visit https://dynv6.com
2. Register an account and create a zone (e.g. `example.dynv6.net`)
3. Note down the HTTP token
4. Generate a TSIG key at https://dynv6.com/keys/tsig/new
5. Note down the key name and shared secret

### 2. Docker Networks

```bash
# Create macvlan network for public IPv6 access (if not exists)
docker network create -d macvlan dualstack-net

# Create bridge network for internal upstream connection (if not exists)
docker network create caddy-proxy

# Connect your upstream service to caddy-proxy
docker network connect caddy-proxy <your-service>
```

### 3. Router Firewall

Allow IPv6 TCP on your chosen port. For ImmortalWrt/OpenWrt, add to `/etc/config/firewall`:

```
config rule
    option name 'Allow-HTTPS'
    option src 'wan'
    option dest 'lan'
    option proto 'tcp'
    option dest_port '8443'
    option target 'ACCEPT'
    option family 'ipv6'
```

### 4. Proxy Rules (if dynv6 is blocked)

If dynv6 servers are blocked in your region, add proxy rules:

```yaml
rules:
- DOMAIN-SUFFIX,dynv6.net,Proxy
```

## Deployment

### Using Docker

```bash
docker run -d \
  --name caddy \
  --network dualstack-net \
  -e DOMAIN=app.example.dynv6.net \
  -e PORT=8443 \
  -e UPSTREAM=app-server:3000 \
  -e TSIG_KEY_NAME=your_key_name \
  -e TSIG_KEY=your_key_secret \
  -e DYNV6_ZONE=example.dynv6.net \
  -e DYNV6_TOKEN=your_dynv6_token \
  ghcr.io/<owner>/caddy-dynv6:latest
```

Then connect to the internal network:

```bash
docker network connect caddy-proxy caddy
```

### Using Docker Compose

```yaml
services:
  caddy:
    image: ghcr.io/<owner>/caddy-dynv6:latest
    container_name: caddy
    networks:
      - dualstack-net
      - caddy-proxy
    environment:
      - DOMAIN=app.example.dynv6.net
      - PORT=8443
      - UPSTREAM=app-server:3000
      - TSIG_KEY_NAME=your_key_name
      - TSIG_KEY=your_key_secret
      - DYNV6_ZONE=example.dynv6.net
      - DYNV6_TOKEN=your_dynv6_token
    restart: unless-stopped

networks:
  dualstack-net:
    external: true
  caddy-proxy:
    external: true
```

## Verification

```bash
# Check Caddy status
docker ps --filter name=caddy

# Check Caddy logs (certificate issuance)
docker logs caddy --tail 30

# Check Caddy's public IPv6
docker exec caddy ip -6 route get 2606:4700:4700::1111

# Test domain from outside
curl -v https://app.example.dynv6.net:8443

# Check DNS resolution
nslookup -type=AAAA app.example.dynv6.net
```

## Troubleshooting

### DDNS Not Updating

```bash
# Manually test DDNS update
docker exec caddy sh -c '
  MY_IPV6=$(ip -6 route get 2606:4700:4700::1111 2>/dev/null | awk "/src/{for(i=1;i<=NF;i++) if(\$i==\"src\") print \$(i+1)}")
  echo "IPv6: $MY_IPV6"
  curl -s "https://dynv6.com/api/update?zone=$DYNV6_ZONE&token=$DYNV6_TOKEN&ipv6prefix=auto"
'
```

### Certificate Issuance Failed

```bash
# Check Caddy logs
docker logs caddy --tail 50 | grep -i "error\|tls\|cert"

# Verify the TSIG key is correct
```

### Cannot Connect to Upstream

```bash
# Verify both containers are on the caddy-proxy network
docker network inspect caddy-proxy --format '{{range .Containers}}{{.Name}} {{end}}'

# If missing, connect manually
docker network connect caddy-proxy <your-service>
docker network connect caddy-proxy caddy
```

## Security Hardening

The Caddyfile includes:
- **Domain-only access**: Direct IP access returns 403
- **Enforced HTTPS**: HSTS header
- **UA blocklist**: Blocks bots/crawlers/scanners
- **Configurable body limit**: Defaults to 500MB
- **Hidden Server**: Does not expose Caddy version
- **Security headers**: nosniff / Frame-Options / Referrer-Policy

## Network Isolation

Caddy connects to the upstream service only via the caddy-proxy bridge. Other containers (databases, Redis, etc.) are not on this network and are completely invisible to Caddy. Even if Caddy is compromised, an attacker can only access the upstream web interface and cannot directly reach internal services.

## CI/CD

GitHub Actions automatically builds multi-arch Docker images (amd64 + arm64) on:
- Push to `main` branch (tagged as `latest`)
- 1st of every month (tagged with timestamp)
- Manual trigger

Images are published to GHCR: `ghcr.io/<owner>/caddy-dynv6`
