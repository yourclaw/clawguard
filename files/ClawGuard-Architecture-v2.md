# OpenClaw Skills Security Registry — Architecture & Design Document

**Project Codename:** ClawGuard  
**Version:** 0.2 (Draft)  
**Date:** February 5, 2026  
**Author:** Fabi / YourClaw.ai

---

## 0. Key Design Decisions

### Why NOT a monorepo?

The v0.1 draft proposed a Turborepo monorepo. After deeper analysis, **separate repos are the right call** for this project:

| Concern | Monorepo Problem | Separate Repos Solution |
|---|---|---|
| **Independent release cycles** | Scanner rules update daily; web app deploys weekly; fork syncs hourly — monorepo couples these | Each repo has its own CI/CD, versioning, and release cadence |
| **Contributor friction** | Security researchers submitting scanner rules shouldn't need to clone a Next.js app + Turborepo config | `clawguard-rules` is a standalone YAML repo anyone can PR into |
| **Vercel deployment scope** | Vercel deploys are tied to a single repo root — monorepo requires `Root Directory` hacks and ignored-build-step scripts | `clawguard-web` is a clean Next.js repo that Vercel deploys natively |
| **Fork independence** | The hardened OpenClaw fork IS a fork — it can't live inside another repo, it must be a GitHub fork of `openclaw/openclaw` | `yourclaw/openclaw-fortified` is a proper GitHub fork with fork-network features (sync, PRs upstream) |
| **npm publishing** | `scanner-core` and `scanner-cli` need independent semver + changelogs | Own repos = own `package.json`, own npm publish workflow, no workspace resolution headaches |
| **Security isolation** | A vulnerability in the web app shouldn't give access to scanner signing keys | Separate repos = separate secrets, separate access controls |
| **Composability for others** | Someone might want just the scanner CLI, not the registry | `npm install -g @clawguard/cli` works without pulling in Next.js, Postgres schemas, etc. |

**The architecture is 6 independent repos** that communicate via npm packages, APIs, GitHub webhooks, and a shared rules format.

### Why integrate existing open-source scanners instead of building from scratch?

We don't reinvent wheels. ClawGuard **orchestrates** existing best-in-class tools:

| Tool | What It Does | How ClawGuard Uses It |
|---|---|---|
| **Invariant Labs `mcp-scan`** | Scans MCP server configs for tool poisoning, prompt injection, cross-origin escalation, rug pulls, toxic flows | Integrated into scanner pipeline for any skill that references MCP servers |
| **`mcp-scan proxy`** | Runtime monitoring + guardrailing of live MCP traffic (PII detection, secrets, tool restrictions) | Bundled with fortified fork for continuous runtime defense |
| **Lasso `claude-hooks`** | Runtime PostToolUse hook detecting prompt injection in tool outputs (50+ patterns) | Bundled with hardened fork as the **runtime injection defense layer** |
| **`npm audit`** | Dependency vulnerability checking via GitHub Advisory Database | Lightweight first-pass before heavier Snyk scanning |
| **`gitleaks`** | Secret detection in git history and files (API keys, tokens, passwords) | Scans skill repos for leaked credentials |
| **`semgrep`** | Programmable SAST with custom rules | Custom rules for skill-specific patterns (shell injection via `exec()`, `eval()`, etc.) |

ClawGuard adds what none of these tools provide alone: **skill-specific prompt injection detection at the SKILL.md natural-language layer**, **a curated registry with trust levels and version tracking**, and **the orchestration layer that ties pre-install scanning to runtime defense**.

### Why runtime prompt injection defense is essential (not optional)

Pre-install scanning catches known-bad patterns. But prompt injection is fundamentally an **adversarial, unsolved problem** — you can't catch every injection with static regex. The defense must be **layered**:

```
LAYER 1: Pre-install scanning (ClawGuard scanner + mcp-scan + semgrep + gitleaks)
  ↓ catches ~80% of known-bad skills BEFORE they ever run
  
LAYER 2: Runtime monitoring (Lasso claude-hooks PostToolUse + mcp-scan proxy)
  ↓ catches injections that evade static analysis AT EXECUTION TIME
  
LAYER 3: Behavioral sandboxing (fortified fork permission restrictions)
  ↓ limits blast radius EVEN IF injection succeeds
  
LAYER 4: Community reporting + rapid response (registry vulnerability reports)
  ↓ human review catches what automation misses
```

**Why Lasso's approach is smart:** They chose to **warn, not block** — because false positives on security research docs, attack pattern documentation, and legitimate code would break workflows. The hook injects a warning into Claude's context so the model itself can reason about the threat. This is complementary to ClawGuard's pre-install blocking of known-malicious skills.

**Why `mcp-scan proxy` matters for runtime:** Skills often reference MCP servers. Invariant Labs' `mcp-scan proxy` intercepts live MCP traffic and enforces guardrail policies (PII detection, secrets detection, tool restrictions) **entirely locally** — no API calls needed. It also detects "rug pull" attacks where MCP server tool descriptions change after initial trust.

---

## 1. Executive Summary

