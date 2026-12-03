#!/usr/bin/env bash
# One-time hardening of a fresh Wazuh single-node Docker deployment, run BEFORE the first start.
#
#  - publishes agent ports on the Tailscale address only, everything else on localhost
#  - drops the syslog port (514/udp), which is not used
#  - replaces the published demo passwords with random ones and removes the unused demo users
#
# Usage:  scripts/server/wazuh-harden.sh      (as the normal user; uses sudo for docker)
# Needs:  the cert generator already run, docker, openssl, tailscale.
set -euo pipefail

WAZUH_DIR="${WAZUH_DIR:-$HOME/docker/wazuh/single-node}"
TAILSCALE_IP="${TAILSCALE_IP:-$(tailscale ip -4 | head -n 1)}"
IMAGE_TAG="${IMAGE_TAG:-4.14.11}"          # keep in step with the tag in docker-compose.yml
cd "$WAZUH_DIR"

for f in root-ca.pem root-ca-manager.pem admin.pem wazuh.indexer.pem wazuh.manager.pem wazuh.dashboard.pem; do
  sudo test -f "config/wazuh_indexer_ssl_certs/$f" || { echo "MISSING cert: $f"; exit 1; }
done
grep -q SecretPassword docker-compose.yml || { echo "Already hardened - stopping."; exit 1; }

# --- ports: agents via the Tailscale address only, everything else localhost only
sed -i \
  -e "s|- \"1514:1514\"|- \"${TAILSCALE_IP}:1514:1514\"|" \
  -e "s|- \"1515:1515\"|- \"${TAILSCALE_IP}:1515:1515\"|" \
  -e '/- "514:514\/udp"/d' \
  -e 's|- "55000:55000"|- "127.0.0.1:55000:55000"|' \
  -e 's|- "9200:9200"|- "127.0.0.1:9200:9200"|' \
  -e 's|- 443:5601|- "127.0.0.1:5601:5601"|' \
  docker-compose.yml

# --- new random passwords (no '$', so no escaping is needed in the compose file)
ADMIN_PW=$(openssl rand -hex 16)
KIBANA_PW=$(openssl rand -hex 16)
API_PW="$(openssl rand -hex 12)Aa1.-"      # the API password needs upper, lower, digit and symbol

hashpw() {
  sudo docker run --rm "wazuh/wazuh-indexer:${IMAGE_TAG}" \
    bash /usr/share/wazuh-indexer/plugins/opensearch-security/tools/hash.sh -p "$1" | tail -n 1
}
ADMIN_HASH=$(hashpw "$ADMIN_PW")
KIBANA_HASH=$(hashpw "$KIBANA_PW")
case "$ADMIN_HASH$KIBANA_HASH" in '$2'*'$2'*) ;; *) echo "Hash generation failed"; exit 1;; esac

U=config/wazuh_indexer/internal_users.yml
sed -i "/^admin:/,/hash:/ s|hash: \".*\"|hash: \"$ADMIN_HASH\"|" "$U"
sed -i "/^kibanaserver:/,/hash:/ s|hash: \".*\"|hash: \"$KIBANA_HASH\"|" "$U"
sed -i '/^kibanaro:/,$d' "$U"              # remove the unused demo users

sed -i "s|INDEXER_PASSWORD=SecretPassword|INDEXER_PASSWORD=$ADMIN_PW|g; s|DASHBOARD_PASSWORD=kibanaserver|DASHBOARD_PASSWORD=$KIBANA_PW|; s|API_PASSWORD=MyS3cr37P450r\.\*-|API_PASSWORD=$API_PW|g" docker-compose.yml
sed -i "s|password: \"MyS3cr37P450r\.\*-\"|password: \"$API_PW\"|" config/wazuh_dashboard/wazuh.yml
chmod 600 docker-compose.yml config/wazuh_dashboard/wazuh.yml

echo; echo "=== published ports ==="
grep -nE '^\s+- "?[0-9.]*:?[0-9]+:[0-9]+' docker-compose.yml
echo "=== leftover defaults (want: none) ==="
grep -nE 'SecretPassword|MyS3cr37|DASHBOARD_PASSWORD=kibanaserver' docker-compose.yml config/wazuh_dashboard/wazuh.yml || echo none
echo "=== users left in internal_users.yml ==="
grep -E '^[a-z]+:$' "$U"
echo
echo "Dashboard login -> user: admin   password: $ADMIN_PW"
echo "(Save it in the password manager now. Do not screenshot or paste this line.)"
