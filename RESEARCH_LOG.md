# Research log — mihomo-crossborder-proxy (formerly hk-proxy)

One entry per session. Commands are copy-pasteable; outputs are trimmed but verbatim where they
carry the conclusion. Machine: this MacBook **in Hong Kong** (HKT / AS4760, Sham Shui Po,
`1.36.42.106`), mihomo `alpha-3035ae8`, system HTTP proxy **off** (`scutil --proxy`: HTTPEnable 0),
one hysteria2 node in the US (a US VPS (SJC edge, 158 ms RTT), address redacted).

This is the mirror of the Hyperliquid-access log on the same machine, written from Guangzhou four
days earlier: same question (which exit IP does a vendor accept?), opposite answer.

---

## 2026-12-14 — the sign flip: everything direct, only OpenAI/Anthropic proxied

### Hypothesis queue

1. Hong Kong needs the mainland rule set → test what actually fails. **Ruled out.**
2. Something is geo-blocked but reachable, so the failure is invisible → probe the vendor errors,
   not the HTTP 200. **Confirmed: OpenAI + Anthropic.**
3. The block is `HK` the country vs `HK` the IP range → A/B through a US exit. **Country confirmed.**
4. Gemini is blocked too (reputation) → probe both paths. **Not reproduced.**
5. The whole mainland internet degrades from HK → probe mainland hosts. **Partly: bilibili only, flaky.**

### 1. Where am I, and what is the proxy doing

```console
$ curl -s --noproxy '*' https://ipinfo.io/json
{"ip":"1.36.42.106","city":"Sham Shui Po","region":"Sham Shui Po District","country":"HK",
 "org":"AS4760 HKT Limited","timezone":"Asia/Hong_Kong"}
$ curl -s -x 127.0.0.1:7892 https://ipinfo.io/json
{"ip":"<us-node>","city":"…","country":"US","org":"<host>"}
$ scutil --proxy | grep -E 'HTTPEnable|HTTPSEnable|SOCKSEnable'
  HTTPEnable : 0
  HTTPSEnable : 0
  SOCKSEnable : 0
$ ps aux | grep -i mihomo | grep -v grep
lzwjava 9583 ... mihomo-darwin-amd64-v1-alpha-3035ae8      # mainland config, 7890/7891/7892, ctl 9090
$ curl -s 127.0.0.1:9090/configs | jq .tun.enable
false        # file says true — the running process never loaded it (same finding as 2026-12-09)
$ ping -c 5 <us-node> | tail -2
round-trip min/avg/max/stddev = 156.730/158.577/163.393/2.474 ms
```

### 2. Probe everything direct, decide by the vendor's own words

```console
$ curl -s --noproxy '*' https://chatgpt.com/cdn-cgi/trace | grep -E '^(ip|loc|colo)='
ip=1.36.42.106
colo=HKG
loc=HK                     # served, but this is the country that gets refused

$ curl -s --noproxy '*' https://api.openai.com/v1/models
403 {"error":{"code":"unsupported_country_region_territory","message":"Country, region, or territory not supported","type":"request_forbidden"}}
$ curl -s --noproxy '*' https://auth.openai.com/api/accounts/authorize
403 {"error":{"code":"unsupported_country_region_territory", ...}}    # login path too, not just API
$ curl -s --noproxy '*' https://platform.openai.com/api/auth/session
403 <!DOCTYPE html> ... Cloudflare

$ curl -s --noproxy '*' https://claude.ai/api/organizations
403 {"type":"error","error":{"type":"permission_error","message":"Claude isn't available in your region.","details":{"error_code":"region_unavailable", ...}}}
$ curl -s --noproxy '*' https://api.anthropic.com/v1/messages
403 {"error":{"type":"forbidden","message":"Request not allowed"}}
```

Everything else from the same line, same minute, no proxy:

```console
$ for u in https://api.deepseek.com/models https://chat.deepseek.com/ https://www.kimi.com/ \
>          https://api.moonshot.cn/v1/models https://chat.z.ai/ https://openrouter.ai/api/v1/models \
>          https://huggingface.co/api/models?limit=1 https://api.github.com/ https://www.youtube.com/ \
>          https://discord.com/api/v9/gateway https://www.netflix.com/hk/ https://store.steampowered.com/ \
>          https://api.x.ai/v1/models https://api.githubcopilot.com/models https://api.elevenlabs.io/v1/models; do
>   curl -s --noproxy '*' -A "$UA" -o /dev/null -w "%{http_code} $u\n" --max-time 15 "$u"; done
401 api.deepseek.com/models        202 chat.deepseek.com/        200 www.kimi.com/
401 api.moonshot.cn/v1/models      200 chat.z.ai/               200 openrouter.ai/api/v1/models
200 huggingface.co/api/models      200 api.github.com/          200 www.youtube.com/
200 discord.com/api/v9/gateway     302 www.netflix.com/hk/       200 store.steampowered.com/
401 api.x.ai/v1/models             400 api.githubcopilot.com/models   404 api.elevenlabs.io/v1/models
```

`401`/`400`/`404` there mean "reached the application, credentials missing". Not geo blocks.
`video.ust.hk`-style HK-local sites and HSBC/gov.hk/MTR/HKEX/OpenRice: all 200/301/302 direct.

### 3. A/B: same request, US exit

```console
$ curl -s -x http://127.0.0.1:7892 https://api.openai.com/v1/models
401 {"error":{"message":"Missing bearer authentication in header", ...}}       # key would work
$ curl -s -x http://127.0.0.1:7892 https://api.anthropic.com/v1/messages
405 {"type":"error","error":{"type":"invalid_request_error","message":"Method Not Allowed"}}
$ curl -s -x http://127.0.0.1:7892 https://chatgpt.com/cdn-cgi/trace | grep -E '^(ip|loc|colo)='
ip=<us-node>
colo=SJC
loc=US
```