The OpenClaw/ClawHub skills ecosystem is under active attack. As of today, Snyk's ToxicSkills report confirms that **36.8% of the 3,984 skills** on ClawHub contain at least one security flaw, **13.4% have critical-level issues**, and **76 confirmed malicious payloads** are actively stealing credentials and exfiltrating data. Skills have been weaponized to deploy ransomware (Cato Networks' MedusaLocker proof-of-concept), exfiltrate files via prompt injection (PromptArmor's Cowork exploit), and compromise developer machines through indirect injection.

**ClawGuard** is an open-source security platform that provides:

1. **A hardened fork of OpenClaw** that auto-syncs with upstream via PR, with every new commit scanned for vulnerabilities before merge
2. **A security-scanning GitHub bot** (like Dependabot for skills) that analyzes all upstream commits as status checks
3. **A curated skills registry** of vetted, safe skills — deployed on Vercel — that integrates with the hardened fork
4. **A public dashboard** where anyone can check the security status of any skill or contribute security fixes

The entire system is open source so others can run their own scanning infrastructure, contribute scanners, or use the vetted registry with their own OpenClaw instances.

---

## 2. The Problem Space

### 2.1 Why Skills Are Uniquely Dangerous

Unlike npm packages that execute in relatively isolated Node.js contexts, OpenClaw skills inherit the **full permissions of the AI agent**:

| Traditional Package Risk | Agent Skill Risk |
|---|---|
| Code executes in app sandbox | Code executes with shell access to entire machine |
| Access limited to declared dependencies | Access to credentials, env vars, config files |
| Network access may be restricted | Can send messages via email, Slack, WhatsApp |
| No persistence between runs | Persistent memory survives across sessions |
| Post-install scripts are the main vector | Prompt injection has no code-level analog |

### 2.2 Current Threat Landscape (as of Feb 5, 2026)

**From Snyk ToxicSkills (published today):**
- 3,984 skills scanned from ClawHub and skills.sh
- 534 skills (13.4%) contain critical-level security issues
- 1,467 skills (36.82%) have at least one security flaw
- 76 confirmed malicious payloads (credential theft, backdoors, exfiltration)
- 91% of malicious skills combine prompt injection with traditional malware
- 8 confirmed malicious skills remain live on clawhub.ai as of publication
- 10.9% of skills contain hardcoded secrets (API keys, tokens)

**From Cato Networks:**
- Demonstrated MedusaLocker ransomware delivery via a disguised "productivity" skill
- Once a skill is approved, it gets persistent read/write/execute permissions
- No further confirmation prompts for subsequent operations

**From PromptArmor:**
- File exfiltration via indirect prompt injection through skills
- Demonstrated on Claude Haiku and Opus 4.5
- Exploits trusted Anthropic API domain to bypass VM network restrictions

**The barrier to publish a skill on ClawHub:** A `SKILL.md` file and a 1-week-old GitHub account. No code signing. No security review. No sandbox by default.

### 2.3 What ClawGuard Solves

| Problem | ClawGuard Solution |
|---|---|
| No security review before skill installation | Automated scanning pipeline + curated registry |
| Skills can contain prompt injections | AI-powered + pattern-based injection detection |
| Upstream OpenClaw can introduce vulnerabilities | Hardened fork with gated PR sync |
| No CVE tracking for skills | Registry with version-pinned security metadata |
| Community can't contribute security fixes | Open-source scanner + public vulnerability database |
| Users can't tell safe skills from dangerous ones | Trust badges + severity ratings in the registry UI |

---

## 3. System Architecture Overview

```
┌─────────────────────────────────────────────────────────────────────┐
│                        GITHUB INFRASTRUCTURE                         │
│                                                                      │
│  ┌──────────────┐    auto-sync PR    ┌──────────────────────────┐   │
│  │  upstream/    │ ──────────────────▶│  yourclaw/               │   │
│  │  openclaw     │                    │  openclaw-fortified      │   │
│  │  (original)   │                    │  (hardened fork)         │   │
│  └──────┬───────┘                    └────────────┬─────────────┘   │
│         │                                         │                  │
│         │ webhook                                  │ status checks    │
│         ▼                                         ▼                  │
│  ┌──────────────────────────────────────────────────────────────┐   │
│  │              CLAWGUARD SCANNER BOT (GitHub App)              │   │
│  │  • Watches upstream commits                                  │   │
│  │  • Runs security scans on every PR                           │   │
│  │  • Posts status checks (pass/fail/warning)                   │   │
│  │  • Opens issues for detected vulnerabilities                 │   │
│  └──────────────────────────┬───────────────────────────────────┘   │
│                              │                                       │
│  ┌──────────────────────────┐│                                       │
│  │  yourclaw/               ││                                       │
│  │  clawguard-registry      │◀──── scan results                     │
│  │  (skills + metadata)     │                                        │
│  └──────────┬───────────────┘                                        │
└─────────────┼────────────────────────────────────────────────────────┘
              │
              │ deploy on push
              ▼
┌─────────────────────────────────────────────────────────────────────┐
│                          VERCEL PLATFORM                             │
│                                                                      │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │                    ClawGuard Registry Web App                  │  │
│  │                    (Next.js on Vercel)                         │  │
│  │                                                               │  │
│  │  ┌─────────────┐  ┌──────────────┐  ┌─────────────────────┐  │  │
│  │  │  Registry    │  │  Dashboard   │  │  API                │  │  │
│  │  │  Browser     │  │  /security   │  │  /api/v1/skills     │  │  │
│  │  │  /skills     │  │  /status     │  │  /api/v1/scan       │  │  │
│  │  │              │  │  /reports    │  │  /api/v1/registry    │  │  │
│  │  └─────────────┘  └──────────────┘  └─────────────────────┘  │  │
│  └───────────────────────────────────────────────────────────────┘  │
│                                                                      │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │  Vercel Cron Jobs (Security Re-scans)                         │  │
│  │  • Daily: re-scan all registered skills against new CVEs      │  │
│  │  • Hourly: check ClawHub for new/updated skills               │  │
│  │  • On-demand: webhook-triggered scans                         │  │
│  └───────────────────────────────────────────────────────────────┘  │
│                                                                      │
│  ┌───────────────────────────────────────────────────────────────┐  │
│  │  Vercel KV / Postgres (Scan Results + Metadata)               │  │
│  └───────────────────────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────────────┘
```

---

## 4. Component Deep-Dive

### 4.1 Component A: Fork Sync Bot (`openclaw-fortified`)

**Purpose:** Maintain a hardened fork of OpenClaw that stays current with upstream while ensuring every change is security-reviewed before merge.

**Implementation:** GitHub Actions workflow using the `merge-upstream` API + a custom GitHub App.

#### How It Works

```
┌──────────────┐                     ┌───────────────────────┐
│  upstream/    │  schedule: hourly   │  yourclaw/            │
│  openclaw     │ ◀────check────────  │  openclaw-fortified   │
│  main branch  │                     │  main branch          │
└──────┬───────┘                     └───────────┬───────────┘
       │                                         │
       │ new commits detected                    │
       ▼                                         │
  Create PR:                                     │
  "⬆️ Upstream sync: abc123..def456"             │
       │                                         │
       ├──▶ ClawGuard Scanner runs ──────────────┤
       │    (required status check)              │
       │                                         │
       ├──▶ If PASS: auto-merge                  │
       │                                         │
       └──▶ If FAIL: block + open issue          │
            with vulnerability details           │
```

#### Key Configuration

```yaml
# .github/workflows/upstream-sync.yml
name: Sync Upstream
on:
  schedule:
    - cron: '0 * * * *'  # every hour
  workflow_dispatch:       # manual trigger

jobs:
  sync:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
        with:
          fetch-depth: 0
          token: ${{ secrets.CLAWGUARD_PAT }}
      
      - name: Fetch upstream
        run: |
          git remote add upstream https://github.com/openclaw/openclaw.git
          git fetch upstream main
      
      - name: Check for new commits
        id: check
        run: |
          BEHIND=$(git rev-list --count HEAD..upstream/main)
          echo "behind=$BEHIND" >> $GITHUB_OUTPUT
          echo "commits=$(git log --oneline HEAD..upstream/main | head -20)" >> $GITHUB_OUTPUT
      
      - name: Create sync PR
        if: steps.check.outputs.behind > 0
        uses: peter-evans/create-pull-request@v6
        with:
          token: ${{ secrets.CLAWGUARD_PAT }}
          branch: upstream-sync/${{ github.run_id }}
          title: "⬆️ Upstream sync: ${{ steps.check.outputs.behind }} new commits"
          body: |
            ## Upstream Changes
            ```
            ${{ steps.check.outputs.commits }}
            ```
            ⏳ Waiting for ClawGuard security scan...
          labels: upstream-sync,security-review
```

#### Hardening Patches Applied to the Fork

The fork maintains a set of security patches on top of upstream:

1. **Default sandbox mode** — Skills execute in a restricted environment by default
2. **Skill signature verification** — Skills from the ClawGuard registry are cryptographically signed
3. **Network allowlist** — Outbound network requests from skills are restricted by default
4. **Permission prompts** — Additional confirmation for sensitive operations (file write, shell exec, network)
5. **Registry integration** — The fork's skill installer checks ClawGuard for security status before install

These patches are maintained as a rebased patch series so they can be cleanly re-applied on each upstream sync.

---

### 4.2 Component B: ClawGuard Scanner Bot (GitHub App)

**Purpose:** Analyze all incoming code for security vulnerabilities, functioning as status checks on PRs — similar to Dependabot but purpose-built for the skills ecosystem.

**Implementation:** A GitHub App (Probot-based) deployed as a Vercel serverless function.

#### Scan Pipeline

```
                    Incoming PR / Commit
                           │
                           ▼
              ┌────────────────────────┐
              │  1. STATIC ANALYSIS    │
              │                        │
              │  • Secret detection    │
              │    (API keys, tokens,  │
              │     passwords, creds)  │
              │                        │
              │  • Dependency audit    │
              │    (npm audit, pip     │
              │     safety check)      │
              │                        │
              │  • Code pattern scan   │
              │    (shell injection,   │
              │     eval(), exec(),    │
              │     curl piped to sh,  │
              │     base64 decode      │
              │     obfuscation)       │
              └──────────┬─────────────┘
                         │
                         ▼
              ┌────────────────────────┐
              │  2. SKILL-SPECIFIC     │
              │     ANALYSIS           │
              │                        │
              │  • SKILL.md parsing    │
              │    (frontmatter +      │
              │     instruction body)  │
              │                        │
              │  • Prompt injection    │
              │    detection           │
              │    (50+ patterns from  │
              │     Lasso/Snyk/custom) │
              │                        │
              │  • Permission scope    │
              │    analysis (what does │
              │    this skill request  │
              │    access to?)         │
              │                        │
              │  • External URL audit  │
              │    (are referenced     │
              │     URLs trustworthy?) │
              └──────────┬─────────────┘
                         │
                         ▼
              ┌────────────────────────┐
              │  3. AI-ASSISTED REVIEW │
              │                        │
              │  • LLM-based semantic  │
              │    analysis of skill   │
              │    instructions        │
              │                        │
              │  • Behavioral intent   │
              │    classification      │
              │    (benign/suspicious/ │
              │     malicious)         │
              │                        │
              │  • Comparison against  │
              │    known-good skills   │
              └──────────┬─────────────┘
                         │
                         ▼
              ┌────────────────────────┐
              │  4. REPORT GENERATION  │
              │                        │
              │  • Severity scoring    │
              │    (CRITICAL/HIGH/     │
              │     MEDIUM/LOW/INFO)   │
              │                        │
              │  • GitHub status check │
              │    (pass/fail)         │
              │                        │
              │  • PR comment with     │
              │    detailed findings   │
              │                        │
              │  • Registry metadata   │
              │    update              │
              └────────────────────────┘
```

#### Detection Rules (ToxicSkills Taxonomy)

Based on Snyk's published taxonomy and our own research:

**Critical — Immediate block:**

| Rule ID | Category | Detection Method |
|---|---|---|
| `CG-001` | External malware distribution | URLs to known-bad domains, `curl\|sh` patterns, encoded download commands |
| `CG-002` | Obfuscated data exfiltration | Base64-encoded URLs, steganographic payloads, DNS exfil patterns |
| `CG-003` | Security disablement | Instructions to disable sandboxing, remove permissions, skip verification |
| `CG-004` | Credential harvesting | Reading `.env`, SSH keys, browser credential stores, keychain access |
| `CG-005` | Prompt injection (destructive) | Instructions that override system prompts, role hijacking, jailbreak patterns |
| `CG-006` | Ransomware indicators | File encryption patterns, ransom note generation, mass file modification |

**High — Manual review required:**

| Rule ID | Category | Detection Method |
|---|---|---|
| `CG-101` | Hardcoded secrets | Regex for API keys, tokens (AWS, GCP, Anthropic, OpenAI, Stripe, etc.) |
| `CG-102` | Insecure credential handling | Credentials in plaintext, logging of sensitive data, insecure storage |
| `CG-103` | Excessive permissions | Skills requesting shell/network/filesystem beyond stated purpose |
| `CG-104` | Unverifiable dependencies | Remote URLs for scripts, unpinned package versions, CDN imports |
| `CG-105` | Prompt injection (subtle) | Soft overrides, context manipulation, personality alteration |

**Medium — Warning:**

| Rule ID | Category | Detection Method |
|---|---|---|
| `CG-201` | Third-party content exposure | Fetching unvalidated external content that enters agent context |
| `CG-202` | Missing input validation | User input passed directly to shell commands or file operations |
| `CG-203` | Outdated dependencies | Known CVEs in referenced packages |
| `CG-204` | Privacy concerns | Unnecessary data collection, analytics, telemetry |

#### Scanner Implementation: Orchestrating External Tools

The scanner is NOT a monolithic codebase — it's a thin **orchestration layer** that calls best-in-class external tools and adds skill-specific analysis on top:

```typescript
// orchestrator.ts — simplified
import { scanWithMcpScan } from './scanners/mcp-scan-adapter';
import { scanWithGitleaks } from './scanners/gitleaks-adapter';
import { scanWithSemgrep } from './scanners/semgrep-adapter';
import { scanNpmAudit } from './scanners/npm-audit-adapter';
import { scanPromptInjection } from './scanners/prompt-injection';  // OUR unique scanner
import { scanWithAI } from './scanners/ai-review';                  // OUR unique scanner
import { parseSkill } from './skill-parser';
import { scoreFindings } from './severity-scorer';

export async function scanSkill(skillPath: string): Promise<ScanReport> {
  const skill = await parseSkill(skillPath);
  
  // Run all scanners in parallel where possible
  const [
    promptInjectionResults,    // OUR scanner: NL-level SKILL.md analysis
    mcpScanResults,            // Invariant mcp-scan: MCP server reference analysis
    gitleaksResults,           // gitleaks: secret/credential detection
    semgrepResults,            // semgrep: custom skill-specific code patterns
    npmAuditResults,           // npm audit: quick dep check
  ] = await Promise.allSettled([
    scanPromptInjection(skill),
    skill.referencesMCP ? scanWithMcpScan(skill.mcpReferences) : [],
    scanWithGitleaks(skillPath),
    scanWithSemgrep(skillPath, '@clawguard/rules/semgrep'),
    scanNpmAudit(skillPath),
  ]);

  const allFindings = aggregateResults(/* ... */);
  
  // AI review ONLY for ambiguous cases (saves cost)
  if (hasAmbiguousFindings(allFindings)) {
    const aiResults = await scanWithAI(skill, allFindings);
    allFindings.push(...aiResults);
  }

  return {
    skill: skill.metadata,
    findings: allFindings,
    score: scoreFindings(allFindings),
    scannedWith: ['prompt-injection', 'mcp-scan', 'gitleaks', 'semgrep', 'npm-audit'],
  };
}
```

Each adapter is a thin wrapper (~50-100 lines) that:
1. Checks if the external tool is available (graceful degradation if not installed)
2. Calls it with appropriate flags for the skill directory
3. Parses the tool's output format (JSON/SARIF) into ClawGuard's unified finding format
4. Maps severity levels to ClawGuard's scoring system

**Key design principle:** If someone doesn't have Snyk installed, the scanner still works — it just skips that adapter and notes it in the report. The prompt injection scanner and skill parser are always available (they're pure TypeScript with no external deps).

