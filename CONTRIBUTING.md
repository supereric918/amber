# Contributing to Amber

Contributions, bug reports, and documentation improvements are welcome.

## Local Setup & Testing

Requirements: Node.js 20+, PostgreSQL with `pgvector` and `pg_trgm`, and `psql` on `PATH`.

```bash
npm install
createdb memhub_oss_test
TEST_DATABASE_URL="postgres://$(id -un)@127.0.0.1:5432/memhub_oss_test" npm test
```

The test suite starts an ephemeral mock embedding server automatically and requires no API keys or model weights.

## Pull Request Checklist

- Keep changes minimal and focused; do not add unnecessary runtime dependencies.
- Preserve PostgreSQL column-level least privilege (`memory_hub_app` must never gain write access to `memories.verified`, `memories.content`, or `audit_log` updates/deletes).
- Keep all code, comments, logs, and error messages in English, with zero private paths, tokens, or personal data.
- Keep `README.md` and `README.zh-CN.md` aligned when behavior, tools, or configuration options change.
- Verify `npm test` exits with code `0`.

## Contributor License Agreement (CLA)

Because `Amber` is dual-licensed under `AGPL-3.0-or-later` and a commercial license ([`COMMERCIAL-LICENSE.md`](COMMERCIAL-LICENSE.md)), submitting a pull request, patch, or other contribution constitutes your agreement to the following terms:

1. **Dual-License Grant.** You license your contribution under `AGPL-3.0-or-later` and grant **SuperEric** (the project maintainer and copyright holder) a perpetual, worldwide, non-exclusive, royalty-free, irrevocable license to reproduce, modify, distribute, publicly perform, publicly display, and **sublicense** your contribution under `AGPL-3.0-or-later` or alternative commercial license terms.
2. **Patent Grant.** To the extent your contribution practices patent claims you own or control, you grant a perpetual, worldwide, non-exclusive, royalty-free, irrevocable patent license covering those claims for use of the contribution with `Amber`.
3. **Origin & Authority.** You represent that your contribution is your original work (or that you have sufficient rights and employer authorization to submit it under these terms) and contains no secrets, credentials, or third-party proprietary code.

You retain copyright ownership of your own contributions. If you are contributing on behalf of an employer and need a written corporate agreement, email `supereric918@gmail.com`.
