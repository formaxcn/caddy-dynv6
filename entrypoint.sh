#!/bin/sh

# ===== Set defaults for optional env vars =====
: "${PORT:=8443}"
: "${MAX_BODY_SIZE:=500MB}"

# ===== Background DDNS update =====
# Only runs if DYNV6_ZONE and DYNV6_TOKEN are both set
if [ -n "$DYNV6_ZONE" ] && [ -n "$DYNV6_TOKEN" ]; then
(
while true; do
    # Get kernel's preferred public IPv6 (via route query, auto-selects active prefix)
    MY_IPV6=$(ip -6 route get 2606:4700:4700::1111 2>/dev/null | awk '/src/{for(i=1;i<=NF;i++) if($i=="src") print $(i+1)}')

    if [ -n "$MY_IPV6" ]; then
        # Update dynv6 (prefix only, subdomains follow automatically)
        curl -s "https://dynv6.com/api/update?zone=${DYNV6_ZONE}&token=${DYNV6_TOKEN}&ipv6prefix=auto" > /dev/null 2>&1
    fi

    sleep 1800
done
) &
fi

# ===== Start Caddy =====
exec caddy run --config /etc/caddy/Caddyfile
