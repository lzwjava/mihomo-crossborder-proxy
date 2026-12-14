# mihomo-crossborder-proxy

**One machine, two egress truths.** A laptop that moves between **Hong Kong and the mainland** about
once a week — direct-first in one city, tunnel-first in the other, one `-f` flag apart.

`hk.yaml` sends almost everything DIRECT and only the services that refuse a Hong Kong IP
(ChatGPT, Claude) through the node. `cn.yaml` is its mirror image: the same node carries almost
everything, and mainland domains go DIRECT. Same ports, same node file.

![The mihomo-crossborder-proxy repository](assets/repo.png)

The "crossborder" in the name is literal. This started as one person's weekly 深圳 ⇄ 香港 commute,
and the two files are the two sides of it.

| ChatGPT from a Hong Kong IP | ChatGPT through `hk.yaml` | Claude through `hk.yaml` |
|:---:|:---:|:---:|
| ![ChatGPT refusing Hong Kong](assets/chatgpt_block.png) | ![ChatGPT working through the node](assets/gpt_ok.png) | ![Claude working through the node](assets/claude_ok.png) |
| `403`, and the page names the IP `1.36.42.106` — Hong Kong | loads, exits in the US | loads, exits in the US |

Same laptop, same browser, same minute. The only change is which YAML mihomo was started with.

Measured on an HKT residential line in Sham Shui Po (`AS4760`, `1.36.42.106`) starting
**2026-12-14**. The city *and* the ISP are the point — everything below was measured there, not
inferred from a vendor's marketing page.

---

## Contents

