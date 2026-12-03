#!/bin/sh
# Wait up to 90s for tailscale0 to get its 100.x address so containers can bind to it.
# Always exits 0 so Docker still starts if Tailscale never comes up.
for i in $(seq 1 90); do
  ip -4 addr show dev tailscale0 2>/dev/null | grep -q 'inet 100\.' && exit 0
  sleep 1
done
exit 0
