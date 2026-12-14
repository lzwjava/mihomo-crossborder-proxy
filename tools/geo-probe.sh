#!/usr/bin/env bash
# geo-probe.sh — "can this line reach the AI I want to use?"
#
# One command, two verdicts per service, from whichever network you happen to be
# on. Designed so you can run it on a friend's laptop in Mong Kok, on the router,
# or through a candidate node, and get the same shape of answer.
#
#   ./tools/geo-probe.sh                 # direct, i.e. "what does this IP look like to them"
#   ./tools/geo-probe.sh -x 127.0.0.1:7895   # through the HK config's mixed port
#   ./tools/geo-probe.sh -x 127.0.0.1:7892   # through the mainland/US config for comparison
#
# Exit code 0 = OpenAI and Anthropic both usable, 1 = at least one is refused.
# That is the whole point: on a Hong Kong IP this script must say NO, and any
# node you keep in the `AI` group must say YES.
set -uo pipefail
PROXY=""
while getopts "x:" o; do case $o in x) PROXY=$OPTARG ;; *) echo "usage: $0 [-x host:port]" >&2; exit 2 ;; esac; done
shift $((OPTIND-1)) 2>/dev/null || true
[ $# -gt 0 ] && { echo "usage: $0 [-x host:port]" >&2; exit 2; }

C() { if [ -n "$PROXY" ]; then curl -s -x "http://$PROXY" "$@"; else curl -s --noproxy '*' "$@"; fi; }
UA='Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
body() { C -A "$UA" -o /tmp/geoprobe.$$ -w '%{http_code}' --max-time 20 "$1"; }
fail=0

echo "=== exit identity ==================================================="
# Taken from chatgpt.com's own view of you, not from ipinfo: when you run this
# through config-hk.yaml, ipinfo goes DIRECT (by design) and would report HK even
# though OpenAI is being reached from the US node. This line is the country the
# vendor actually sees.
trace=$(C --max-time 20 https://chatgpt.com/cdn-cgi/trace)
loc=$(echo "$trace" | sed -n 's/^loc=//p')
ip=$(echo "$trace" | sed -n 's/^ip=//p')
colo=$(echo "$trace" | sed -n 's/^colo=//p')
[ -z "$loc" ] && loc="? $(C --max-time 15 https://ipinfo.io/json | tr -d ' \n' | grep -o '\"country\":\"[A-Z]*\"' | cut -d'\"' -f4)"
printf '%-14s %s  (ip %s, edge %s) — this is what OpenAI sees\n' "country" "$loc" "${ip:-?}" "${colo:-?}"

echo
echo "=== services that geo-block Hong Kong ==============================="
# OpenAI: supported exit -> 401 missing bearer token. Blocked exit -> 403 unsupported_country_region_territory
code=$(body https://api.openai.com/v1/models); out=$(cat /tmp/geoprobe.$$)
if [ "$code" = 401 ]; then v="OPEN (401 missing key — key would work)"
elif echo "$out" | grep -q unsupported_country; then v="REFUSED (403 unsupported_country_region_territory)"; fail=1
else v="? ($code)"; fi
printf '%-14s %s\n' "openai-api" "$v"

code=$(body https://auth.openai.com/api/accounts/authorize); out=$(cat /tmp/geoprobe.$$)
if echo "$out" | grep -q unsupported_country; then v="REFUSED (403 unsupported_country_region_territory)"; fail=1
elif [ "$code" = 200 ] || [ "$code" = 400 ] || [ "$code" = 401 ] || [ "$code" = 302 ]; then v="OPEN ($code — normal parse error, ChatGPT login reachable)"
else v="? ($code)"; fi
printf '%-14s %s\n' "openai-login" "$v"

# Anthropic: supported exit -> 405 Method Not Allowed (GET on a POST endpoint).
# Blocked exit -> 403 {"type":"forbidden"} / region_unavailable.
code=$(body https://api.anthropic.com/v1/messages); out=$(cat /tmp/geoprobe.$$)
if [ "$code" = 405 ]; then v="OPEN (405 method not allowed = reached the app)"
elif echo "$out" | grep -q 'region_unavailable'; then v="REFUSED (403 region_unavailable)"; fail=1
elif [ "$code" = 403 ]; then v="REFUSED (403 $(echo "$out" | tr -s ' \n' ' ' | cut -c1-90))"; fail=1
else v="? ($code)"; fi
printf '%-14s %s\n' "anthropic" "$v"

code=$(body https://claude.ai/api/organizations); out=$(cat /tmp/geoprobe.$$)
if echo "$out" | grep -q region_unavailable; then v="REFUSED (403 region_unavailable)"; fail=1
else v="reached ($code)"; fi
printf '%-14s %s\n' "claude-web" "$v"

echo
echo "=== reachable from anywhere, proxy is pure latency =================="
for u in https://www.google.com/ https://www.youtube.com/ https://api.github.com/ \
         https://huggingface.co/api/models?limit=1 https://openrouter.ai/api/v1/models \
         https://discord.com/api/v9/gateway https://api.deepseek.com/models; do
  t=$(C -A "$UA" -o /dev/null -w '%{http_code} %{time_total}s' --max-time 20 "$u")
  printf '%-22s %s\n' "${u#https://}" "$t"
done

echo
echo "=== mainland-only, degrades from a Hong Kong IP ====================="
# bilibili answers 302 "Error: Site Redirect" to non-mainland IPs; a mainland
# exit gets the normal 200 catalogue instead. Measured, not inferred.
code=$(C -A "$UA" -o /tmp/geoprobe.$$ -w '%{http_code}' --max-time 20 https://www.bilibili.com/)
if grep -q 'Site Redirect' /tmp/geoprobe.$$; then v="$code + 'Error: Site Redirect' (mainland-IP-only frontend)"
elif [ "$code" = 302 ]; then v="302 (non-mainland redirect)"
else v="$code"; fi
printf '%-22s %s\n' "bilibili.com" "$v"

rm -f /tmp/geoprobe.$$
echo
if [ "$fail" = 0 ]; then echo "VERDICT: usable for ChatGPT + Claude from $loc"; else echo "VERDICT: ChatGPT/Claude REFUSED from $loc — pick a node in another country"; fi
exit "$fail"
