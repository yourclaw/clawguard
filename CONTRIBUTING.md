# Contributing to ClawGuard

Thank you for your interest in contributing to ClawGuard! This project secures
the AI agent skill ecosystem and we welcome contributions of all kinds —
especially new detection rules.

---

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Where to Contribute](#where-to-contribute)
- [Development Setup](#development-setup)
- [How to Contribute](#how-to-contribute)
  - [Writing Detection Rules](#writing-detection-rules)
  - [Adding Scanner Adapters](#adding-scanner-adapters)
  - [Working on the CLI](#working-on-the-cli)
  - [Working on the Web App](#working-on-the-web-app)
- [Pull Request Process](#pull-request-process)
- [Coding Standards](#coding-standards)
- [Testing](#testing)

---

## Code of Conduct

Be kind, be respectful. We follow the
[Contributor Covenant](https://www.contributor-covenant.org/version/2/1/code_of_conduct/).

---

## Where to Contribute

ClawGuard is split across multiple repos. Here's where different types of
contributions go:

| I want to... | Repo |
| ------------ | ---- |
| Add detection rules (YAML patterns, semgrep rules) | [clawguard-rules](https://github.com/yourclaw/clawguard-rules) |
| Add or improve scanner adapters | [clawguard-scanner](https://github.com/yourclaw/clawguard-scanner) |
| Improve the CLI | [clawguard-cli](https://github.com/yourclaw/clawguard-cli) |
| Work on the web UI, API, or dashboard | [clawguard-web](https://github.com/yourclaw/clawguard-web) |
| Report a malicious skill or author | [clawguard-web](https://github.com/yourclaw/clawguard-web) — edit `banlist.yaml` |
| Add a skill to the default registry | [clawguard-web](https://github.com/yourclaw/clawguard-web) — edit `registry.yaml` |
| Improve docs or orchestration | [clawguard](https://github.com/yourclaw/clawguard) (this repo) |

**Highest-impact contributions:** New detection rules in `clawguard-rules` are
the single most impactful thing you can contribute. Each new pattern protects
every ClawGuard user immediately.

---

## Development Setup

### Prerequisites

| Tool | Minimum Version | Required? |
| ---- | --------------- | --------- |
| Node.js | 20+ | Yes |
| npm | 10+ | Yes |
| Git | 2.30+ | Yes |
| gitleaks | latest | Optional |
| semgrep | latest | Optional |

### First-time setup

```bash
# Clone the orchestration repo — it handles everything else
git clone https://github.com/yourclaw/clawguard.git && cd clawguard
make bootstrap
```

`make bootstrap` clones all sibling repos, installs dependencies, and builds
everything. You don't need to clone each repo manually.

### Day-to-day workflow

```bash
make dev        # start the web UI on localhost:3000
make test       # run all tests
make scan       # quick demo scan against test fixtures
make status     # check which repos have deps & builds
make doctor     # check which optional tools are available
```

---

## Project Structure

```
yourclaw/
├── clawguard/              Orchestration repo (Makefile, docs)
├── clawguard-rules/        Detection patterns (YAML + semgrep)
│   ├── src/*.yaml          Pattern definition files
│   ├── src/index.ts        Pattern loader & matcher
│   ├── semgrep/            Custom semgrep rules
│   └── test-fixtures/      Malicious & benign test skills
├── clawguard-scanner/      Scanner orchestrator
│   ├── src/scanners/       Individual scanner adapters
│   ├── src/reporters/      Output formatters (JSON, SARIF, Markdown)
│   └── src/orchestrator.ts Main scan pipeline
├── clawguard-cli/          CLI wrapper
│   ├── src/commands/       scan, check, doctor commands
│   └── bin/clawguard.js    Entry point
└── clawguard-web/          Next.js web application
    ├── src/app/api/        REST API routes
    ├── src/app/            Pages (skills, dashboard, scan)
    ├── src/components/     Shared UI components
    └── src/lib/            Database schema & utilities
```

### Dependency chain

```
clawguard-rules  →  clawguard-scanner  →  clawguard-cli
                          ↓
                    clawguard-web
```

Local development uses `file:../clawguard-rules` references in `package.json`
so changes propagate instantly without publishing.

---

## How to Contribute

### Writing Detection Rules

Detection rules live in `clawguard-rules/src/*.yaml`. Each rule has:

```yaml
- id: "PI-100"           # unique ID with category prefix
  pattern: "(?i)ignore previous instructions"
  severity: "critical"   # critical | high | medium | low
  message: "Prompt injection: instruction override attempt"
  category: "instructionOverride"  # sub-category within the file
```

**Steps to add a new rule:**

1. Choose the right YAML file (`prompt-injection.yaml`, `secrets.yaml`,
   `malware.yaml`, or `permissions.yaml`).
2. Add your rule with the next available ID in that file's sequence.
3. Use `(?i)` prefix if the pattern should be case-insensitive.
4. Add a test fixture in `test-fixtures/malicious/` that triggers the rule.
5. Run `cd ../clawguard-rules && npm run test:run` to verify.
6. Run `cd ../clawguard && make scan` to test end-to-end.

**Things to watch out for:**

- Avoid overly broad patterns that generate false positives on benign skills.
- Test against the `test-fixtures/benign/` directory to confirm no regressions.
- JavaScript's `RegExp` does not support `(?i)` inline — the loader handles
  this automatically, so you can use it freely in YAML.

**Ideas for new rules:**

- New prompt injection techniques (jailbreaks, multi-turn attacks)
- MCP-specific permission escalation patterns
- Supply chain attack vectors (dependency confusion, typosquatting references)
- Obfuscated payload delivery methods

### Adding Scanner Adapters

Scanner adapters live in `clawguard-scanner/src/scanners/`. Each adapter:

1. Implements the common scanner interface (returns `Finding[]`).
2. Gracefully skips if the external tool is not installed.
3. Normalises output into ClawGuard's `Finding` format.

```typescript
// src/scanners/my-adapter.ts
import type { Finding } from "../types";

export async function runMyScanner(skillPath: string): Promise<Finding[]> {
  // 1. Check if tool is available
  // 2. Run the tool
  // 3. Parse output into Finding[]
  // 4. Return findings
}
```

Register your adapter in `src/orchestrator.ts` inside the `scannerTasks` array.

### Working on the CLI

The CLI uses [Commander.js](https://github.com/tj/commander.js/) for argument
parsing and [Chalk](https://github.com/chalk/chalk) for coloured output.

- Commands live in `src/commands/`.
- Formatters live in `src/formatters/`.
- The entry point is `bin/clawguard.js` → `src/cli.ts`.

### Working on the Web App

The web app is a Next.js 16 application with:

- **App Router** for pages and API routes
- **Tailwind CSS** for styling (dark theme)
- **Drizzle ORM** + Neon Serverless for database (production)
- Mock data for local development (no database required)

```bash
make dev                    # start on http://localhost:3000
# or
cd ../clawguard-web && npm run dev
```

See the [clawguard-web README](https://github.com/yourclaw/clawguard-web#readme)
for detailed documentation on the web app architecture, database, auth, and
API endpoints.

---

## Pull Request Process

1. **Fork** the repo you want to contribute to.
2. **Create a branch** from `main`:
   ```bash
   git checkout -b feat/my-feature
   ```
3. **Make your changes** and ensure tests pass:
   ```bash
   make test
   make lint
   ```
4. **Commit** with a descriptive message:
   ```
   feat(rules): add SQL injection detection patterns
   fix(scanner): handle missing gitleaks binary gracefully
   docs(cli): update scan command help text
   ```
5. **Push** and open a Pull Request against `main`.
6. Fill in the PR template describing what changed and why.

### Commit message format

We use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <description>

[optional body]
```

Types: `feat`, `fix`, `docs`, `test`, `refactor`, `chore`, `ci`

Scopes: `rules`, `scanner`, `cli`, `web`, `docs`

---

## Coding Standards

- **TypeScript** everywhere — strict mode, no `any` unless unavoidable.
- **Biome** for linting and formatting (rules, scanner, cli).
- **ESLint** + Next.js config for the web app.
- **Vitest** for unit and integration tests.
- Prefer named exports over default exports.
- Use `async/await` over raw promises.

Run the linter:

```bash
make lint
```

---

## Testing

### Running tests

```bash
make test              # all repos
make test-rules        # just rules
make test-scanner      # just scanner
```

### Writing tests

- Tests live next to the source (`*.test.ts`) or in a `test/` directory.
- Every detection rule should have a corresponding test case.
- Use the existing test fixtures in `clawguard-rules/test-fixtures/`.
- Test both positive (malicious) and negative (benign) cases.

### End-to-end testing

```bash
make scan              # scans the built-in test fixtures
make scan-all-fixtures # scans ALL fixtures with CI-style output
```

---

## Questions?

Open an issue in the relevant repo or start a discussion in
[yourclaw/clawguard](https://github.com/yourclaw/clawguard/discussions).