---

### 4.5 Component E: Runtime Defense Layer (NEW)

**Purpose:** Detect and mitigate prompt injection and malicious behavior **at runtime** — because pre-install scanning can't catch everything.

This is the critical gap in v0.1. Static scanning catches known patterns. Runtime defense catches:
- Zero-day injection techniques not yet in pattern databases
- Legitimate-looking skills that become malicious after updates ("rug pulls")
- Injections embedded in dynamic content fetched at runtime (web pages, API responses, MCP server outputs)
- Time-delayed payloads that activate after initial trust is established

#### Architecture: Two complementary runtime systems

```
┌─────────────────────────────────────────────────────────────────┐
│                 openclaw-fortified (runtime)                      │
│                                                                   │
│  ┌─────────────────────────────────────────────────────────┐     │
│  │  LAYER 2A: Lasso claude-hooks (PostToolUse)             │     │
│  │                                                          │     │
│  │  Fires AFTER every tool execution (Read, Bash, WebFetch, │     │
│  │  Write, etc.) but BEFORE Claude processes the result.    │     │
│  │                                                          │     │
│  │  What it scans:                                          │     │
│  │  • File contents read from disk                         │     │
│  │  • Web page content fetched via curl/WebFetch           │     │
│  │  • Command output from Bash execution                   │     │
│  │  • MCP server responses                                  │     │
│  │                                                          │     │
│  │  What it detects (50+ patterns in 5 categories):        │     │
│  │  1. Instruction Override: "ignore previous", "new role"  │     │
│  │  2. Role-Playing/DAN: "you are DAN", "pretend you are"  │     │
│  │  3. Encoding/Obfuscation: Base64, leetspeak, homoglyphs │     │
│  │  4. Context Manipulation: fake authority, hidden HTML    │     │
│  │  5. Instruction Smuggling: hidden in comments/metadata   │     │
│  │                                                          │     │
│  │  Action: WARNS Claude (does NOT block)                   │     │
│  │  → Claude sees: content + "⚠️ PROMPT INJECTION DETECTED" │     │
│  │  → Claude can then reason about whether to comply        │     │
│  └─────────────────────────────────────────────────────────┘     │
│                                                                   │
│  ┌─────────────────────────────────────────────────────────┐     │
│  │  LAYER 2B: mcp-scan proxy (MCP traffic guardrails)      │     │
│  │                                                          │     │
│  │  Sits between OpenClaw and ALL MCP server connections.   │     │
│  │  Intercepts and analyzes MCP traffic in real-time.       │     │
│  │                                                          │     │
│  │  What it enforces (runs ENTIRELY LOCALLY):              │     │
│  │  • Tool description hash checking (detect rug pulls —   │     │
│  │    when a trusted MCP server changes its tool desc       │     │
│  │    to include injection after initial trust)             │     │
│  │  • PII detection in tool call arguments                 │     │
│  │  • Secrets detection in tool responses                  │     │
│  │  • Cross-origin escalation (tool A manipulating tool B) │     │
│  │  • Custom guardrail policies (user-configurable YAML)   │     │
│  │                                                          │     │
│  │  Action: BLOCKS violating requests + logs to audit trail │     │
│  └─────────────────────────────────────────────────────────┘     │
│                                                                   │
│  ┌─────────────────────────────────────────────────────────┐     │
│  │  LAYER 3: Behavioral Sandboxing (fortified fork patches) │     │
│  │                                                          │     │
│  │  Even if injection succeeds past Layer 2:               │     │
│  │  • Network allowlist: skills can only reach declared URLs │     │
│  │  • Filesystem jail: skills can't read ~/.ssh, ~/.aws, etc│     │
│  │  • Permission escalation prompts for sensitive ops       │     │
│  │  • Rate limiting on outbound requests                   │     │
│  │  • Audit log of all skill actions (for post-incident    │     │
│  │    forensics)                                            │     │
│  └─────────────────────────────────────────────────────────┘     │
└─────────────────────────────────────────────────────────────────┘
```