- [Quick start](#quick-start)
- [The idea in one table](#the-idea-in-one-table)
- [How big the difference is](#how-big-the-difference-is)
- [What needs a proxy from Hong Kong](#what-needs-a-proxy-from-hong-kong) — and what only looks like it does
- [The evidence, verbatim](#the-evidence-verbatim)
- [The config, decision by decision](#the-config-decision-by-decision)
- [Day-to-day use](#day-to-day-use)
- [Two traps that cost me an evening](#two-traps-that-cost-me-an-evening)
- [Troubleshooting: is the proxy actually in the path?](#troubleshooting-is-the-proxy-actually-in-the-path)
- [`tools/geo-probe.sh`](#toolsgeo-probesh)
- [Open questions](#open-questions)
- [中文摘要](#中文摘要给香港朋友看的版本)

---

## Quick start

```console
# 1. the node (the only secret; git-ignored)
$ cp nodes.example.yaml ~/.config/mihomo/nodes.yaml       # fill in server + password
$ chmod 600 ~/.config/mihomo/nodes.yaml

# 2. the policies
$ cp hk.yaml cn.yaml ~/.config/mihomo/

# 3. run the one you are in
$ mihomo -d ~/.config/mihomo -f ~/.config/mihomo/hk.yaml   # in Hong Kong
$ mihomo -d ~/.config/mihomo -f ~/.config/mihomo/cn.yaml   # in the mainland

# 4. prove it, don't assume it
$ ./tools/geo-probe.sh -x 127.0.0.1:7892
```

Running straight out of the clone works too — `-d` decides where `./nodes.yaml` is looked up, not
where the YAML lives. Copying into `~/.config/mihomo/` just keeps all three files in one place
(re-copy after editing the repo copy).

```
├── hk.yaml               # Hong Kong: almost everything DIRECT, AI via the node
├── cn.yaml               # mainland:  almost everything via the node, China DIRECT
├── nodes.example.yaml    # -> copy to ~/.config/mihomo/nodes.yaml, fill in your node
├── assets/               # the three screenshots above
└── tools/geo-probe.sh    # "can this line reach ChatGPT?" in one command, exit 0/1
```

Both YAMLs load the node from `~/.config/mihomo/nodes.yaml` through a `type: file` proxy-provider,
so the two files in this repo hold **no server address and no password** and are safe to publish.
Every IP below is redacted to `<us-node>`. MIT licensed.

**The `mihomo` in the name describes the files, not the value.** These run as-is on anything
bundling the mihomo core — mihomo, Clash Verge Rev, FlClash, ClashX.Meta. On Stash or Clash Premium,
inline the node and drop `unified-delay` / `tcp-concurrent` / `find-process-mode`. On Surge or
sing-box the YAML does not port, but the rule list does — 10 AI domains, 12 Hong Kong domains,
`MATCH,DIRECT` — and that list is the actual asset.

Grades: **[LIVE]** = measured on this machine, command in `tools/geo-probe.sh` or
`RESEARCH_LOG.md` · **[INFERENCE]** = my reconstruction.

---

## The idea in one table

| | mainland (`cn.yaml`) | Hong Kong (`hk.yaml`) |
|---|---|---|
| default route | proxy | **DIRECT** |
| exceptions | China domains → DIRECT | OpenAI + Anthropic → proxy |
| a missing rule means | the site does not load | the site loads, just slower |
| the safe default is | `MATCH,Proxy` | **`MATCH,DIRECT`** |
| the cost of paranoia | nothing | 3–10× latency on nearly every request |

That inversion is the whole repo. Hong Kong is one of the very few places where nearly the entire
internet is simply open — Google, YouTube, GitHub, X, Discord, Netflix, Steam, Hugging Face, even
mainland services like DeepSeek, Kimi and Z.ai, all of it, no proxy, 40–300 ms — **except two
vendors, which refuse the city outright.**

So the question here is not "what needs a tunnel?" but "what deserves one?". The answer is a very
short list, and ChatGPT/Claude are at the top of it.

---

## How big the difference is

Median of 3 `curl` total times from `1.36.42.106`, 2026-12-14:

| host | DIRECT (HK) | via the US node (SJC, 158 ms RTT) |
|---|---|---|
| google.com | **0.098 s** | 0.409 s |
| youtube.com | **0.296 s** | 0.639 s |
| api.github.com | **0.123 s** | 0.394 s |
| bilibili.com | **0.072 s** | 0.693 s |
| baidu.com | **0.046 s** | 0.043 s *(cached/anycast — the only draw)* |
| api.openai.com | 0.036 s → **403** | 0.399 s → **401** |
| chatgpt.com | 0.037 s → loc=**HK** | 0.347 s → loc=**US** |

Notice the last two rows: **fast and wrong, versus slow and right.** Latency is not the metric that
matters for those hosts — the exit country is. That single observation is the entire design of this
config.

`ping <us-node>` → `156/158/163 ms` (min/avg/max). The US hop costs ~158 ms of RTT on every
connection, which is why the AI group is a `fallback` over one node and not a global tunnel:
"tunnel everything" is not conservative in Hong Kong, it is just slow. **[LIVE]**

---

## What needs a proxy from Hong Kong

Measured direct from HK. "Needs proxy" is decided by the vendor's own error, not by reputation:

| service | HK direct | verdict |
|---|---|---|
| OpenAI / ChatGPT (API **and** login) | `403 unsupported_country_region_territory` | **proxy** |
| Anthropic / Claude | `403 region_unavailable` | **proxy** |
| Gemini web / API | `200` / `403`, identical to the US path | leave direct (unproven) |
| Perplexity, Copilot, Grok/xAI | Cloudflare challenge / `400` missing auth / `401` | direct — normal unauthenticated answers |
| GitHub, Hugging Face, OpenRouter, Discord, YouTube, Netflix, Steam | `200` | direct |
| DeepSeek, Moonshot/Kimi, Z.ai | `401` / `200` / `200` | direct — mainland AI is *not* blocked from HK |

Rule of thumb for this city:

> A **403 whose body names a country** is a proxy problem. A **401/400/405** is an auth problem.
> A Cloudflare **"Just a moment"** is a browser problem.

Gemini is deliberately left out: `gemini.google.com/app` returns an identical `200` from HK and from
the US node, and `generativelanguage.googleapis.com` returns the identical keyless
`403 Permission denied on the service` both ways. No IP-level gate is measurable from this machine,
so the three Gemini domains sit commented-out in the config instead of being cargo-culted in.

---

## The evidence, verbatim

```console
$ curl -s --noproxy '*' https://api.openai.com/v1/models
{"error":{"code":"unsupported_country_region_territory","message":"Country, region, or territory not supported","param":null,"type":"request_forbidden"}}

$ curl -s --noproxy '*' https://auth.openai.com/api/accounts/authorize
403  {"error":{"code":"unsupported_country_region_territory", ...}}      # login, not just API

$ curl -s --noproxy '*' https://claude.ai/api/organizations
{"type":"error","error":{"type":"permission_error","message":"Claude isn't available in your region.","details":{"error_code":"region_unavailable", ...}}}

$ curl -s --noproxy '*' https://api.anthropic.com/v1/messages          # HK
{"error":{"type":"forbidden","message":"Request not allowed"}}          # 403
$ curl -s -x http://127.0.0.1:7892 https://api.anthropic.com/v1/messages   # same request, US exit
                                                                        # 405 Method Not Allowed
```

The 403/405 A/B is the useful trick: a `405` on a GET to a POST-only endpoint means the request
**reached Anthropic's application**, so the network path is fine and only the country was refused.
**[LIVE]**

A Hong Kong IP is not a US IP with more latency — it is a **third region**. Support lists are written
per country code, and HK is its own entry: OpenAI's supported-country list does not include Hong
Kong, while DeepSeek, Moonshot, Z.ai and OpenRouter all answer fine from the same line. HK is
*simultaneously* outside OpenAI's map and inside China's internet, which is exactly why one policy
cannot cover both. **[INFERENCE, from the probes above]**

---

## The config, decision by decision

`hk.yaml` (the mainland counterpart is `cn.yaml`):

| decision | value | why |
|---|---|---|
| default route | `MATCH,DIRECT` | the whole point; a dropped rule costs milliseconds, not access |
| AI group | `fallback` over the provider's nodes | add a JP/SG node to `nodes.yaml` and it is picked up automatically; 158 ms → ~40 ms is the cheapest win available |
| port layout | **identical to `cn.yaml`**: 7890/7891/7892, controller 9090 | switching is just `-f`, so no client, env var or OS setting changes |
| DNS | fake-ip, 1.1.1.1 + `dns.google`, `+.cn` → AliDNS | in HK the foreign resolvers are reachable directly; no mainland fallback-filter dance needed |
| TUN | `enable: false` | HK banking/Octopus/PayMe traffic must not be captured by accident; turn it on deliberately on untrusted Wi-Fi |
| HK domains | explicit `DIRECT` for HSBC/gov.hk/MTR/Octopus/PayMe/HKJC/HKEX/OpenRice | they are why you have a local line; a foreign exit makes them behave oddly |

Health checks are `generate_204`, deliberately: they prove a node is *alive*, and nothing more.
A node behind a Hong Kong exit passes that check and still gets `403
unsupported_country_region_territory` on the real request. **Verify nodes with
`tools/geo-probe.sh -x …`, never with a ping.**

---

## Day-to-day use

```console
~/projects/mihomo-crossborder-proxy/         # the repo: edit here
├── hk.yaml
├── cn.yaml
├── nodes.example.yaml
└── tools/geo-probe.sh

~/.config/mihomo/            # where it actually runs
├── hk.yaml               # copied from the repo
├── cn.yaml               # copied from the repo
├── nodes.yaml            # your node, chmod 600, git-ignored  <- the only secret
├── Rules/  cache.db  geoip.metadb
└── mihomo.log
```

`-d` is the working directory mihomo needs (`cache.db`, `Rules/`, and the `./nodes.yaml` both configs
load). Both configs use the same ports, so the system proxy, `HTTP_PROXY`, browsers and IDEs never
need touching — switching is kill + rerun:

```console
$ pkill -f 'mihomo-darwin.*-f' ; nohup mihomo -d ~/.config/mihomo \
    -f ~/.config/mihomo/cn.yaml >> ~/.config/mihomo/mihomo.log 2>&1 &
```

Verified end to end on 2026-12-14, both directions:

| run with | `cloudflare.com/cdn-cgi/trace` | `api.openai.com/v1/models` | meaning |
|---|---|---|---|
| `-f hk.yaml` | `loc=HK` | `401` | local traffic stays local, ChatGPT exits in the US |
| `-f cn.yaml` | `loc=US` | `401` | everything exits in the US |

**[LIVE]**

---

## Two traps that cost me an evening

**1. A `select` group defaults to its first member.** A group written as `proxies: [DIRECT]` +
`use: [local]` silently routes everything DIRECT and looks exactly like "the node is broken"
(`403 unsupported_country_region_territory` on every AI request). Both configs keep the node first
and carry no DIRECT member in those groups.

**2. Never parse a YAML line without stripping its trailing comment.** A password read as
`'s3cretpassword'   # some trailing comment` becomes a 94-character string, and hysteria2 answers
`authentication failed, status code: 404` — which looks like a dead server, not a parsing bug.

---

## Troubleshooting: is the proxy actually in the path?

A proxy being on proves nothing; a browser can quietly hold a direct connection and still show you a
foreign IP in the error page. The site's own error page usually tells you — Cloudflare prints the
address *it* saw:

```
Please try again later. If you are using a VPN, try turning it off.
[IP:1.36.42.106 | Ray ID:a69e7c4aa85ee2f3]
```

That `[IP:…]` is the verdict:

| what you see | meaning | fix |
|---|---|---|
| your **Hong Kong** IP, `ray …-HKG` | the request never reached mihomo | the app bypassed the proxy — quit and reopen the browser (Chrome reuses an existing direct HTTP/2 connection), disable proxy extensions, or use TUN |
| the **node** IP, `ray …-SJC` (or `-NRT`/`-SIN`) | mihomo is in the path and the node is the problem | the exit is flagged or geo-refused; switch node, or `tools/geo-probe.sh -x 127.0.0.1:7890` to name the error |

Browser-side one-liner, same profile, same tab: open `https://chatgpt.com/cdn-cgi/trace` and read
`loc=`. It prints the country the vendor sees **for that app**, which is the only opinion that
matters.

```console
$ curl --noproxy '*' -A "$UA" https://chatgpt.com/       # 403  cf-ray …-HKG
$ curl -x http://127.0.0.1:7890  https://chatgpt.com/    # 200  cf-ray …-SJC
$ curl -s -x http://127.0.0.1:7890 https://chatgpt.com/cdn-cgi/trace | grep -E '^(ip|loc)='
ip=<us-node>
loc=US
```

If the browser insists on going direct, stop arguing with it and turn on TUN (`tun.enable: true`,
run with `sudo`): the HTTP proxy only covers apps that honour it.

---

## `tools/geo-probe.sh`

"Can this line reach ChatGPT?" in one command — for a friend's laptop, or a cron job that tells you
when a node's country changed under you (nodes get re-provisioned in new regions without anyone
renaming them).

```console
$ ./tools/geo-probe.sh                       # direct, i.e. "what this IP looks like to them"
country        HK  (ip <hkt-ip>, edge HKG) — this is what OpenAI sees
openai-api     REFUSED (403 unsupported_country_region_territory)
openai-login   REFUSED (403 unsupported_country_region_territory)
anthropic      REFUSED (403 {"error":{"type":"forbidden","message":"Request not allowed"}})
claude-web     REFUSED (403 region_unavailable)
...
VERDICT: ChatGPT/Claude REFUSED from HK — pick a node in another country
```

Pass `-x 127.0.0.1:7892` to test through whichever config is running:

```console
$ ./tools/geo-probe.sh -x 127.0.0.1:7892
country        US  (ip <us-node>, edge SJC) — this is what OpenAI sees
openai-api     OPEN (401 missing key — key would work)
anthropic      OPEN (405 method not allowed = reached the app)
```

Exit code `1` when refused, `0` when usable.

---

## Open questions

1. **Get a JP or SG node.** 158 ms → ~40 ms for ChatGPT, and Claude's streaming is where the RTT
   actually shows. Drop it into the `AI` fallback above `US-Hysteria2`.
2. **Gemini is unproven.** Test with a real Google account from an HK IP versus the US node; if the
   reply is "not available in your country", uncomment the three Gemini rules.
3. **Mainland video from HK.** `bilibili` gave both a `302 "Site Redirect"` and a `200` in the same
   minute — the mainland-only frontend treats HK as foreign. Needs a mainland exit to establish what
   a Hong Kong IP is actually served. **[LIVE, 2 observations, flaky]**
4. **TUN, for the apps that ignore the system proxy.** Turn it on deliberately, then re-check
   HSBC/PayMe, because that is the failure this city punishes.
5. **Is the block on HK IP ranges or on HK as a country?** Both vendors answer per country code
   (`region_unavailable`), and both accept a US exit from the same TCP client, so it is the country
   field. A VPS in Shenzhen reached with a Hong Kong-looking SNI would settle whether any mainland
   range is accepted — not worth the ToS risk, but it is the interesting experiment.

MIT licensed.

---

## 中文摘要（给香港朋友看的版本）

香港跟大陆是反过来的：在大陆几乎什么都要走代理，只有国内网站直连；**在香港几乎什么都直连，
只有少数公司不认香港 IP，那几家才走代理**。实测（HKT 家宽，深水埗）：

* Google / YouTube / GitHub / Hugging Face / Discord / Netflix / Steam / DeepSeek / Kimi /
  OpenRouter **全部 200，几十到几百毫秒**，走美国节点反而慢 3–10 倍。
* **OpenAI 和 Anthropic 不认香港**：`403 unsupported_country_region_territory`、
  `403 region_unavailable`，"Claude isn't available in your region"。所以 **ChatGPT 一定要走代理**，
  而且出口不能是香港/大陆/澳门，必须是美国、日本、新加坡这类地区。
* 所以 `hk.yaml` 只做一件事：把 OpenAI/Anthropic 送进 `AI` 组，其余 `MATCH,DIRECT`。
  规则漏了的后果不是"网站打不开"，而是"慢一点"——跟大陆正好相反。
* 一周大陆、一周香港的切换方式：两份配置，端口完全一样，换一个 `-f` 就行：

  ```console
  $ mihomo -d ~/.config/mihomo -f ~/.config/mihomo/hk.yaml   # 在香港
  $ mihomo -d ~/.config/mihomo -f ~/.config/mihomo/cn.yaml   # 在大陆
  ```

  浏览器、IDE、终端环境变量都不用动，因为两边端口一致（7890/7891/7892，控制口 9090）。
  节点只写在 `~/.config/mihomo/nodes.yaml` 里，两份配置都不含服务器和密码。
* 一条命令就能验证任何一条线路行不行（可以拿去演示）：
  `./tools/geo-probe.sh` 直连测，`-x 127.0.0.1:7892` 走当前配置测。
