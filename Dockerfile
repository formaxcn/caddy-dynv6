FROM caddy:latest

# Install RFC 2136 (dynv6) DNS-01 plugin
RUN caddy add-package github.com/caddy-dns/rfc2136

COPY entrypoint.sh /entrypoint.sh
COPY Caddyfile /etc/caddy/Caddyfile
RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