`405` vs `403` on the same endpoint is the conclusion: the network path is identical, the country
is the only variable. (`claude.ai/` and `perplexity.ai/` via the US node return a Cloudflare
"Just a moment" 403 to `curl`'s UA — a browser challenge, not a geo block; do not read it as proof.)

### 4. What the proxy costs — median of 3, `%{time_total}`

```console
| host           | DIRECT (HK) | via the node |
| google.com     | 0.098s      | 0.409s  |
| youtube.com    | 0.296s      | 0.639s  |
| api.github.com | 0.123s      | 0.394s  |
| bilibili.com   | 0.072s      | 0.693s  |
| baidu.com      | 0.046s      | 0.043s  |    # only draw; baidu is anycast-ish and was warm
| api.openai.com | 0.036s→403  | 0.399s→401 |
| chatgpt.com    | 0.037s→HK   | 0.347s→US  |
```

3-10x for every host that does not need it. Conclusion: `MATCH,DIRECT` is the correct default, and
the trap here is the opposite of Guangzhou's.

### 5. Gemini, the honest negative result

```console
$ curl -s --noproxy '*' -A "$UA" -D - -o /dev/null https://gemini.google.com/app | head -1
HTTP/2 200
$ curl -s -x http://127.0.0.1:7892 -A "$UA" -D - -o /dev/null https://gemini.google.com/app | head -1
HTTP/2 200                     # identical page, identical CSP nonce shape
$ for p in '' '-x http://127.0.0.1:7892'; do curl -s $p https://generativelanguage.googleapis.com/v1beta/models | head -c 120; echo; done
{"error":{"code":403,"message":"Permission denied on the service.", ...}}    # HK
{"error":{"code":403,"message":"Permission denied on the service.", ...}}    # US  — keyless error, not geo
```

No measurable IP gate either way from this machine, so the Gemini rules stay commented out. Not a
"Gemini works in HK" claim — an "this host cannot prove it" note.

### 6. The mainland side of the mirror

```console
$ curl -s --noproxy '*' -A "$UA" -o /tmp/b -w '%{http_code}\n' https://www.bilibili.com/
302      # body: "Error: Site Redirect"
$ curl -s --noproxy '*' -o /dev/null -w '%{http_code} %{time_total}\n' https://www.bilibili.com/
200 0.063       # a few minutes later, no UA
```

Two different answers in the same minute; a mainland exit is needed to establish the baseline, and
this Mac has none. Left as an open question rather than a claim. Youku/iQiyi/QQ Music/Netease
landing pages all answer normally from HK.

### 7. Build and prove the config

```console
$ ./tools/render.sh
rendered -> <repo>/out/config-hk.yaml
configuration file /…/out/config-hk.yaml test is successful
$ ./tools/start-hk.sh
up: pid 12345, mixed proxy 127.0.0.1:7895, controller 127.0.0.1:9091
$ curl -s -x http://127.0.0.1:7895 https://chatgpt.com/cdn-cgi/trace | grep -E '^(ip|loc|colo)='
ip=<us-node> / colo=SJC / loc=US
$ curl -s -x http://127.0.0.1:7895 https://www.cloudflare.com/cdn-cgi/trace | grep -E '^(ip|loc|colo)='
ip=1.36.42.106 / colo=HKG / loc=HK
$ ./tools/geo-probe.sh -x 127.0.0.1:7895
country        US  (ip <us-node>, edge SJC) — this is what OpenAI sees
openai-api     OPEN (401 missing key — key would work)
openai-login   OPEN (400 — normal parse error, ChatGPT login reachable)
anthropic      OPEN (405 method not allowed = reached the app)
VERDICT: usable for ChatGPT + Claude from US
$ ./tools/geo-probe.sh            # the same line, no proxy
country        HK  (ip 1.36.42.106, edge HKG) — this is what OpenAI sees
openai-api     REFUSED (403 unsupported_country_region_territory)
anthropic      REFUSED (403 {"error":{"type":"forbidden","message":"Request not allowed"}})
claude-web     REFUSED (403 region_unavailable)
VERDICT: ChatGPT/Claude REFUSED from HK — pick a node in another country
```

### Bugs found while building this

* `geo-probe.sh` reported the *direct* country even when run through the proxy, because `ipinfo.io`
  is (correctly) routed `DIRECT` by the config. Fixed: read the country from
  `chatgpt.com/cdn-cgi/trace`, i.e. from the path OpenAI actually sees.
* `geo-probe.sh -x` was rejected by its own argument check — `getopts` does not shift `$#`, needs
  `shift $((OPTIND-1))`.
* `global-client-fingerprint` is deprecated in `alpha-3035ae8`; set `client-fingerprint` on the
  proxy instead, or every config test prints a warning.
* hysteria2 without `alpn: [h3]` is the classic silent handshake failure; set it on the node.

---

## 2026-12-14 (later) — installed as two switchable profiles (**superseded**, see the end)

The question changed from "what should the policy be" to "I move between Shenzhen and Hong Kong
about once a week, how do I switch without reconfiguring anything".

### Decision: same ports, symlinked active profile, launchd

* Both profiles live in `~/.config/mihomo/profiles/` as `hk.yaml` and `sz.yaml` and use **identical
  ports** (`7890` http, `7891` socks, `7892` mixed, `9090` controller). Switching therefore never
  invalidates the macOS system proxy, `GLOBAL_PROXY`/`HTTP_PROXY` in the shell, or any app that
  points at `127.0.0.1:7892`.
* `~/.config/mihomo/config.yaml` became a **symlink** to the active profile. The symlink is the
  "current city"; `launchctl kickstart -k` makes mihomo re-read it.
* mihomo moved from a hand-started terminal process to a launchd agent
  (`~/Library/LaunchAgents/com.lzwjava.mihomo.plist`, `KeepAlive: {SuccessfulExit: false}`), so it
  is up after a reboot in either city.
* `~/bin/proxy` (installed from `tools/proxy`) is the whole interface.

```console
$ ./tools/install.sh hk
backup   : config.yaml.bak.20261214235000
profile  : sz.yaml <- existing mainland config
profile  : hk.yaml <- rendered config-hk.yaml (port layout identical to sz.yaml)
cli      : ~/bin/proxy (hk | sz | status | probe | restart | on | off | log)
agent    : ~/Library/LaunchAgents/com.lzwjava.mihomo.plist

live profile : hk  ->  profiles/hk.yaml
mihomo       : running on mixed-port 7892
system proxy : Wi-Fi  (HTTPEnable=0 HTTPSEnable=0 SOCKSEnable=0)
  exit seen by OpenAI : US  (<us-node>)
  ChatGPT             : usable
  Claude              : usable
```

Round trip, both directions:

```console
$ proxy sz
validating sz.yaml …
live profile: sz  (/Users/lzwjava/.config/mihomo/profiles/sz.yaml)
mihomo up on 127.0.0.1:7892 (ctl :9090)
  exit seen by OpenAI : US  (<us-node>)   # the mainland config already sent OpenAI to Proxy
  ChatGPT             : usable

$ proxy hk
validating hk.yaml …
live profile: hk  (/Users/lzwjava/.config/mihomo/profiles/hk.yaml)
mihomo up on 127.0.0.1:7892 (ctl :9090)
  exit seen by OpenAI : US  (<us-node>)
  ChatGPT             : usable

$ launchctl list | grep mihomo
66019  0  com.lzwjava.mihomo
$ ps -o command= -p 66019
/Users/lzwjava/bin/mihomo-darwin-amd64-v1-alpha-3035ae8 -d /Users/lzwjava/.config/mihomo -f /Users/lzwjava/.config/mihomo/config.yaml
```

### Bugs found while installing

* `proxy sz` first printed `ChatGPT : ? (000)` — the switch reported success while the new listener
  was still binding, because `ctl_up` was answered by the *dying* process during `kickstart -k`.
  Fixed: settle 0.5 s, then require the controller **and** a real proxied
  `cp.cloudflare.com/generate_204` before declaring success.
* `field()` returned the inline YAML comment (`7892           # HTTP+SOCKS …`), which produced
  `http://127.0.0.1:7892           # …` and `000` on every probe. Fixed by stripping `#…`.
* Unprivileged launchd + the mainland profile's `tun: enable: true`:
  `Start TUN listening error: configure tun interface: Connect: operation not permitted`. Harmless
  (process keeps running, same effective state as before), but noisy — set `tun.enable:false`, or
  use a LaunchDaemon if TUN is actually wanted.
* `~/bin` is already on `PATH` here, so `proxy` works bare; the installed copy is what runs, so
  after editing `tools/proxy` re-run `install -m 755 tools/proxy ~/bin/proxy`.

### Repo naming (same day) — hong-proxy → hk-proxy → crossborder → mihomo-crossborder-proxy

Four names in one afternoon, each rejected on a real objection rather than taste:

| name | objection |
|---|---|
| `hong-proxy` | it is not a Hong Kong proxy, it is a *policy*; the tool prefix is noise |
| `hk-proxy` | under-describes the repo by half — `cn.yaml` is the other half |
| `crossborder` | right idea (深圳 ⇄ 香港, weekly), but drops the core |
| `mihomo-crossborder-proxy` | final: core + the two-sided nature + what it is |

Kept in mind: the `mihomo` in the name describes the *files*, not the value. The files run as-is on
anything bundling the mihomo core (mihomo, Clash Verge Rev, FlClash, ClashX.Meta); on Stash /
Clash Premium the node must be inlined and `unified-delay` / `tcp-concurrent` / `find-process-mode`
dropped; on Surge / sing-box the YAML does not port at all, but the rule list does. So the durable
artifact is 10 AI domains + 13 Hong Kong domains + `MATCH,DIRECT`, and the name should not pretend
otherwise.

### Profile naming

`profiles/sz.yaml` renamed to **`profiles/mainland.yaml`** — "sz" was shorthand for a city, but the
profile is the whole mainland policy (`MATCH,Proxy` + China direct), not Shenzhen-specific, and the
same file is what gets used in Guangzhou, Shanghai, Beijing. `proxy mainland` is the command;
`proxy sz` / `proxy cn` / `proxy shenzhen` stay as aliases so old shell history keeps working.
The transcript above still says `sz` because that is what was typed at the time.

### Superseded: kept two files and one flag instead

The launchd + symlinked-profile + `proxy` switcher described above works, but it is three moving
parts too many for something used once a week. The final shape is:

* `hk.yaml` and `cn.yaml` — self-contained policies, identical ports, no server inside either.
* `~/.config/mihomo/nodes.yaml` — the only file with a real address and password, git-ignored, and
  loaded by both configs through a `type: file` proxy-provider (`use: [local]`).
* switch with `-f`: `mihomo -d ~/.config/mihomo -f ~/projects/mihomo-crossborder-proxy/hk.yaml` or `… cn.yaml`.

Removed: `~/.config/mihomo/profiles/`, the `config.yaml` symlink, `~/bin/proxy`, and the launchd
agent `com.lzwjava.mihomo`. `tools/render.sh`, `tools/install.sh` and `tools/proxy` are gone from
the repo too; only `tools/geo-probe.sh` survived, because it is a diagnostic, not plumbing.

Two bugs this last rewrite surfaced, both worth remembering:

* **`select` groups default to their first member.** `Proxy` written as `proxies: [DIRECT]` +
  `use: [local]` chose DIRECT for everything: `api.openai.com` answered `403
  unsupported_country_region_territory` through a perfectly healthy US node, which reads exactly
  like a dead server. Node first, no DIRECT member.
* **A password parsed without stripping the trailing YAML comment** became 94 characters
  (quoted password + `   # …` comment), and hysteria2 answered `authentication failed, status code: 404` — the
  provider file carried the mangled value, so the whole profile looked broken. Every value that
  gets copied into a config needs `sed 's/[[:space:]]*#.*$//'` first.

Verified after the rewrite, both directions:

```console
$ mihomo -d ~/.config/mihomo -f ~/projects/mihomo-crossborder-proxy/hk.yaml &
chatgpt.com/cdn-cgi/trace -> ip=<us-node> loc=US      cloudflare.com/… -> ip=<hkt-ip> loc=HK
api.openai.com/v1/models -> 401                       api.anthropic.com/v1/messages -> 405
$ mihomo -d ~/.config/mihomo -f ~/projects/mihomo-crossborder-proxy/cn.yaml &
cloudflare.com/… -> ip=<us-node> loc=US               api.openai.com/v1/models -> 401
baidu.com -> 200 (DIRECT)
```

---

## 2026-12-15 — "Please try again later. If you are using a VPN, try turning it off"

ChatGPT showed Cloudflare's block page with `[IP:1.36.42.106 | Ray ID:a69e7c4aa85ee2f3]` while
mihomo was running. The bracketed IP is the diagnosis, not noise: it is the **Hong Kong** address,
so the request never entered mihomo. `-HKG` in the ray id confirms the edge.

```console
$ curl --noproxy '*' -A "$UA" -D - https://chatgpt.com/ -o /dev/null | head -3
HTTP/2 403            server: cloudflare      cf-ray: …-HKG
$ curl -x http://127.0.0.1:7890 -A "$UA" -D - https://chatgpt.com/ -o /dev/null | head -3
HTTP/2 200            cf-ray: …-SJC          # the same request, through the node
$ curl -s -x http://127.0.0.1:7890 https://chatgpt.com/cdn-cgi/trace | grep -E '^(ip|loc)='
ip=<us-node>
loc=US
```

Meanwhile the OS side was correct all along: `scutil --proxy` showed HTTPEnable/HTTPSEnable=1,
`HTTPPort/HTTPSPort=7890`, and `networksetup -getwebproxy Wi-Fi` agreed. So the proxy was on, the
node worked, and the *browser* was still holding a direct HTTP/2 connection to `chatgpt.com` from
before. Quitting the browser completely (not just reloading the tab) fixed it.

Lesson for the README: **"the system proxy is enabled" is not evidence that a request was proxied.**
The only trustworthy check is the country the vendor reports for that app —
`https://chatgpt.com/cdn-cgi/trace`, or the `[IP:…]` line on any Cloudflare error page.