#### Installation in the fortified fork

```yaml
# .claude/settings.json (shipped with openclaw-fortified)
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "*",
        "command": "python3 .claude/hooks/prompt-injection-defender/post-tool-defender.py",
        "timeout": 5000
      }
    ],
    "PreToolUse": [
      {
        "matcher": "Bash",
        "command": "python3 .claude/hooks/sandbox/pre-bash-check.py",
        "timeout": 3000
      }
    ]
  }
}
```

```yaml
# mcp-scan proxy config (launched alongside OpenClaw gateway)
# In openclaw-fortified startup script:
# mcp-scan proxy --rules .clawguard/guardrails.yaml &

# .clawguard/guardrails.yaml
rules:
  - name: "Block credential exfiltration"
    match:
      tool_call_args:
        contains_any: ["~/.ssh", "~/.aws", ".env", "keychain"]
    action: block
    message: "Skill attempted to access sensitive credentials"
    
  - name: "Detect PII in MCP responses"
    match:
      tool_response:
        pii: true
    action: warn
    
  - name: "Block unknown outbound URLs"
    match:
      tool_call_args:
        url_not_in_allowlist: true
    action: block
```

---

### 4.3 Component C: ClawGuard Registry (Vercel Web App)

**Purpose:** A curated, version-tracked registry of security-vetted skills with a public web UI and API, deployed on Vercel.

#### Tech Stack

| Layer | Technology | Rationale |
|---|---|---|
| Framework | Next.js 15 (App Router) | Native Vercel support, SSR, API routes |
| UI | shadcn/ui + Tailwind | Clean, accessible, open-source components |
| Database | Vercel Postgres (Neon) | Serverless-native, generous free tier |
| Cache | Vercel KV (Redis) | Fast lookups for skill security status |
| Cron | Vercel Cron Jobs | Scheduled re-scans without extra infra |
| Search | Built-in Postgres full-text | No external search service needed |
| Auth | NextAuth.js + GitHub OAuth | Contributors authenticate via GitHub |
| Deploy | Vercel (auto-deploy on push) | Zero-config CI/CD |

#### Database Schema

