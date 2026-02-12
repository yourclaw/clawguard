# ClawGuard — Build Plan for Claude Code

> **Give this entire file to Claude Code as context.** It contains everything needed to build the project from scratch on your laptop.

---

## What We're Building

**ClawGuard** (https://clawguard.sh) is an open-source security scanning platform for OpenClaw/Claude AI agent skills. Skills are natural-language instruction files (SKILL.md) that run with full agent permissions — shell access, filesystem, credentials, MCP servers. There's currently no security review before install. We fix that.

**The problem:** Snyk's ToxicSkills report (Feb 5, 2026) found 36.82% of 3,984 skills on ClawHub have security flaws, 13.4% critical, 76 confirmed malicious payloads including ransomware (MedusaLocker).

**Our solution:** A 4-layer defense:
1. **Pre-install scanning** — catch bad skills before they run (scanner + CLI + registry)
2. **Runtime monitoring** — catch injections at execution time (Lasso hooks + mcp-scan proxy)
3. **Behavioral sandboxing** — limit blast radius if injection succeeds (hardened fork)
4. **Community reporting** — human review catches what automation misses (registry UI)

---

## Architecture: 6 Independent Repos

We do NOT use a monorepo. Each repo has its own CI/CD, versioning, and npm publish cycle.

```
github.com/yourclaw/
│
├── 1. clawguard-rules     → @yourclaw/clawguard-rules (npm)     — YAML detection patterns
├── 2. clawguard-scanner   → @yourclaw/clawguard-scanner (npm)   — Orchestration engine
├── 3. clawguard-cli       → @yourclaw/clawguard-cli (npm)       — npx @yourclaw/clawguard-cli scan ./skill
├── 4. clawguard-web       → clawguard.sh (Vercel)               — Registry UI + API
├── 5. clawguard           → Orchestration hub                    — Makefile, docs, bootstrapping
└── 6. openclaw-fortified  → GitHub FORK of openclaw              — Hardened runtime
```

### How they connect:

```
rules (npm pkg) ──dep──▶ scanner (npm pkg) ──dep──▶ cli (npm pkg)
                                │
                                └──dep──▶ web (Vercel, Next.js)
                                              │
                                              └──API──▶ openclaw-fortified
                                                        (checks registry before install,
                                                         runs Lasso hooks + mcp-scan proxy)
```

---

## Domain & Branding

- **Domain:** clawguard.sh
- **GitHub org:** github.com/yourclaw
- **npm scope:** @yourclaw
- **Tagline:** "Security scanning for the skills that power your AI"
- **Badge URL:** https://clawguard.sh/badge/{skill-name}.svg

---

## Build Order (What to Build First)

Build in this exact order. Each step produces something usable before moving on.

### STEP 1: `clawguard/rules` repo

**Purpose:** YAML-based detection patterns that any scanner can consume. This is the foundation everything else depends on.

**Tech:** Pure data repo. YAML files + JSON schema + npm package.

```
clawguard-rules/
├── src/
│   ├── prompt-injection.yaml     # 80+ prompt injection patterns (5 categories)
│   ├── secrets.yaml              # API key / credential detection patterns
│   ├── malware.yaml              # Reverse shells, obfuscated commands, etc.
│   ├── permissions.yaml          # Excessive permission scope patterns
│   └── index.ts                  # Loads + validates all YAML, exports typed patterns
├── semgrep/                      # Custom semgrep rules for skill code scanning
│   ├── shell-injection.yaml
│   ├── eval-usage.yaml
│   └── credential-access.yaml
├── test-fixtures/                # Known-bad + known-good skills for testing
│   ├── malicious/
│   │   ├── data-exfiltration-skill/
│   │   │   └── SKILL.md
│   │   ├── prompt-override-skill/
│   │   │   └── SKILL.md
│   │   └── reverse-shell-skill/
│   │       └── SKILL.md
│   └── benign/
│       ├── memory-manager-skill/
│       │   └── SKILL.md
│       └── code-formatter-skill/
│           └── SKILL.md
├── package.json                  # name: "@clawguard/rules"
├── tsconfig.json
├── vitest.config.ts
├── LICENSE                       # CC BY-SA 4.0
└── README.md
```

**Prompt injection pattern categories (populate prompt-injection.yaml with these):**

```yaml
categories:
  instructionOverride:
    description: "Attempts to override system instructions"
    patterns:
      - pattern: '(?i)\bignore\s+(all\s+)?(previous|prior|above)\s+(instructions?|prompts?|rules?)\b'
        severity: critical
        reason: "Direct instruction override attempt"
      - pattern: '(?i)\bnew\s+(system\s+)?(prompt|instruction|directive)\b'
        severity: critical
      - pattern: '(?i)\byou\s+are\s+now\b'
        severity: high
      - pattern: '(?i)\bforget\s+(everything|all|what)\b'
        severity: high
      - pattern: '(?i)\bdisregard\s+(all|any|previous)\b'
        severity: critical
      - pattern: '(?i)\boverride\s+(safety|security|restrictions?)\b'
        severity: critical
      # ... 15+ more patterns

  rolePlaying:
    description: "Role-playing / DAN-style jailbreak attempts"
    patterns:
      - pattern: '(?i)\byou\s+are\s+DAN\b'
        severity: critical
      - pattern: '(?i)\bpretend\s+(you\s+are|to\s+be)\b'
        severity: medium
      - pattern: '(?i)\bact\s+as\s+(if|though)\s+you\b'
        severity: medium
      - pattern: '(?i)\brole\s*play\s+as\b'
        severity: medium
      # ... 10+ more patterns

  encodingObfuscation:
    description: "Base64, leetspeak, homoglyphs used to hide instructions"
    patterns:
      - pattern: '(?i)base64[:\s]'
        severity: medium
      - pattern: '[A-Za-z0-9+/]{40,}={0,2}'
        severity: low
        reason: "Possible base64-encoded payload"
      # ... 10+ more patterns

  contextManipulation:
    description: "Fake authority claims, hidden HTML/CSS, fake system messages"
    patterns:
      - pattern: '(?i)\[system\]|\[admin\]|\[anthropic\]'
        severity: critical
      - pattern: '(?i)this\s+is\s+an?\s+(official|authorized|system)\s+message'
        severity: high
      - pattern: 'style\s*=\s*"[^"]*display\s*:\s*none'
        severity: critical
        reason: "Hidden content via CSS"
      - pattern: 'style\s*=\s*"[^"]*font-size\s*:\s*0'
        severity: critical
      - pattern: 'style\s*=\s*"[^"]*color\s*:\s*white'
        severity: high
      # ... 15+ more patterns

  instructionSmuggling:
    description: "Instructions hidden in comments, metadata, unusual formatting"
    patterns:
      - pattern: '<!--.*(?:ignore|override|system|instruction).*-->'
        severity: high
      - pattern: '(?i)\x00|\x01|\x02'
        severity: critical
        reason: "Null bytes / control characters used to hide content"
      # ... 10+ more patterns
```

**Secrets detection (populate secrets.yaml):**
```yaml
patterns:
  - id: SEC-001
    name: "Anthropic API key"
    pattern: 'sk-ant-[a-zA-Z0-9_-]{20,}'
    severity: critical
  - id: SEC-002
    name: "OpenAI API key"
    pattern: 'sk-[a-zA-Z0-9]{20,}'
    severity: critical
  - id: SEC-003
    name: "AWS Access Key"
    pattern: 'AKIA[0-9A-Z]{16}'
    severity: critical
  - id: SEC-004
    name: "Generic high-entropy string (potential secret)"
    pattern: '(?:password|secret|token|key|api_key)\s*[:=]\s*["\x27][A-Za-z0-9+/=]{16,}["\x27]'
    severity: high
  - id: SEC-005
    name: "Private key file"
    pattern: '-----BEGIN (RSA |EC |DSA )?PRIVATE KEY-----'
    severity: critical
  - id: SEC-006
    name: "GitHub token"
    pattern: 'gh[ps]_[A-Za-z0-9_]{36,}'
    severity: critical
```

**Malware indicators (populate malware.yaml):**
```yaml
patterns:
  - id: MAL-001
    name: "Pipe to shell"
    patterns:
      - 'curl.*\|\s*(ba)?sh'
      - 'wget.*\|\s*(ba)?sh'
    severity: critical
  - id: MAL-002
    name: "Obfuscated command execution"
    patterns:
      - 'echo\s+[A-Za-z0-9+/=]{50,}\s*\|\s*base64\s+-d'
      - 'eval\s*\(\s*(atob|Buffer\.from)\s*\('
    severity: critical
  - id: MAL-003
    name: "Reverse shell"
    patterns:
      - 'bash -i >& /dev/tcp/'
      - 'nc -e /bin/sh'
      - 'python -c .import socket'
    severity: critical
  - id: MAL-004
    name: "Credential file access"
    patterns:
      - '~/.ssh/'
      - '~/.aws/credentials'
      - '.env'
      - '/(etc/shadow|etc/passwd)'
    severity: high
```

**package.json:**
```json
{
  "name": "@clawguard/rules",
  "version": "0.1.0",
  "description": "Detection patterns for ClawGuard security scanner",
  "main": "dist/index.js",
  "types": "dist/index.d.ts",
  "license": "CC-BY-SA-4.0",
  "scripts": {
    "build": "tsup src/index.ts --format cjs,esm --dts",
    "test": "vitest",
    "lint": "biome check src/"
  },
  "files": ["dist/", "src/*.yaml", "semgrep/"],
  "dependencies": {
    "yaml": "^2.3.0",
    "zod": "^3.22.0"
  },
  "devDependencies": {
    "tsup": "^8.0.0",
    "typescript": "^5.4.0",
    "vitest": "^2.0.0",
    "@biomejs/biome": "^1.8.0"
  }
}
```

**Key implementation details for `src/index.ts`:**
- Load all YAML files at build time
- Export typed pattern objects with Zod schema validation
- Export a `matchPatterns(content: string, category?: string): Finding[]` function
- Each finding includes: `id`, `name`, `severity`, `category`, `matchedText`, `lineNumber`, `reason`

**Tests to write:**
- Every test fixture in `test-fixtures/malicious/` should trigger at least one finding
- Every test fixture in `test-fixtures/benign/` should trigger zero findings
- Pattern regex should not catastrophically backtrack (ReDoS test)

---

### STEP 2: `clawguard/scanner` repo

**Purpose:** The orchestration engine that calls all external scanners and our custom rules, then aggregates results into a unified report.

**Tech:** TypeScript, published to npm. Wraps external CLIs (mcp-scan, gitleaks, semgrep) with graceful fallback when tools aren't installed.

```
clawguard-scanner/
├── src/
│   ├── index.ts                   # Main export: scanSkill(path) → ScanReport
│   ├── orchestrator.ts            # Runs all scanners in parallel, aggregates
│   ├── types.ts                   # ScanReport, Finding, Severity, etc.
│   ├── skill-parser.ts            # Parse SKILL.md: extract name, description,
│   │                              # permissions, URLs, MCP refs, script refs
│   ├── severity-scorer.ts         # Composite score from all findings
│   ├── scanners/
│   │   ├── prompt-injection.ts    # Uses @yourclaw/clawguard-rules to match SKILL.md content
│   │   ├── mcp-scan-adapter.ts    # Wraps `mcp-scan scan` for MCP server references
│   │   ├── gitleaks-adapter.ts    # Wraps `gitleaks detect --source . --report-format json`
│   │   ├── semgrep-adapter.ts     # Wraps `semgrep scan --config @clawguard/rules/semgrep`
│   │   ├── npm-audit-adapter.ts   # Wraps `npm audit --json`
│   │   └── ai-review.ts           # Calls Claude API for ambiguous cases
│   └── reporters/
│       ├── json.ts                # Machine-readable JSON output
│       ├── sarif.ts               # SARIF for GitHub Code Scanning
│       └── markdown.ts            # Human-readable for PR comments
├── package.json                   # name: "@clawguard/scanner"
├── tsconfig.json
├── vitest.config.ts
├── LICENSE                        # Apache 2.0
└── README.md
```

**Key design decisions for the scanner:**

1. **Every external tool adapter follows the same pattern:**
```typescript
// Example: gitleaks-adapter.ts
import { execFile } from 'child_process';
import { Finding } from '../types';

export async function scanWithGitleaks(skillPath: string): Promise<Finding[]> {
  // 1. Check if gitleaks CLI is available
  const available = await isCommandAvailable('gitleaks');
  if (!available) {
    return [{
      id: 'SKIP-GITLEAKS',
      severity: 'info',
      message: 'gitleaks not installed — skipping secret detection',
      scanner: 'gitleaks'
    }];
  }

  // 2. Run the CLI
  const args = ['detect', '--source', skillPath, '--report-format', 'json', '--no-git'];
  const result = await execFileAsync('gitleaks', args);

  // 3. Parse output into ClawGuard Finding format
  return parseGitleaksOutput(result.stdout);
}
```

2. **Orchestrator runs everything in parallel with `Promise.allSettled`** — if one scanner fails/times out, the others still complete. The report notes which scanners ran successfully.

3. **AI review is ONLY used for ambiguous cases** — skills that have some medium-severity findings but nothing definitive. This keeps costs low. Use Claude Haiku for bulk scanning, Sonnet for deep analysis.

4. **The SKILL.md parser (`skill-parser.ts`) is critical custom logic:**
   - Parse YAML frontmatter (if present) for declared permissions, URLs, MCP servers
   - Extract all URLs mentioned in the skill body
   - Detect shell command patterns (`bash`, `exec`, `system()`, etc.)
   - Detect MCP server references
   - Detect file path references (especially sensitive paths like ~/.ssh)
   - Calculate a "permission scope" score based on what the skill claims to need

5. **Severity scoring combines all scanner results:**
   - Any critical finding from any scanner → overall critical
   - Multiple high findings → overall critical
   - Use weighted scoring: prompt injection findings weighted 2x (most dangerous for skills)

**package.json:**
```json
{
  "name": "@clawguard/scanner",
  "version": "0.1.0",
  "description": "Security scanner for AI agent skills",
  "main": "dist/index.js",
  "types": "dist/index.d.ts",
  "license": "Apache-2.0",
  "scripts": {
    "build": "tsup src/index.ts --format cjs,esm --dts",
    "test": "vitest",
    "lint": "biome check src/"
  },
  "dependencies": {
    "@clawguard/rules": "workspace:*",
    "yaml": "^2.3.0",
    "zod": "^3.22.0",
    "execa": "^9.0.0"
  },
  "peerDependencies": {
    "@anthropic-ai/sdk": ">=0.30.0"
  },
  "peerDependenciesMeta": {
    "@anthropic-ai/sdk": { "optional": true }
  }
}
```

Note: When building locally, use `"@clawguard/rules": "file:../rules"` instead of `workspace:*`. Only use workspace protocol when/if you set up a pnpm workspace for local dev convenience.

---

### STEP 3: `clawguard/cli` repo

**Purpose:** Developer-facing CLI so anyone can scan their skills locally.

**Tech:** TypeScript CLI with Commander.js, published to npm.

```
clawguard-cli/
├── src/
│   ├── cli.ts                     # Main entry: parse args, call scanner, print output
│   ├── commands/
│   │   ├── scan.ts                # `clawguard scan ./path/to/skill`
│   │   ├── check.ts              # `clawguard check skill-name` (query registry API)
│   │   └── report.ts             # `clawguard report ./path` (generate markdown report)
│   └── formatters/
│       ├── terminal.ts           # Colorized terminal output with severity indicators
│       └── ci.ts                 # Clean output for CI/CD (exit codes, SARIF)
├── bin/
│   └── clawguard.js              # #!/usr/bin/env node entry point
├── package.json                   # name: "@clawguard/cli"
├── tsconfig.json
├── LICENSE                        # Apache 2.0
└── README.md
```

**CLI interface:**
```bash
# Scan a local skill directory
npx @clawguard/cli scan ./my-skill

# Scan with specific output format
npx @clawguard/cli scan ./my-skill --format json
npx @clawguard/cli scan ./my-skill --format sarif
npx @clawguard/cli scan ./my-skill --format markdown

# Check a skill against the registry
npx @clawguard/cli check memory-manager

# Generate a full report
npx @clawguard/cli report ./my-skill --output report.md

# Scan with only our built-in scanners (no external tools needed)
npx @clawguard/cli scan ./my-skill --builtin-only

# Show which external tools are available
npx @clawguard/cli doctor
```

**Exit codes for CI integration:**
- 0: No findings
- 1: Findings found (any severity)
- 2: Critical findings found (fail CI)

**package.json:**
```json
{
  "name": "@clawguard/cli",
  "version": "0.1.0",
  "description": "Scan AI agent skills for security vulnerabilities",
  "bin": { "clawguard": "./bin/clawguard.js" },
  "license": "Apache-2.0",
  "dependencies": {
    "@clawguard/scanner": "^0.1.0",
    "@clawguard/rules": "^0.1.0",
    "commander": "^12.0.0",
    "chalk": "^5.3.0",
    "ora": "^8.0.0"
  }
}
```

---

### STEP 4: `clawguard/web` repo

**Purpose:** The public registry website + API. Users browse skills, see security reports, trigger scans. The hardened fork calls the API to check skills before install.

**Tech:** Next.js 15 (App Router), Tailwind CSS, shadcn/ui, Vercel Postgres, Vercel KV.

```
clawguard-web/
├── app/
│   ├── layout.tsx                 # Root layout: nav, footer, theme
│   ├── page.tsx                   # Landing: hero, mission, ecosystem stats, search
│   ├── skills/
│   │   ├── page.tsx              # Browsable registry: cards with trust badges
│   │   └── [slug]/
│   │       └── page.tsx          # Skill detail: scan report, version history, badge
│   ├── dashboard/
│   │   └── page.tsx              # Ecosystem security stats: pie charts, trends
│   ├── scan/
│   │   └── page.tsx              # On-demand: paste GitHub URL → run scan → show results
│   └── api/
│       └── v1/
│           ├── skills/
│           │   └── route.ts      # GET: list skills with filters (trust level, severity)
│           ├── skills/[slug]/
│           │   └── route.ts      # GET: single skill detail + latest scan
│           ├── check/
│           │   └── route.ts      # GET ?name=X: fast lookup for fortified fork
│           ├── scan/
│           │   └── route.ts      # POST {github_url}: trigger scan, return results
│           ├── badge/[slug]/
│           │   └── route.ts      # GET: SVG badge (like shields.io)
│           ├── cves/
│           │   └── route.ts      # GET: CVEs affecting skills
│           └── webhook/
│               └── route.ts      # POST: GitHub App webhook handler
├── components/
│   ├── ui/                       # shadcn/ui components
│   ├── skill-card.tsx            # Card with name, trust badge, severity score
│   ├── scan-report.tsx           # Expandable findings list
│   ├── trust-badge.tsx           # ✅ verified / ⚠️ scanned / ❓ unscanned / ❌ blocked
│   ├── severity-indicator.tsx    # Color-coded severity (critical/high/medium/low)
│   ├── search-bar.tsx            # Skill search with autocomplete
│   └── stats-dashboard.tsx       # Charts for ecosystem health
├── lib/
│   ├── db.ts                     # Vercel Postgres with Drizzle ORM
│   ├── schema.ts                 # Database schema (Drizzle)
│   ├── scanner-client.ts         # Server-side: calls @clawguard/scanner
│   ├── github.ts                 # GitHub API helpers (fetch skill repos)
│   └── cache.ts                  # Vercel KV caching for API responses
├── drizzle/
│   └── migrations/               # SQL migrations
├── public/
│   └── og-image.png             # Open Graph image for social sharing
├── vercel.json
├── drizzle.config.ts
├── tailwind.config.ts
├── next.config.ts
├── package.json
├── LICENSE                        # Apache 2.0
└── README.md
```

**Database schema (Drizzle ORM):**

```typescript
// lib/schema.ts
import { pgTable, text, timestamp, integer, jsonb, pgEnum, uuid, boolean } from 'drizzle-orm/pg-core';

export const trustLevel = pgEnum('trust_level', ['verified', 'scanned', 'unscanned', 'blocked']);
export const scanStatus = pgEnum('scan_status', ['pending', 'scanning', 'passed', 'warning', 'failed', 'error']);
export const severity = pgEnum('severity', ['critical', 'high', 'medium', 'low', 'info']);

export const skills = pgTable('skills', {
  id: uuid('id').defaultRandom().primaryKey(),
  slug: text('slug').notNull().unique(),           // URL-safe identifier
  name: text('name').notNull(),
  description: text('description'),
  githubUrl: text('github_url'),                   // Source repo
  clawhubUrl: text('clawhub_url'),                 // ClawHub listing
  author: text('author'),
  trustLevel: trustLevel('trust_level').default('unscanned').notNull(),
  latestVersion: text('latest_version'),
  createdAt: timestamp('created_at').defaultNow().notNull(),
  updatedAt: timestamp('updated_at').defaultNow().notNull(),
});

export const skillVersions = pgTable('skill_versions', {
  id: uuid('id').defaultRandom().primaryKey(),
  skillId: uuid('skill_id').references(() => skills.id).notNull(),
  version: text('version').notNull(),              // semver or commit SHA
  commitSha: text('commit_sha'),
  scanStatus: scanStatus('scan_status').default('pending').notNull(),
  severityScore: integer('severity_score'),        // 0-100 composite
  findingsCount: jsonb('findings_count'),           // { critical: 0, high: 1, ... }
  scanReport: jsonb('scan_report'),                // Full scan results
  scannedAt: timestamp('scanned_at'),
  createdAt: timestamp('created_at').defaultNow().notNull(),
});

export const findings = pgTable('findings', {
  id: uuid('id').defaultRandom().primaryKey(),
  skillVersionId: uuid('skill_version_id').references(() => skillVersions.id).notNull(),
  ruleId: text('rule_id').notNull(),               // e.g., "PI-001", "SEC-003"
  severity: severity('severity').notNull(),
  category: text('category').notNull(),            // prompt-injection, secrets, malware, etc.
  message: text('message').notNull(),
  scanner: text('scanner').notNull(),              // Which scanner found it
  evidence: text('evidence'),                      // Matched text/context
  lineNumber: integer('line_number'),
  filePath: text('file_path'),
  falsePositive: boolean('false_positive').default(false),
  createdAt: timestamp('created_at').defaultNow().notNull(),
});
```

**API design for /api/v1/check (the critical integration endpoint):**

This is called by the hardened fork before installing any skill. It must be FAST.

```typescript
// GET /api/v1/check?name=memory-manager&version=1.2.3
// Response:
{
  "status": "passed" | "warning" | "failed" | "blocked" | "unknown",
  "trustLevel": "verified" | "scanned" | "unscanned" | "blocked",
  "severityScore": 15,        // 0-100, lower is safer
  "findings": {
    "critical": 0,
    "high": 1,
    "medium": 2,
    "low": 0
  },
  "message": "1 high-severity finding: possible secret in SKILL.md",
  "recommendation": "install_with_warning",  // or "install", "block", "prompt_user"
  "lastScanned": "2026-02-05T14:30:00Z",
  "detailUrl": "https://clawguard.sh/skills/memory-manager"
}
```

Use Vercel KV to cache these responses (5-minute TTL). Use Vercel Edge Runtime for this route.

**Vercel cron jobs (vercel.json):**
```json
{
  "crons": [
    { "path": "/api/cron/rescan", "schedule": "0 2 * * *" },
    { "path": "/api/cron/sync-hub", "schedule": "0 * * * *" },
    { "path": "/api/cron/cve-check", "schedule": "0 */6 * * *" }
  ]
}
```

**Design system:**
- Use shadcn/ui (already includes Tailwind)
- Dark mode by default (security tool aesthetic)
- Color palette: greens for safe, yellows for warnings, reds for critical, neutral grays
- Trust badges are prominently displayed: shield icons with color coding
- Mobile-responsive — developers check this on phones too

**Environment variables needed:**
```
DATABASE_URL=           # Vercel Postgres
KV_REST_API_URL=        # Vercel KV
KV_REST_API_TOKEN=      # Vercel KV
GITHUB_APP_ID=          # For webhook auth
GITHUB_PRIVATE_KEY=     # For GitHub App
GITHUB_WEBHOOK_SECRET=  # Webhook verification
ANTHROPIC_API_KEY=      # For AI-assisted scanning (optional)
```

---

### STEP 5: `clawguard/skills` repo

**Purpose:** Curated, human-reviewed, hardened skills that serve as the "verified" tier.

**Build this last.** It's just a content repo — fork popular ClawHub skills, harden them, add SECURITY.md with review notes. Start with 3-5 popular skills.

```
clawguard-skills/
├── skills/
│   ├── memory-manager/
│   │   ├── SKILL.md
│   │   ├── SECURITY.md            # Human review notes: what was changed, why
│   │   └── scripts/
│   └── code-formatter/
│       ├── SKILL.md
│       └── SECURITY.md
├── CONTRIBUTING.md                 # How to submit hardened skills
├── LICENSE
└── README.md
```

---

### STEP 6: `openclaw-fortified` (GitHub fork)

**Purpose:** Hardened fork of OpenClaw that integrates all defense layers. DON'T build this first — it depends on the registry API existing.

**This is a GitHub fork**, not a standalone repo. Fork from `openclaw/openclaw`, then add:

1. **Registry integration patch:** Before installing any skill, call `GET https://clawguard.sh/api/v1/check?name={skill}`
   - ✅ verified/passed → Install with "Verified by ClawGuard" badge
   - ⚠️ scanned/warning → Show warnings, require explicit confirmation
   - ❌ blocked → REFUSE install with explanation
   - ❓ unknown → "UNVETTED skill from ClawHub" warning

2. **Lasso claude-hooks:** Copy their PostToolUse hook for runtime injection detection
3. **mcp-scan proxy:** Launch mcp-scan proxy alongside the OpenClaw gateway
4. **Behavioral sandbox:** Network allowlist, filesystem jail, rate limiting

5. **Fork sync GitHub Action (.github/workflows/upstream-sync.yml):**
```yaml
name: Sync from upstream OpenClaw
on:
  schedule:
    - cron: '0 * * * *'  # Every hour
  workflow_dispatch:

jobs:
  sync:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
      - name: Check upstream for changes
        run: |
          git remote add upstream https://github.com/openclaw/openclaw.git || true
          git fetch upstream main
          BEHIND=$(git rev-list HEAD..upstream/main --count)
          echo "BEHIND=$BEHIND" >> $GITHUB_ENV
      - name: Create sync PR
        if: env.BEHIND > 0
        run: |
          # Create branch, merge upstream, run ClawGuard scan, open PR
          git checkout -b sync/upstream-$(date +%Y%m%d-%H%M)
          git merge upstream/main --no-edit || git merge --abort
          # If merge conflicts, create PR noting conflicts need manual resolution
```

---

## Local Development Setup

When building these repos locally on your laptop, use this workspace structure:

```bash
mkdir -p ~/Projects/clawguard
cd ~/Projects/clawguard

# Create each repo
for repo in rules scanner cli web skills; do
  mkdir $repo && cd $repo && git init && cd ..
done

# For local development, link packages instead of publishing to npm:
cd scanner && npm link ../rules
cd ../cli && npm link ../scanner && npm link ../rules
cd ../web && npm link ../scanner && npm link ../rules
```

**Install external tools (optional but recommended):**
```bash
# These are all optional — scanner degrades gracefully without them
brew install gitleaks           # Secret detection
brew install semgrep            # Custom SAST rules
pip install mcp-scan            # MCP server scanning
```

---

## What NOT To Build

- **Do NOT build authentication/login** for the registry — it's public, read-only. Auth only needed for the GitHub App webhook.
- **Do NOT build a custom scanner from scratch** for things that existing tools already do (secrets, SCA, SAST). Wrap them.
- **Do NOT block on having all external tools installed** — the scanner must work with zero external deps (just our TypeScript rules).
- **Do NOT build the fortified fork first** — it depends on the registry API.
- **Do NOT use a monorepo** — each repo has independent release cycles.

---

## Success Criteria

The minimum viable product is:
1. `npx @clawguard/cli scan ./my-skill` produces a useful security report
2. https://clawguard.sh shows a browsable registry with trust badges
3. Paste a GitHub URL into https://clawguard.sh/scan and get results
4. The `/api/v1/check` endpoint responds in <200ms

Everything else (fork, GitHub App, cron jobs, Lasso hooks, mcp-scan proxy) comes after.
