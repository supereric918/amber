<div align="center">

[English](README.md) &nbsp;|&nbsp; **简体中文**

# Amber · 琥珀

**让你的 Agent 记忆如琥珀般历久弥新。**

*基于 PostgreSQL 17、`pgvector` 与 `pg_trgm` 的多 Agent 共享记忆与资产中枢：数据库列级防篡改、只追加版本链、中英 RRF 混合检索、回答前自动唤起钩子。*

[![CI](https://github.com/supereric918/amber/actions/workflows/ci.yml/badge.svg)](https://github.com/supereric918/amber/actions/workflows/ci.yml)
[![PostgreSQL 17 + pgvector](https://img.shields.io/badge/PostgreSQL-17%20%2B%20pgvector-336791?logo=postgresql&logoColor=white)](db/init.sql)
[![License: AGPL-3.0 + Commercial](https://img.shields.io/badge/license-AGPL--3.0%20%2B%20Commercial-0ea5e9)](COMMERCIAL-LICENSE.md)
[![Tests: 62 + 11](https://img.shields.io/badge/tests-62%20core%20%2B%2011%20hook-22c55e)](#本地测试)

<br>

<img src="assets/hero-zh.jpg" alt="琥珀 · Amber — 让你的 Agent 记忆如琥珀般历久弥新" width="900">

<sub>真实实战验证：作者本机 <strong>14 个 Agent 身份</strong>通过单个 HTTP 实例日常共享约 <strong>16,000 条记忆</strong>；自带 <code>integrations/recall_hook.py</code> 在 AI 开口回答前自动拉起相关历史。</sub>

<br><br>

<img src="assets/demo-zh.gif" alt="琥珀动态演示：回答前自动唤起记忆、多端实时共享与数据库底层防幻觉锁" width="900">

</div>

---

## 为什么需要 `Amber（琥珀）`

多 Agent 协同跑久了，几乎每个人都会撞上同一条底层规律：**AI 聊天窗口天生是健忘且互相隔离的，而纯文本共享笔记会让 AI 把昨天随口猜的结论当成今天确凿的事实继续往下编。想让多端 Agent 越用越准，必须共用同一份数据库记忆、在回答前自动把历史推到它眼前，并在数据库底层把“AI 写的草稿”和“人核实过的事实”彻底拆开。**

**装完 `Amber（琥珀）` 后，明天早上打开电脑最直观的变化：**
- 昨晚在 Claude Code 里踩过的坑，今早打开 Cursor 或 Antigravity 一张嘴它就自动想起来，再也不用把背景重讲一遍。
- AI 自己随口猜的结论永远混不进「已核验事实」——PostgreSQL 数据库底层直接拦截越权写入，完全不依赖提示词自律。
- 就算本地 Ollama 或向量模型断线，写入照样落库、检索无缝降级为毫秒级中英关键词搜索，干活不中断。

## 六大核心工程能力

| 能力 | 解决什么真实卡点 | 底层实现 |
|---|---|---|
| **1. 跨端真共享，一次学到全军受用** | Claude Code、Cursor、OpenCode、Antigravity 各自为政，换个端背景全丢 | 单 HTTP MCP 实例（`/mcp/<agentId>` + 分端独立 Bearer Token + `AsyncLocalStorage` 身份绑定）＋ `stdio` 双模式 |
| **2. 回答前主动唤起（Pre-Prompt Recall）** | 记忆存进库里却指望 AI 主动想起来去搜，经常漏查重踩老坑 | 内置零依赖 [`integrations/recall_hook.py`](integrations/README.zh-CN.md)，在 Claude Code / Antigravity 回答前自动检索并注入最相关历史 |
| **3. 数据库层防 AI 自签“已核验”** | 靠提示词哄 AI 别乱改 `verified` 标记极易失守，昨天的幻觉混成今天的事实 | PostgreSQL 列级权限（`memory_hub_app` 禁写 `verified`/`content`/`agent_id`、禁物理删行）＋ **行级隔离（RLS）** ＋ MCP 接口彻底移除 `mem_verify`，仅人类管理员 CLI 持 `ADMIN_DATABASE_URL` 盖章并落 `audit_log` |
| **4. 只追加不覆盖的版本链** | 纯文本覆盖修改直接抹掉旧结论，出了问题查不清来龙去脉 | `mem_update` 事务内 `SELECT ... FOR UPDATE` 锁行，旧版标 `superseded` 原地留档、新版 `supersedes_id` 串联，`mem_history` 全程可追溯 |
| **5. 中英混合检索 ＋ 断模型优雅降级** | 纯向量漏精确专有名词，纯关键词不懂语义，Embedding 挂掉全线瘫痪 | 并行跑 `pgvector` HNSW 余弦检索 ＋ 零依赖中英切词 `pg_trgm` GIN 检索，再用 RRF（`k=60`）融合与指纹去重；Embedding 断线时写入自动以 `embedding=NULL` 落库、检索无缝降级 `kw-only` |
| **6. 不止存记忆，更是多端资产台账** | 电脑里装了一堆 Skills 与 MCP 服务，换个端就找不到哪配了啥 | 内置 `skills_registry`、`mcp_registry` 与 `hub_stats`（24h 滚动写入配额事务加锁限流＋水位审计），跨端共享同一张技能与工具地图 |

### 架构总览

```mermaid
flowchart LR
  A["Agent A (Claude Code / Cursor)"] -->|"POST /mcp/agent-a + Bearer tokenA"| H["Amber (--http)"]
  B["Agent B (OpenCode / Antigravity)"] -->|"POST /mcp/agent-b + Bearer tokenB"| H
  C["本地 stdio 客户端"] -->|"AGENT_ID 环境变量"| S["Amber (stdio)"]
  HK["Pre-Prompt Recall Hook"] -->|"回答前自动检索"| H
  H -->|"AsyncLocalStorage 身份绑定 + RLS"| P[("PostgreSQL 17 + pgvector + pg_trgm")]
  S --> P
  H -->|"POST /v1/embeddings (http/https)"| E["Ollama 或 OpenAI 兼容 API"]
  S --> E
  ADM["管理员 CLI (verify_cli / archive_cli)"] -->|"ADMIN_DATABASE_URL (memory_hub_admin)"| P
```

## 5 分钟快速启动（Docker Compose）

> **上手门槛提示**：Amber 依托 Docker + PostgreSQL 17，适合同时用 2 个以上 AI 客户端的重度玩家或研发团队。如果你是刚接触 AI Agent 的纯新手，建议先花 30 秒体验零依赖的 [`nomos（约法）`](https://github.com/supereric918/nomos/blob/main/README.zh-CN.md) 与 [`html-deck-to-pdf（一稿过）`](https://github.com/supereric918/html-deck-to-pdf/blob/main/README.zh-CN.md)。

> **不想自己手配 Docker 和 `.env`？直接把下面这句话发给你的 AI 助手：**  
> `请阅读 https://github.com/supereric918/amber，检查我本机的 Docker 环境，生成强随机密码写入 .env，帮我启动 Amber 并验证 /health 返回 200。`

1. 复制 `.env.example` 为 `.env`，替换全部 `change-me-*` 密码与 Token：

```bash
cp .env.example .env
```

2. 启动 PostgreSQL（`pgvector/pgvector:pg17`）、`amber` 与可选的本地 `ollama` 服务：

```bash
docker compose --profile ollama up -d --build
```

3. 拉取 768 维 embedding 模型（本仓库与 Docker 镜像均不捆绑任何模型权重）。在模型拉取完成前，`amber` 的 `/health` 会短暂返回 `503`（unhealthy），期间关键词检索仍可工作：

```bash
docker compose --profile ollama exec ollama ollama pull nomic-embed-text
```

> 密码说明：若 `APP_DB_PASSWORD` 或 `ADMIN_DB_PASSWORD` 含 URL 特殊字符（如 `@`、`:`、`/`、`?`、`#`、`%`），在 `DATABASE_URL` / `ADMIN_DATABASE_URL` 中须先做 URL 编码，或直接用 `openssl rand -hex 24` 生成纯十六进制密码。

4. 检查健康状态（仅当 PostgreSQL 与 embedding 端点均正常且维度匹配时返回 HTTP `200`）：

```bash
curl -s http://127.0.0.1:11440/health
```

5. 以 `agent-a` 身份调用一次 MCP 写入：

```bash
curl -s -X POST http://127.0.0.1:11440/mcp/agent-a \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer <token-a>" \
  -d '{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"mem_write","arguments":{"scope":"env_fact","content":"Staging PostgreSQL uses pgvector 0.8","tags":["postgres"]}}}'
```

若改用 OpenAI 或其他兼容 `/v1/embeddings` 的 HTTPS 接口，启动时去掉 `--profile ollama`，并在 `.env` 中设置 `EMBED_URL`、`EMBED_API_KEY`、`EMBED_MODEL` 与 `EMBED_DIMS`（建库前保持一致）。

> 说明：`db/init.sql` 支持通过 `-v EMBED_DIMS=<n>` 指定维度（默认 `768`），`./scripts/render-init.sh <n>` 可输出不含 `psql` 元命令的纯 SQL。标准 `pgvector` HNSW 索引最高支持 `2000` 维。

## 客户端接入

### HTTP 模式（多 Agent 推荐）

每个 Agent 必须在 `HUB_AGENT_TOKENS="agent-a:tokenA-min-16-chars,agent-b:tokenB-min-16-chars"` 中配置唯一 Token（长度至少 16 位）。请求 `/mcp/<agentId>` 时，Token 映射的身份必须与路径 `<agentId>` 一致，否则返回 HTTP `403`。

**Claude Code（`.mcp.json`）：**

```json
{
  "mcpServers": {
    "amber": {
      "type": "http",
      "url": "http://127.0.0.1:11440/mcp/agent-a",
      "headers": {
        "Authorization": "Bearer <token-a>"
      }
    }
  }
}
```

**Cursor（`.cursor/mcp.json`）：**

```json
{
  "mcpServers": {
    "amber": {
      "url": "http://127.0.0.1:11440/mcp/agent-b",
      "headers": {
        "Authorization": "Bearer <token-b>"
      }
    }
  }
}
```

**通用 Streamable HTTP MCP 客户端：**

- 地址：`POST http://127.0.0.1:11440/mcp/<agentId>`
- 请求头：`Content-Type: application/json`、`Authorization: Bearer <token>`
- `GET /mcp/<agentId>` 返回 `405`（无状态模式）；`DELETE /mcp/<agentId>` 返回 `200`；通知帧返回 `202`。

### stdio 模式（单客户端独立进程）

```json
{
  "mcpServers": {
    "amber": {
      "command": "node",
      "args": ["/path/to/amber/hub-server.mjs"],
      "env": {
        "AGENT_ID": "agent-a",
        "DATABASE_URL": "postgres://memory_hub_app:<password>@127.0.0.1:5432/amber",
        "EMBED_URL": "http://127.0.0.1:11434/v1/embeddings",
        "EMBED_MODEL": "nomic-embed-text",
        "EMBED_DIMS": "768"
      }
    }
  }
}
```

请确保 `agents` 表中已存在对应 `AGENT_ID` 且 `enabled = true`。

## 回答前自动唤起钩子（Integrations）

参见 [`integrations/README.zh-CN.md`](integrations/README.zh-CN.md)（英文版见 [`integrations/README.md`](integrations/README.md)）：支持 Claude Code 与 Antigravity，在每次提问后、模型生成回答前自动检索高相关历史并按预算注入上下文（服务不可达时静默放行，绝不卡死对话）。

## 11 个 MCP 工具列表

| 工具 | 说明 |
| --- | --- |
| `mem_search` | 基于 `pgvector` + `pg_trgm` + RRF 的混合检索。支持 `query`、`scope`、`tags`、`agent_id`、`top_k`（默认 `5`，上限 `20`，兼容别名 `limit`）、`min_score`（默认 `0.45`）与 `format`（默认 `"text"` 且正文每行加 `  > ` 转义防伪造注入；`"json"` 返回结构化数组）。文本行格式为 `[scope] #id (score 0.xxx)`。 |
| `mem_get` | 按 `id` 读取单条记忆及 `status`、`supersedes`、`superseded_by` 链路。 |
| `mem_write` | 写入新记忆，含 SHA-256 幂等去重、标签小写归一化、每日配额加锁限流与自动向量化。 |
| `mem_update` | 修订当前 Agent 自己写入的记忆：事务加锁将旧行标为 `superseded`，并插入关联新版本。 |
| `mem_archive` | 软归档当前 Agent 自己写入的记忆（`status='archived'`），数据保留可查。 |
| `mem_history` | 沿 `supersedes_id` 从新到旧回溯完整版本链。 |
| `skills_search` | 检索跨端共享的 `skills_registry` 技能台账。 |
| `skills_register` | 登记或更新 `skills_registry` 条目。 |
| `mcp_register` | 登记或更新 `mcp_registry` 服务台账。 |
| `mcp_list` | 列出 `mcp_registry` 全部条目。 |
| `hub_stats` | 返回各 scope/status/agent 统计、24h 配额水位、库大小与最近审计记录。 |

`mem_verify` 已从 MCP 工具表彻底移除。核验与跨 Agent 归档仅通过管理员 CLI 执行：

```bash
ADMIN_DATABASE_URL="postgres://memory_hub_admin:<password>@127.0.0.1:5432/amber" \
  node tools/verify_cli.mjs 12 15 --evidence "已在部署日志核实"

ADMIN_DATABASE_URL="postgres://memory_hub_admin:<password>@127.0.0.1:5432/amber" \
  node tools/archive_cli.mjs 12 --reason "旧配置已被替代"
```

## 配置项

| 环境变量 | 默认值 | 必填 | 说明 |
| --- | --- | --- | --- |
| `DATABASE_URL` | — | 是 | 最小权限角色 `memory_hub_app` 的 PostgreSQL 连接串。 |
| `ADMIN_DATABASE_URL` | — | 仅 CLI | 仅用于 `tools/verify_cli.mjs` 与 `tools/archive_cli.mjs`。 |
| `HUB_AGENT_TOKENS` | — | `--http` | 逗号分隔的 `agentId:token` 列表，每个 Agent Token 必须唯一且至少 `16` 位。 |
| `AGENT_ID` | — | `stdio` | stdio 模式绑定的写入身份（须在 `agents` 表注册并启用）。 |
| `EMBED_URL` | — | 推荐 | OpenAI 兼容 `/v1/embeddings` 地址（支持 `http://` 与 `https://`）。未设置或不可达时检索降级为关键词模式，写入存 `embedding = NULL`。 |
| `EMBED_API_KEY` | — | 否 | 请求 `EMBED_URL` 时附带 `Authorization: Bearer <key>`。 |
| `EMBED_MODEL` | — | 否 | 随请求体发送的 `model` 字段。 |
| `EMBED_DIMS` | `768` | 否 | 期望向量维度。维度不匹配会在启动与运行时直接报错退出，须与 `db/init.sql` 一致。 |
| `EMBED_TIMEOUT_MS` | `15000` | 否 | 向量化请求总墙钟超时毫秒数（`AbortController`，最低 `1000`）。 |
| `HUB_HTTP_BIND` | `127.0.0.1` | 否 | HTTP 监听地址（`docker-compose.yml` 仅在容器网络内设为 `0.0.0.0`，宿主机端口仍绑 `127.0.0.1`）。 |
| `HUB_HTTP_PORT` | `11440` | 否 | HTTP 监听端口。 |
| `HUB_HTTP_MAX_UPTIME_H` | `24` | 否 | 运行多少小时后平滑排水退出，`0` 表示禁用自动退出（上限 `500`）。 |
| `HUB_HEALTH_EMBED_TTL_S` | `60` | 否 | `GET /health` 探测 embedding 的缓存秒数（默认 `60`，`0` 表示不在 `/health` 中探测 embed）。 |
| `HUB_CORS_ORIGINS` | _（空）_ | 否 | 允许的浏览器跨域 `Origin` 精确白名单（逗号分隔）；为空时不发 CORS 头且拒绝带 `Origin` 的请求。 |
| `HUB_ALLOWED_HOSTS` | _（空）_ | 否 | 带 `Origin` 请求时额外允许的 `Host` 值（回环与非通配 `HUB_HTTP_BIND` 默认允许）。 |
| `HUB_DAILY_QUOTA` | `200` | 否 | 单个 Agent 滚动 24 小时内最多允许的 `mem_write` + `mem_update` 写入次数（事务内加锁校验）。 |
| `HUB_READONLY` | `0` | 否 | 设为 `1` 时拒绝全部写操作并记录审计。 |

### Embedding 不可用时的降级策略

- **维度不匹配**（例如配置 `EMBED_DIMS=768` 但接口返回 `512` 维）：判定为配置错误，启动阶段直接退出、运行时显式报错，防止写入错误维度数据。
- **服务不可达或未配置 `EMBED_URL`**：`GET /health` 返回 HTTP `503`（`ok: false, embed: false`）；`mem_write` 与 `mem_update` 仍可落库（`embedding = NULL` 并返回降级提示）；`mem_search` 自动降级为基于 `pg_trgm` 的关键词检索（`match=kw-only(...)`）。

## 安全与威胁模型

- PostgreSQL 列级权限 ＋ 行级隔离（RLS）共同约束 `memory_hub_app`：Agent 无法自签 `verified=true`、修改 `content`、伪造 `agent_id`、改动他人行状态、删除 `memories` 行或篡改 `audit_log`。
- 该机制**不防**数据库所有者、PostgreSQL 超级用户、宿主机 root 或持有 `ADMIN_DATABASE_URL` 的操作者。请将管理员凭据严格隔离在 Agent 运行环境之外。
- HTTP 模式监听明文 HTTP；如需离开回环地址暴露到局域网或公网，请在前面放置 TLS 反向代理或私有网络。

完整说明与漏洞报告方式见 [`SECURITY.md`](SECURITY.md)。

## 本地测试

```bash
npm install
createdb memhub_oss_test
TEST_DATABASE_URL="postgres://$(id -un)@127.0.0.1:5432/memhub_oss_test" npm test
python3 -m unittest discover -s integrations/tests -v
```

测试覆盖 **62 项核心安全与功能用例 + 11 项钩子防伪造用例**：stdio/HTTP 鉴权（`401`/`403`）、PG 列级越权拒绝（`42501`）、RLS 跨 Agent 写阻断、版本链、管理员 CLI、`/health` TTL 缓存（`200`/`503`）、CORS/Host 防 DNS Rebinding 以及 embedding 故障降级。

## 与常见记忆方案的对比

| 维度 | 本地 `MEMORY.md` 纯文本 | 云端托管记忆 SaaS | **`Amber · 琥珀`（自托管 PostgreSQL MCP）** |
|---|---|---|---|
| **多端共享** | 需手动同步、易写冲突 | 依赖外网与账号 | **单 HTTP 实例供 Claude Code / Cursor / OpenCode / Antigravity 实时共享** |
| **防 AI 自签已核验** | 无 | 应用层弱约束 | **PostgreSQL 列级权限 + RLS 硬锁 `verified`，MCP 工具层无权修改** |
| **回答前自动唤起** | 需人工提醒 | 视客户端支持 | **内置 `recall_hook.py` 预检索钩子，回答前自动注入高相关记忆** |
| **版本回溯** | 覆盖即丢失 | 依平台而定 | **只追加版本链（`superseded` + `supersedes_id`），永不物理删行** |
| **中英检索与离线降级** | 仅全文 grep | 依赖云端 API | **`pgvector` + `pg_trgm` RRF 混合检索；Embedding 断线自动降级关键词检索** |
| **数据主权** | 本地文件 | 数据出境/上云 | **100% 本地 PostgreSQL，零云端锁定** |

## 常见问题（FAQ）

**如何让 Claude Code、Cursor、OpenCode 和 Antigravity 共用同一套本地记忆？**  
用 `--http` 模式启动一个 `Amber` 实例，为每个端分配独立的 `/mcp/<agent-id>` 路径与 Bearer Token，所有端读写同一份 PostgreSQL 记忆库并自动保留写入者归属。

**如何防止 AI 把幻觉当成事实存进记忆库？**  
应用连接角色 `memory_hub_app` 在 PostgreSQL 列级权限里被明确禁止写入或修改 `verified` 字段，且 MCP 接口不暴露 `mem_verify`。所有 AI 写入默认 `verified=false`，只有操作者通过独立管理员 CLI（`tools/verify_cli.mjs`）才能盖章核验。

**本地 Ollama 或 Embedding 接口挂了，记忆库还能用吗？**  
可以。写入会自动以 `embedding = NULL` 落库，`mem_search` 自动降级为内置中英切词的 `pg_trgm` 关键词检索（返回 `kw-only` 提示），不中断核心读写。

**怎么让 Agent 在回答前自动查记忆，省去每次手动提醒？**  
启用仓库自带的 [`integrations/recall_hook.py`](integrations/README.zh-CN.md) 预检索钩子，会在每次提问前自动拉取高相关历史记录注入上下文。

## 路线图

- 声明式 `sources.yaml` 文件同步器（将本地文档与日志定时同步入库）。
- 独立本地 embedding worker（支持 Apple Silicon 空闲释放显存）。
- 全量导出与回灌工具（数据零锁定迁移）。
- 上架 Official MCP Registry。

## 赛博大表哥（supereric918）开源系列

| 仓库 | 中文名与定位 | 协议 |
|---|---|---|
| **[`amber`](https://github.com/supereric918/amber/blob/main/README.zh-CN.md)** | **琥珀** · 多 Agent 共享记忆与资产中枢（PostgreSQL 17 + pgvector），数据库层防篡改 *（当前项目）* | `AGPL-3.0 + Commercial` |
| [`nomos`](https://github.com/supereric918/nomos/blob/main/README.zh-CN.md) | **约法** · 给 Agent 的 ~9 KB 运行协议：8 条红线、CTO 叫停门与自动建档 | `MIT` |
| [`mcp-http-gateway`](https://github.com/supereric918/mcp-http-gateway/blob/main/README.zh-CN.md) | **MCP 中枢** · 零依赖 `stdio` → HTTP 共享网关，按需唤醒、闲时 0 MB 休眠 | `MIT` |
| [`html-deck-to-pdf`](https://github.com/supereric918/html-deck-to-pdf/blob/main/README.zh-CN.md) | **一稿过** · AI 写 HTML 演示稿导出 16:9 满版离线 PDF + 版式体检 + 字体裁剪 | `MIT` |
| [`visual-qa`](https://github.com/supereric918/visual-qa/blob/main/README.zh-CN.md) | **眼见为实** · ~2.5 秒出 4 视口拼图 + 9 项 DOM/光学验收，防 AI 盲交 | `MIT` |

如果 `amber` 帮你的多 Agent 记住了上下文、拦住了自造幻觉，欢迎点颗 **Star** 收藏，**[关注赛博大表哥（@supereric918）](https://github.com/supereric918)** 蹲后续开源（全网同名：赛博大表哥）。

## 许可与商业授权

本仓库按 [`AGPL-3.0-or-later`](LICENSE) 开源；如需闭源集成、再分发、托管 SaaS 免开源修改或企业支持，请查看 [`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md) 或联系 `supereric918@gmail.com`。

<div align="center">

作者：**赛博大表哥 · SuperEric**（[supereric918](https://github.com/supereric918) · `supereric918@gmail.com`）

</div>