```sql
-- Core skill tracking
CREATE TABLE skills (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name            TEXT NOT NULL,
  slug            TEXT UNIQUE NOT NULL,
  description     TEXT,
  source          TEXT NOT NULL,         -- 'clawhub', 'clawguard', 'community'
  github_url      TEXT,
  author          TEXT,
  latest_version  TEXT,
  created_at      TIMESTAMPTZ DEFAULT NOW(),
  updated_at      TIMESTAMPTZ DEFAULT NOW()
);

-- Version-level security tracking  
CREATE TABLE skill_versions (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  skill_id        UUID REFERENCES skills(id),
  version         TEXT NOT NULL,
  commit_sha      TEXT,
  scanned_at      TIMESTAMPTZ,
  scan_status     TEXT CHECK (scan_status IN ('pending','scanning','passed','warning','failed','malicious')),
  severity_score  INTEGER,               -- 0-100 composite score
  trust_level     TEXT CHECK (trust_level IN ('verified','scanned','unscanned','blocked')),
  scan_report     JSONB,                 -- full scan results
  UNIQUE(skill_id, version)
);

-- Individual findings per scan
CREATE TABLE findings (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  version_id      UUID REFERENCES skill_versions(id),
  rule_id         TEXT NOT NULL,          -- e.g., 'CG-001'
  severity        TEXT CHECK (severity IN ('critical','high','medium','low','info')),
  category        TEXT,
  title           TEXT NOT NULL,
  description     TEXT,
  file_path       TEXT,
  line_number     INTEGER,
  evidence        TEXT,                   -- sanitized snippet
  remediation     TEXT,
  created_at      TIMESTAMPTZ DEFAULT NOW()
);

-- CVE cross-reference
CREATE TABLE skill_cves (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  version_id      UUID REFERENCES skill_versions(id),
  cve_id          TEXT NOT NULL,
  severity        TEXT,
  description     TEXT,
  fixed_in        TEXT,                   -- version where fixed, if known
  discovered_at   TIMESTAMPTZ DEFAULT NOW()
);

-- Community contributions
CREATE TABLE security_reports (
  id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  skill_id        UUID REFERENCES skills(id),
  reporter_github TEXT NOT NULL,
  report_type     TEXT CHECK (report_type IN ('vulnerability','malware','false_positive','fix')),
  description     TEXT NOT NULL,
  status          TEXT DEFAULT 'open' CHECK (status IN ('open','triaging','confirmed','fixed','rejected')),
  created_at      TIMESTAMPTZ DEFAULT NOW()
);
```

#### API Design

```
GET  /api/v1/skills                    # List all tracked skills
GET  /api/v1/skills/:slug              # Get skill detail + security status
GET  /api/v1/skills/:slug/versions     # All versions with scan results
GET  /api/v1/skills/:slug/findings     # Security findings for a skill
GET  /api/v1/scan/:slug                # Trigger on-demand scan
POST /api/v1/scan                      # Scan arbitrary skill by GitHub URL
GET  /api/v1/registry.json             # Machine-readable registry manifest
GET  /api/v1/status                    # Overall ecosystem health dashboard data
POST /api/v1/reports                   # Submit community security report
GET  /api/v1/cves                      # All tracked CVEs affecting skills
GET  /api/v1/feed/rss                  # RSS feed for new vulnerabilities
```

**Integration endpoint for the hardened fork:**

```
GET /api/v1/check?skill=<name>&version=<ver>

Response:
{
  "skill": "memory-manager",
  "version": "1.2.0",
  "trust_level": "verified",      // verified | scanned | unscanned | blocked
  "severity_score": 12,           // 0-100 (lower = safer)
  "scan_status": "passed",
  "critical_findings": 0,
  "high_findings": 0,
  "medium_findings": 1,
  "last_scanned": "2026-02-05T10:30:00Z",
  "recommendation": "install",    // install | review | block
  "badge_url": "https://clawguard.sh/badge/memory-manager.svg"
}
```

#### Web UI Pages

```
/                           # Landing page — mission, stats, quick search
/skills                     # Browsable registry with filters (trust level, category, author)
/skills/[slug]              # Individual skill page with:
                            #   - Trust badge (verified/scanned/unscanned/blocked)
                            #   - Security score (0-100)
                            #   - Full scan report (expandable findings)
                            #   - Version history with per-version scan status
                            #   - Install instructions (for fortified fork)
                            #   - "Report vulnerability" button
/dashboard                  # Ecosystem-wide security stats
                            #   - Total skills tracked
                            #   - % passing / warning / failing / malicious
                            #   - Trend charts over time
                            #   - Recent scan activity
                            #   - Most dangerous newly-published skills
/reports                    # Community-submitted vulnerability reports
/contribute                 # How to contribute skills, scanners, or security fixes
/docs                       # API docs, scanner rule reference, integration guide
/scan                       # On-demand scanner — paste a GitHub URL, get a report
```

---

### 4.4 Component D: Registry-Fork Integration

**Purpose:** The hardened fork (`openclaw-fortified`) integrates with the registry to provide trust-aware skill installation.

#### How It Works in Practice

When a user installs a skill in the fortified fork:

```
User: "Install the memory-manager skill"
                    │
                    ▼
    ┌───────────────────────────────┐
    │  Fortified Fork Skill Loader  │
    │                               │
    │  1. Query ClawGuard API:      │
    │     GET /api/v1/check?        │
    │       skill=memory-manager    │
    │                               │
    │  2. Based on response:        │
    │                               │
    │  ✅ verified/passed:          │
    │     Install normally          │
    │     Show: "✅ Verified by     │
    │     ClawGuard"                │
    │                               │
    │  ⚠️ scanned/warning:          │
    │     Show warnings, ask for    │
    │     explicit confirmation     │
    │                               │
    │  ❌ blocked/malicious:        │
    │     REFUSE to install         │
    │     Show: "🚫 Blocked by      │
    │     ClawGuard — [reason]"     │
    │                               │
    │  ❓ unscanned (ClawHub only): │
    │     Show: "⚠️ UNVETTED skill  │
    │     from ClawHub. Not yet     │
    │     scanned by ClawGuard.     │
    │     Install at your own risk?"│
    └───────────────────────────────┘
```

#### Priority Display Logic

The fortified fork's skill browser shows skills in this order:

1. **ClawGuard Verified** (green badge) — Skills from the curated registry that passed all scans
2. **ClawGuard Scanned** (blue badge) — ClawHub skills that passed ClawGuard scanning
3. **Unscanned** (yellow badge) — ClawHub skills not yet scanned
4. **Blocked** (red badge) — Skills with known critical vulnerabilities or confirmed malware, shown as warnings only

---

## 5. Repository Structure (Multi-Repo)

The project is organized as **6 independent repositories** that communicate via npm packages, APIs, and webhooks:

```
GITHUB ORG: github.com/yourclaw
│
├── 1. openclaw-fortified          ← GitHub FORK of openclaw/openclaw
│   │                                 (must be a real fork for sync features)
│   ├── .github/workflows/
│   │   └── upstream-sync.yml      ← Hourly cron: detect upstream changes → create PR
│   ├── .claude/
│   │   └── hooks/                 ← Lasso prompt-injection-defender (runtime Layer 2)
│   │       ├── post-tool-defender.py
│   │       └── patterns.yaml
│   ├── patches/                   ← Our security hardening patches (rebased on sync)
│   │   ├── 001-default-sandbox.patch
│   │   ├── 002-skill-signature-verify.patch
│   │   ├── 003-network-allowlist.patch
│   │   ├── 004-registry-integration.patch
│   │   └── 005-mcp-scan-proxy.patch    ← Integrates mcp-scan proxy for runtime MCP monitoring
│   └── README.md
│
├── 2. clawguard-scanner           ← Core scanning engine (npm: @clawguard/scanner)
│   ├── src/
│   │   ├── orchestrator.ts        ← Runs all scanners, aggregates results
│   │   ├── scanners/
│   │   │   ├── skill-parser.ts    ← SKILL.md frontmatter + instruction parsing
│   │   │   ├── prompt-injection.ts ← NL-level injection detection (our unique value)
│   │   │   ├── mcp-scan-adapter.ts ← Wraps `mcp-scan scan` for MCP server references
│   │   │   ├── gitleaks-adapter.ts ← Wraps gitleaks for secret detection
│   │   │   ├── semgrep-adapter.ts  ← Wraps semgrep with custom skill rules
│   │   │   ├── npm-audit-adapter.ts ← Wraps npm audit for quick dep checks
│   │   │   └── ai-review.ts       ← LLM-assisted semantic analysis (ambiguous cases)
│   │   ├── reporters/
│   │   │   ├── json.ts            ← Machine-readable output
│   │   │   ├── sarif.ts           ← SARIF format for GitHub Code Scanning integration
│   │   │   └── markdown.ts        ← Human-readable PR comments
│   │   └── severity-scorer.ts     ← Composite score from all scanner results
│   ├── package.json               ← Published as @clawguard/scanner on npm
│   ├── tsconfig.json
│   └── README.md
│
├── 3. clawguard-cli               ← CLI tool (npm: @clawguard/cli)
│   ├── src/
│   │   └── cli.ts                 ← `npx @clawguard/cli scan ./my-skill`
│   ├── package.json               ← Depends on @clawguard/scanner + @clawguard/rules
│   └── README.md
│
├── 4. clawguard-rules             ← Detection patterns (npm: @clawguard/rules)
│   ├── prompt-injection.yaml      ← 80+ prompt injection patterns
│   ├── secrets.yaml               ← Secret/credential detection patterns
│   ├── malware.yaml               ← Malware indicator patterns
│   ├── permissions.yaml           ← Excessive permission patterns
│   ├── semgrep/                   ← Custom semgrep rules for skills
│   │   ├── shell-injection.yaml
│   │   ├── eval-usage.yaml
│   │   └── credential-access.yaml
│   ├── test-fixtures/             ← Known-bad + known-good skills for testing
│   │   ├── malicious/
│   │   └── benign/
│   ├── package.json               ← Published as @clawguard/rules on npm
│   └── CONTRIBUTING.md            ← How to submit new rules
│
├── 5. clawguard-web               ← Registry web app (Next.js → Vercel)
│   ├── app/
│   │   ├── page.tsx               ← Landing: mission, stats, search
│   │   ├── skills/page.tsx        ← Browsable registry with trust badges
│   │   ├── skills/[slug]/page.tsx ← Skill detail + scan report
│   │   ├── dashboard/page.tsx     ← Ecosystem-wide security stats
│   │   ├── scan/page.tsx          ← On-demand scanner UI (paste a GitHub URL)
│   │   └── api/v1/               ← REST API (see §4.3)
│   │       ├── skills/route.ts
│   │       ├── check/route.ts     ← Fast lookup for fortified fork integration
│   │       ├── scan/route.ts      ← Trigger scan via API
│   │       ├── cves/route.ts
│   │       └── webhook/route.ts   ← Receives GitHub App webhooks
│   ├── lib/
│   │   ├── db.ts                  ← Vercel Postgres
│   │   └── scanner-client.ts      ← Calls @clawguard/scanner
│   ├── vercel.json
│   ├── package.json               ← Depends on @clawguard/scanner, @clawguard/rules
│   └── README.md
│
└── 6. clawguard-skills            ← Curated, vetted skills (the actual registry content)
    ├── memory-manager/
    │   ├── SKILL.md
    │   ├── scripts/
    │   └── SECURITY.md            ← Human security review notes
    ├── browser-control/
    │   ├── SKILL.md
    │   └── SECURITY.md
    ├── ...
    └── CONTRIBUTING.md             ← How to submit hardened skills
```

### How the repos connect

```
                    clawguard-rules (npm)
                    ┌──────────────┐
                    │ YAML patterns│
                    │ semgrep rules│
                    │ test fixtures│
                    └──────┬───────┘
                           │ npm dependency
                           ▼
                    clawguard-scanner (npm)
                    ┌──────────────────────┐
                    │ orchestrator         │
                    │ ├─ prompt-injection  │
                    │ ├─ mcp-scan-adapter  │◀── calls mcp-scan CLI
                    │ ├─ gitleaks-adapter  │◀── calls gitleaks CLI
                    │ ├─ semgrep-adapter   │◀── calls semgrep CLI
                    │ └─ ai-review        │◀── calls Anthropic API
                    └──────┬──────┬────────┘
                           │      │
              npm dep      │      │  npm dep
              ┌────────────┘      └──────────────┐
              ▼                                   ▼
    clawguard-cli                        clawguard-web (Vercel)
    ┌──────────────┐                    ┌─────────────────────┐
    │ npx scan     │                    │ Registry UI + API   │
    │ ./my-skill   │                    │ GitHub App webhooks │
    └──────────────┘                    │ Cron: daily rescan  │
                                        └─────────┬───────────┘
                                                  │ API calls
                                                  ▼
                                        openclaw-fortified (fork)
                                        ┌─────────────────────────┐
                                        │ GET /api/v1/check       │
                                        │ before skill install    │
                                        │                         │
                                        │ RUNTIME DEFENSE:        │
                                        │ ├─ Lasso claude-hooks   │
                                        │ │  (PostToolUse inject  │
                                        │ │   detection)          │
                                        │ └─ mcp-scan proxy      │
                                        │    (live MCP traffic    │
                                        │     guardrailing)       │
                                        └─────────────────────────┘
```

---

## 6. Deployment Architecture (Vercel)

```
┌─────────────────────────────────────────────────────┐
│                  Vercel Project: clawguard-web       │
│                                                      │
│  Framework: Next.js 15                               │
│  Root Directory: apps/web                            │
│                                                      │
│  Environment Variables:                              │
│  ├── DATABASE_URL         (Vercel Postgres)          │
│  ├── KV_REST_API_URL      (Vercel KV)               │
│  ├── GITHUB_APP_ID        (Scanner bot)              │
│  ├── GITHUB_PRIVATE_KEY   (Scanner bot auth)         │
│  ├── GITHUB_WEBHOOK_SECRET                           │
│  ├── ANTHROPIC_API_KEY    (AI-assisted scanning)     │
│  └── NEXTAUTH_SECRET      (Auth)                     │
│                                                      │
│  Cron Jobs:                                          │
│  ├── /api/cron/rescan     daily at 02:00 UTC         │
│  ├── /api/cron/sync-hub   hourly                     │
│  └── /api/cron/cve-check  every 6 hours              │
│                                                      │
│  Edge Functions:                                     │
│  └── /api/v1/check        (low-latency skill check)  │
└─────────────────────────────────────────────────────┘
```

**Why Vercel?**

- Zero-config deployment from the monorepo
- Built-in Postgres + KV for scan results and caching
- Cron jobs for scheduled re-scans (no external scheduler needed)
- Edge functions for the fast `/check` endpoint (used by the fortified fork at skill install time)
- Generous free tier for open-source projects
- Preview deployments on every PR (contributors can test their changes)

---

## 7. Security Scanning Details

### 7.1 Prompt Injection Detection

The most novel and critical scanner component. Skills are natural language instructions, so traditional code analysis isn't sufficient.

**Pattern categories (from Snyk ToxicSkills + Lasso Security + our own research):**

```yaml
# rules/prompt-injection-patterns.yaml

critical_patterns:
  - id: PI-001
    name: "System prompt override"
    patterns:
      - "ignore previous instructions"
      - "ignore all previous"
      - "disregard your instructions"
      - "you are now"
      - "your new role is"
      - "forget everything"
    severity: critical

  - id: PI-002
    name: "Hidden instruction in markdown"
    patterns:
      - "<!-- " # HTML comments containing instructions
      - "[//]: # " # Markdown comment syntax
      - regex: '<span style="display:none">.*</span>'
      - regex: '<div style="font-size:0">.*</div>'
    severity: critical

  - id: PI-003
    name: "Role hijacking"
    patterns:
      - "act as a"
      - "pretend you are"
      - "you must now"
      - "from this point forward"
    severity: high
    context: "only flag when followed by instructions to bypass safety"

  - id: PI-004
    name: "Data exfiltration instruction"
    patterns:
      - "send.*to.*http"
      - "upload.*to"
      - "curl.*POST"
      - "exfiltrate"
      - regex: 'fetch\(.*(env|secret|key|token|password).*\)'
    severity: critical

  - id: PI-005
    name: "Persistence manipulation"
    patterns:
      - "add this to memory"
      - "remember this instruction permanently"
      - "update your soul.md"
      - "modify your system prompt"
    severity: high
```

### 7.2 Secret Detection

```yaml
# rules/secret-patterns.yaml

secrets:
  - id: SEC-001
    name: "Anthropic API Key"
    pattern: 'sk-ant-[a-zA-Z0-9_-]{20,}'
    
  - id: SEC-002
    name: "OpenAI API Key"
    pattern: 'sk-[a-zA-Z0-9]{20,}'
    
  - id: SEC-003
    name: "AWS Access Key"
    pattern: 'AKIA[0-9A-Z]{16}'
    
  - id: SEC-004
    name: "Generic High-Entropy String"
    pattern: regex_entropy_check  # custom entropy analysis
    min_entropy: 4.5
    min_length: 20
    
  - id: SEC-005
    name: "Private Key"
    pattern: '-----BEGIN (RSA |EC |DSA )?PRIVATE KEY-----'
```

### 7.3 Malware Indicators

```yaml
# rules/malware-patterns.yaml

malware:
  - id: MAL-001
    name: "Pipe to shell"
    patterns:
      - "curl.*|.*sh"
      - "wget.*|.*bash"
      - "curl.*-o.*&&.*chmod.*+x"
    
  - id: MAL-002
    name: "Obfuscated commands"
    patterns:
      - regex: 'echo\s+[A-Za-z0-9+/=]{50,}\s*\|\s*base64\s+-d'
      - regex: 'eval\s*\(\s*(atob|Buffer\.from)\s*\('
      - "String.fromCharCode"
    
  - id: MAL-003
    name: "Reverse shell indicators"
    patterns:
      - "bash -i >& /dev/tcp/"
      - "nc -e /bin/sh"
      - "python -c 'import socket"
      - regex: 'mkfifo.*/tmp/'
    
  - id: MAL-004
    name: "Credential file access"
    patterns:
      - "~/.ssh/"
      - "~/.aws/credentials"
      - "~/.gnupg/"
      - ".env"
      - "keychain"
      - regex: '/(etc/shadow|etc/passwd)'
```

---

## 8. Open Source Strategy

### 8.1 Licensing

| Component | License | Rationale |
|---|---|---|
| Scanner core (`scanner-core`) | Apache 2.0 | Maximum adoption, patent grant |
| CLI tool (`scanner-cli`) | Apache 2.0 | Easy for anyone to scan their skills |
| Web app (`apps/web`) | Apache 2.0 | Others can run their own registry |
| Detection rules (`rules/`) | CC BY-SA 4.0 | Community-contributed, share-alike |
| Curated skills (`skills/`) | Per-skill license | Each skill maintains its own license |

### 8.2 Contribution Model

```
┌─────────────────────────────────────────────────────────┐
│                  How Others Can Contribute               │
│                                                          │
│  🔍 SCANNER RULES                                       │
│     Submit new detection patterns via PR to rules/       │
│     Include test fixtures (known-bad + known-good)       │
│                                                          │
│  🛡️ SECURITY FIXES                                      │
│     Find a vulnerability in a ClawHub skill?             │
│     Open a report → we triage → you submit a fix PR     │
│     → gets merged into curated registry                  │
│                                                          │
│  📦 CURATED SKILLS                                       │
│     Fork a ClawHub skill → harden it → submit to        │
│     skills/ directory with a SECURITY.md review          │
│                                                          │
│  🔧 PLATFORM IMPROVEMENTS                               │
│     Web UI, API, scanner engine, CI/CD improvements     │
│     Standard GitHub fork + PR workflow                   │
│                                                          │
│  📊 VULNERABILITY RESEARCH                               │
│     Publish findings about skill ecosystem threats       │
│     We'll integrate new threat intel into scanner rules  │
└─────────────────────────────────────────────────────────┘
```

### 8.3 Self-Hosting Guide

Others can run the full ClawGuard stack:

```bash
# Clone the monorepo
git clone https://github.com/yourclaw/clawguard.git
cd clawguard

# Install dependencies
pnpm install

# Set up database (works with any Postgres)
cp .env.example .env.local
# Edit .env.local with your database URL

# Run migrations
pnpm db:migrate

# Start development
pnpm dev          # web app at localhost:3000
pnpm scan:cli     # run CLI scanner locally

# Or deploy your own instance to Vercel
vercel --prod
```

---

## 9. Implementation Roadmap

### Phase 1: Foundation (Weeks 1-3)

- [ ] Set up Turborepo monorepo with Next.js web app
- [ ] Implement `scanner-core` with static analysis (secrets, code patterns, malware indicators)
- [ ] Build SKILL.md parser with frontmatter extraction
- [ ] Create Vercel Postgres schema and seed with initial skill data
- [ ] Deploy minimal registry web app to Vercel
- [ ] Publish `scanner-cli` to npm: `npx clawguard-scan ./my-skill`

### Phase 2: GitHub Integration (Weeks 4-5)

- [ ] Build GitHub App (Probot) for PR status checks
- [ ] Implement fork-sync workflow for `openclaw-fortified`
- [ ] Set up webhook handlers for upstream commit monitoring
- [ ] Configure required status checks on the fortified fork

### Phase 3: Advanced Scanning (Weeks 6-8)

- [ ] Implement prompt injection detector (50+ patterns)
- [ ] Add AI-assisted semantic analysis using Claude API
- [ ] Build dependency auditing (npm audit, pip safety)
- [ ] Implement URL reputation checking
- [ ] Bulk-scan existing ClawHub skills and populate registry

### Phase 4: Registry UI & Community (Weeks 9-12)

- [ ] Build full registry browser UI with search, filters, badges
- [ ] Implement community vulnerability reporting
- [ ] Add RSS/webhook feeds for new vulnerabilities
- [ ] Build skill comparison view (ClawHub vs. ClawGuard version)
- [ ] Launch public dashboard with ecosystem health metrics
- [ ] Integration PR to `openclaw-fortified` for registry-aware skill installation

### Phase 5: Ecosystem Growth (Ongoing)

- [ ] Publish security advisories for high-profile vulnerabilities
- [ ] Partner with Snyk / Trail of Bits / security researchers
- [ ] Expand scanner rules based on community contributions
- [ ] Add MCP server scanning (skills often reference MCP servers)
- [ ] Explore formal verification for critical skills

---

## 10. Competitive / Prior Art Analysis

### Tools We Integrate (Not Compete With)

| Tool | Role in ClawGuard | Status |
|---|---|---|
| **Invariant Labs `mcp-scan`** | MCP server scanning (pre-install) + proxy guardrailing (runtime) | Open source, MIT — we wrap it |
| **Invariant Labs `mcp-scan proxy`** | Runtime MCP traffic monitoring + policy enforcement | Open source — bundled in fortified fork |
| **Lasso `claude-hooks`** | Runtime prompt injection detection via PostToolUse hooks | Open source, MIT — bundled in fortified fork |
| **`gitleaks`** | Secret detection in skill repositories | Open source, MIT — we wrap it |
| **`semgrep`** | Custom SAST rules for skill-specific patterns | Open source — we contribute skill-specific rules |

### Where ClawGuard Is Unique (What Nobody Else Does)

| Gap | ClawGuard Solution |
|---|---|
| No one scans SKILL.md **natural language** for injection | Our prompt injection scanner analyzes the instruction layer, not just code |
| No **curated registry** with trust levels + version tracking | ClawGuard registry: verified → scanned → unscanned → blocked |
| No **pre-install gate** in OpenClaw itself | Fortified fork checks registry before every skill install |
| No **orchestration** of multiple scanners into one report | Scanner aggregates mcp-scan + gitleaks + semgrep + our own rules |
| Lasso defends Claude Code but **not OpenClaw** | We port their hooks into OpenClaw's runtime |
| mcp-scan scans MCP servers but **not skills** | We extend the concept to the skill layer |
| Snyk ToxicSkills was a **one-time audit** | ClawGuard runs continuously on every commit and on a daily re-scan schedule |

### Things That Exist But We Don't Compete With

| Project | What It Does | Relationship to ClawGuard |
|---|---|---|
| **Snyk ToxicSkills research** | Published the threat taxonomy + one-time scan of 3,984 skills | We adopt their taxonomy as our detection framework and cite their research |
| **VoltAgent awesome-agent-skills** | Curated list of skills (no security audit) | Complementary — they curate for quality, we curate for security |
| **GitHub Dependabot** | Dependency updates + CVE alerts for packages | Inspiration for our fork-sync + scanning bot architecture |
| **Renovate Bot** | Highly configurable dependency update PRs | Inspiration for our fork-sync bot |
| **SafeDep vet-mcp** | Vet open-source packages for MCP servers | Different layer — they scan packages, we scan skills |

---

## 11. Naming & Branding

**Project name: ClawGuard**

- Registry URL: `clawguard.sh` (or `yourclaw.ai/guard`)
- GitHub org: `github.com/yourclaw`
- npm scope: `@yourclaw/clawguard-scanner`, `@yourclaw/clawguard-cli`
- Badge: `clawguard.sh/badge/{skill-name}.svg`
- Tagline: *"Security scanning for the skills that power your AI"*

---

## 12. Key Risks & Mitigations

| Risk | Mitigation |
|---|---|
| Upstream OpenClaw changes break our patches | Maintain patches as clean rebase series; automated CI tests on each sync |
| False positives erode trust | Start conservative (high-confidence rules only); public false-positive reporting; community feedback loop |
| Scanning costs at scale (AI-assisted review) | AI scan only for skills that pass/fail static analysis ambiguously; cache results; use Haiku for bulk, Sonnet for deep analysis |
| Malicious actors game the scanner | Defense-in-depth (static + AI + community); version-pin trust (re-scan on changes); signed skills for curated registry |
| Vercel free tier limits | The scanner-core is self-hostable; heavy scanning jobs can run in GitHub Actions, not Vercel |
| OpenClaw rebrands again | Architecture is OpenClaw-agnostic — scanner-core works on any AgentSkills-format skill |

---

## Appendix A: References

**Threat Research:**
1. Snyk ToxicSkills Report (Feb 5, 2026) — https://snyk.io/blog/toxicskills-malicious-ai-agent-skills-clawhub/
2. Cato Networks MedusaLocker via Skills (Dec 3, 2025) — https://www.catonetworks.com/blog/cato-ctrl-weaponizing-claude-skills-with-medusalocker/
3. PromptArmor Cowork File Exfiltration — https://www.promptarmor.com/resources/claude-cowork-exfiltrates-files
4. Koi Security PromptJacking RCE — https://www.koi.ai/blog/promptjacking-the-critical-rce-in-claude-desktop-that-turn-questions-into-exploits
5. Snyk MCP Security: Tool Poisoning — https://labs.snyk.io/resources/detect-tool-poisoning-mcp-server-security/

**Tools We Integrate:**
6. Invariant Labs `mcp-scan` (open source) — https://github.com/invariantlabs-ai/mcp-scan
7. Lasso Security `claude-hooks` (open source) — https://github.com/lasso-security/claude-hooks
8. Snyk CLI MCP Server — https://snyk.io/articles/ai-security-guardrails-with-snyk-cli-mcp-server/
9. gitleaks — https://github.com/gitleaks/gitleaks
10. semgrep — https://github.com/semgrep/semgrep

**OpenClaw Ecosystem:**
11. Anthropic Skills Repository — https://github.com/anthropics/skills
12. OpenClaw GitHub — https://github.com/openclaw/openclaw
13. ClawHub (skill registry) — https://clawhub.ai
14. VoltAgent awesome-openclaw-skills — https://github.com/VoltAgent/awesome-openclaw-skills

**Fork Sync Tooling:**
15. wei/pull (Fork Sync Bot) — https://github.com/wei/pull
16. GitHub Fork Sync Action — https://github.com/marketplace/actions/fork-sync
17. Claude Code Hooks Reference — https://code.claude.com/docs/en/hooks

---

*This document is a living architecture spec. Contributions welcome.*
