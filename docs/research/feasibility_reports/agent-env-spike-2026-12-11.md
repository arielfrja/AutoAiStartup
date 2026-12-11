# Feasibility Report — Parallel Agent Environments (containers? proot? minimal?)

- **Board task:** `EPIC-1785776802709-02-T2` — "Parallel agents: per-task isolated workspaces + N-way concurrency + merge orchestrator"
- **Spike owner:** VP R&D / Chief Scientist (Phase 0, specs §1/§8) · **Date:** 2026-12-11
- **Device re-checked by spike:** Moto G84 5G, Android 15, Termux, unrooted, UID/GID 10065 (`u0_a65`), 8 cores (Snapdragon 695: 2×2.2 GHz + 6×1.7 GHz class)
- **Prototypes:** `experiments/prototypes/agent-env-spike/` (`run-all.sh` re-runs everything; raw output in `results.txt`)
- **Repo at spike:** HEAD `afc7f45d65aa67fc97dbd3f37f6b179b7596b461`, working tree 2,514,615 bytes, `.git` 510K, 107 tracked files ≈ 788K

## Device snapshot at spike time (re-measured, not assumed)

| Resource | Measured |
|---|---|
| Disk | `230G total, 228G used, 1.9G avail, 100%` — exact start: **1,952,829,440 B free**; fluctuated 1.80–1.94 GB during the spike (other sessions writing concurrently) |
| RAM | 11,536 MB total; ~7,800 MB used at idle, **MemAvailable ~3,500–3,900 MB**; Swap 7,498 MB with ~3,600 MB already used (pre-existing pressure) |
| Tools | git 2.56.1, node v26.14.0, python 3.12.9, proot 5.1.107.104, proot-distro 5.11.0, docker client v1:24.0.6-ce (Termux port, 25 MB binary) — **no `podman`, no `/usr/bin/time`** |

Nothing >100 MB was downloaded or installed during this spike. The only
installed artifacts touched were the already-present proot alpine rootfs and
its local apk-index cache.

---

## Verdict summary

| Tier | Verdict **on this phone** | One-line reason |
|---|---|---|
| **Tier 0 — Worktree + per-agent HOME/env** | ✅ **GO** | Prototype passes 16/16 checks; 2 agents in parallel = 1.70× throughput for 1.26 MB disk and ~110 MB peak RSS |
| **Tier 1 — Shared proot rootfs** | 🟡 **CONDITIONAL GO** (defer) | Works (bind isolation proven, CPU overhead +3.7%), but syscall-heavy ops +111%, current rootfs is a bloated 1.8 GB desktop install missing git/node, and it buys reproducibility — **not** security — over Tier 0 |
| **Tier 2 — Real containers** | ❌ **NO-GO on phone** / ✅ **GO on future LAN host** | Daemon socket absent, user/mount namespaces unavailable to UID 10065, cgroup+SELinux unreadable, podman package absent, 1.9 GB disk; a 16 GB mini-PC can run 15 agents easily (sizing §Tier 2) |

**Recommended pool on the Moto G84: `max_parallel=2`** concurrent agents
(+1 gated slot for non-CPU tasks only). See "Recommended architecture".

---

## Tier 0 — Worktree + per-agent HOME/env (zero-install) — ✅ GO

### What was prototyped

`tier0-prototype.sh` + `mock-workload.sh` + `sampler.py` (the last because
`/usr/bin/time` does not exist here — peak RSS is measured by polling
`/proc` process trees every 0.1 s):

1. Temp root under `$TMPDIR` with two agent envs (`agent-a`=dev-agent,
   `agent-b`=qa-agent), each with own `HOME`, `XDG_CONFIG_HOME/CACHE/DATA`,
   mode-600 `env.sh` with a **distinct dummy token** (`SPIKE-DUMMY-TOKEN-…-NOT-REAL`),
   and a separate `git clone --local --no-hardlinks` of this repo at HEAD.
2. Each mock workload: env-print, per-agent `$HOME/.gitconfig` +
   `$HOME/.config/gh/hosts.yml`, branch `spike/<agent>` reset to base,
   python (6M arithmetic + 120k SHA-256) + node (6M BigInt) CPU work,
   commit in own clone.
3. Same workload run **sequentially** (A then B) and **in parallel** (A & B),
   then isolation checks, then temp root deleted (verified).

### Measured results (recorded run, `results-tier0.txt`)

| Metric | Sequential | Parallel |
|---|---|---|
| Agent A wall | 3.089 s | done at 3.613 s |
| Agent B wall | 3.065 s | done at 3.619 s |
| **Total wall** | **6.157 s** | **3.623 s** |
| **Speedup** | — | **1.699× (41.2% wall saved)**; per-agent stretch +17–18% under contention |
| Peak RSS (workload trees, sampler) | 62,324 KB (~61 MiB), 52 samples | 112,596 KB (~110 MiB), 25 samples |
| Min MemAvailable during phase | 3,848,600 KB | 3,882,020 KB |

Disk: whole spike root **1,255,137 B (1.20 MiB)** for both agents;
per agent ≈ 627,260 B (worktree 625,681 B, `.git` 298,744 B, HOME ~216 B).
(The `df` delta during the run was 3.5 MB — noisier than the spike's own
`du`, because other sessions write to this shared, 100%-full disk
concurrently; `du` of the spike root is the authoritative footprint.)

### Isolation checks — 16/16 PASS

- Clones at HEAD exactly (`afc7f45…`); env-print of each agent shows **only
  its own** dummy token and its own HOME/XDG dirs.
- Per-agent HOME markers and `.gitconfig` distinct; no cross-contamination.
- Branches `spike/agent-a` / `spike/agent-b` exist only in their own clone;
  commit hashes differ (`ef81c24…` vs `b757062…`), both parents = base SHA;
  worktrees clean after commit. **Branch collision is impossible by
  construction** (separate clones + per-agent branch names).
- **Cross-read test (stated plainly):** from agent-a's env, reading
  agent-b's HOME marker **succeeded** (`exit=0`). All processes share
  Android UID 10065, so Tier-0 isolation is **cooperative** (cwd/env/branch
  discipline), **not a security boundary** against a misbehaving agent.
  Mitigation is server-side: per-agent scoped tokens (§Credentials).
- Cleanup verified: spike root removed, disk recovered.

### Honest limits found by the prototype

1. **HEAD clones miss uncommitted work.** First run surfaced this directly:
   `scripts/github-app-token.js` is untracked (`git status` = `??`), so the
   HEAD clones did not contain it. A production launcher must clone a
   committed base (or snapshot the tree), never assume the dirty tree.
2. Speedup 1.70× (not 2×) for two CPU-bound agents: 2 big cores + cache/
   governor contention on this SoC. Real agents mostly wait on LLM/network
   calls, so realised concurrency benefit should be *better* than this
   CPU-bound mock, not worse.
3. Toolchain is host-coupled (Tier-0 node/python/git are whatever Termux
   has). Fine for trusted internal agents; not reproducible environments.

**Verdict: GO.** This is the correct near-term architecture on this phone.
Draft launcher design: `experiments/prototypes/agent-env-spike/LAUNCHER-DESIGN.md`
(`agent-env` inputs, env vars `HOME/XDG_*/WORKTREE/GH_TOKEN`, board-tied
queue with `max_parallel=2` and admission gates).

---

## Tier 1 — Shared proot rootfs — 🟡 CONDITIONAL GO (defer until disk/reproducibility need)

### What exists already (no download was needed or done)

- `proot-distro list` → one installed distro: **alpine** (proot 5.1.107.104).
- Base image metadata (local `manifest.json`): Alpine **3.24.2**, single OCI
  layer **4,187,659 B compressed**; dlcache already holds
  `alpine-aarch64-pd-v4.37.0.tar.xz` (3.4 MB) and two debian tarballs (34 MB
  each, not installed).
- **Caveat:** the *installed* alpine instance is bloated — **1.8 GB on disk,
  825 apk packages** (world: firefox, phosh desktop, gcc, gdb, …; same-session
  `du`: `usr/` 1.6 GB, `home/` 196 MB). It is also missing the agent toolchain:
  `git`, `node`, `bash` ABSENT in alpine (python3 3.14.8 present). Nobody
  should build Tier 1 on this instance as-is; a clean rootfs must be created
  (base tarball is already local — extraction ≈10 MB class, no network).
- Toolchain sizes from the **local apk index cache** (no network fetched):

  | Package | Download (S) | Installed (I) |
  |---|---|---|
  | git 2.54.0-r0 | 3,594,478 B | 7,328,696 B |
  | nodejs 24.18.1-r0 | 19,197,055 B | 51,398,016 B |
  | python3 3.14.8-r0 | 8,302,633 B | 26,131,043 B |
  | bash 5.3.9-r1 | 542,084 B | 3,563,731 B |
  | ca-certificates | 132,563 B | 321,635 B |

  Clean alpine + git + node (+deps) lands in the **tens-of-MB class installed**
  (<300 MB gate comfortably) — but the spike did **not** `apk add` anything:
  installing into the shared bloated rootfs on a 1.9 GB-free disk to answer a
  question Tier 0 already answers was not justified. Toolchain-in-proot
  execution is therefore *inferred* from python/startup measurements below,
  not directly measured. Flagged honestly.

### Measured overhead (medians of 3, `results-tier1.txt`)

| Benchmark | Native | proot | Delta |
|---|---|---|---|
| python3 CPU loop (3M arith) | 0.756 s | 0.784 s | **+3.7%** |
| python create 300 tiny files (syscall-heavy) | 0.072 s | 0.152 s | **2.11× (+111%)**, still only ~0.5 ms/file absolute |
| Startup (`python3 --version` + sh vs `git/node --version`) | 0.087 s | 0.050 s | proot startup ≈50 ms absolute — negligible |
| sh arithmetic loop | 0.808 s | 0.489 s | ⚠️ **invalid comparison** — Termux `sh` (bash) vs alpine busybox `ash` are different shells; do not quote as proot speedup |

Per-agent **bind-mount design proven**: one shared rootfs, parallel
`proot -b <agent-home>:/root -b <agent-workspace>:/workspace` runs wrote
their own `who.txt` correctly (0.051 s wall), nothing leaked into the shared
rootfs — and cross-read through another agent's bind **succeeded**, exactly
as expected: **proot under the same UID is a fake root (ptrace path
rewriting), not a sandbox.** An agent that wants host paths can simply call
host binaries. Tier 1 buys toolchain homogeneity/reproducibility (pinned
musl alpine + apk versions), not isolation.

Caveats for a future Tier-1 build: musl/glibc differences (native node
binaries won't run; use alpine's nodejs), proot needs `-w /` + clean `PATH`,
and git-heavy work (clones, status over many files) pays the ~2× syscall tax
— acceptable for this repo size, watch it for large repos.

**Verdict: CONDITIONAL GO, deferred.** Conditions: (1) disk freed (≥5 GB
free), (2) a *clean* rootfs rebuilt from the already-local alpine tarball
(not the 1.8 GB desktop instance), (3) a stated reproducibility requirement
Tier 0 cannot meet. Until then Tier 0 is strictly simpler for equal trust.

> **Parallel Tier-1b track (same spike dir, concurrent session):** a second
> spike measured crane-exported flattened rootfses under proot —
> alpine arm64 extracted **8.9 MB** (tar 8,942,080 B), debian-12-slim
> extracted **103 MB**, per-agent binds proven on both, alpine proot startup
> overhead **+20 ms**/invocation. Raw logs: `results-tier1b.txt`,
> `logs/`, and its own `feasibility-report.md` in
> `experiments/prototypes/agent-env-spike/`. Its numbers corroborate the
> verdicts above (clean alpine is ~9 MB, so condition (2) is cheap once
> disk allows) and explain this spike's disk fluctuations (two sessions
> shared the 100%-full disk). Tier-1b does not change any verdict: same-UID
> cooperative isolation, same syscall tax class.

---

## Tier 2 — Real containers — ❌ NO-GO on phone · ✅ GO on LAN host

### Evidence on this device (`results-tier2.txt`, installs nothing)

| Probe | Result |
|---|---|
| `docker --version` | Client v1:24.0.6-ce present (25 MB Termux-port binary) |
| `docker info` | **exit 1** — "Cannot connect to the Docker daemon at `…/var/run/docker.sock`"; socket absent |
| `dockerd` wrapper | Requires mounting tmpfs/cgroup2/cgroups under `/sys/fs/cgroup` (`mount … || exit 1`) before exec'ing the real daemon — needs privileges this UID does not have |
| `podman` | Binary absent; `pkg show podman` → "No packages found"; `pkg show docker` → virtual, apt candidate `(none)` |
| User namespace | `unshare --user` → **Invalid argument** (also with `--map-root-user`) |
| Mount namespace | `unshare --mount` → **Operation not permitted** |
| Capabilities | `CapEff: 0000000000000000`, `CapBnd: 0` for UID 10065 |
| cgroups | Per-app paths only (`/apps/uid_10065`); `/sys/fs/cgroup` → Permission denied |
| SELinux | Reading `/sys/fs/selinux/enforce` → Permission denied; `ls -Z` contexts show `?` (Android app domain confines Termux) |

Rootless Docker/Podman still need user namespaces (+ cgroup delegation) —
both are unavailable to an unrooted Android app UID, independent of Docker
upstream's own prerequisites
([docs.docker.com/engine/security/rootless](https://docs.docker.com/engine/security/rootless/)).
Binary presence ≠ daemon viability. **Real containers on the Moto G84 are
not a matter of installing a package; the kernel/Android policy boundary
blocks them.** (Any future claim otherwise must first show a successful
`unshare --user true`.)

### Sizing for a future LAN host (mini-PC, 16 GB RAM) — planning estimates

15 concurrent agents are comfortably feasible on a 16 GB mini-PC **if**
agents are mostly LLM-waiting (true for this system) and CPU-heavy bursts
are admission-capped:

| Component | Planning estimate |
|---|---|
| Host OS + container runtime | 1.0–1.5 GB |
| Idle agent container (alpine + node/git, harness waiting on network) | ~200–350 MB RSS each → 15 × ≈ **3.0–5.3 GB** |
| Active burst headroom (tests/builds, cap concurrent CPU-heavy agents at 4) | budget ~1 GB transient each |
| Per-container `--memory` cap | 1 GB hard cap (15 GB worst-case arithmetic is why the cap + CPU admission cap both exist; swap 8 GB as safety) |
| Disk | Layered images share base layers once (measured alpine base layer: 4.2 MB compressed; nodejs apk installed 51 MB). Per-agent writable layers grow only by diffs; put worktrees on bind mounts, not in layers. 15 agents ≈ tens of GB worst case with build caches — trivial on a mini-PC disk, impossible on this phone's 1.9 GB free |

**Verdict: NO-GO here; GO as the LAN-host target architecture** (phone
becomes control plane / board client only). Requires a Gate-2-style
hardware decision by the PO — out of spike scope, numbers above are the
input to that decision.

---

## Credentials angle (composes with live bot-per-role design, specs §12.6/SSOT)

- **Keys never enter agent envs.** App private keys stay in central custody
  `~/.config/autoai/github-apps/<agent>.pem` (chmod 600, PO-placed) under the
  launcher/parent HOME. Per-agent envs hold **only that agent's minted token**.
- **Parent mints, agent never mints.** At spawn the trusted parent runs
  `GH_TOKEN=$(node scripts/github-app-token.js --live --agent <role> --config … --repo …)`
  and injects the result into the child env. Verified helper behaviour
  (script source + spike dry-runs, `results-tier0.txt` lines 13–17):
  default `--dry-run` performs **no network** and prints JWT claims only
  (never JWT/token) — `UNSIGNED` with no key (the spike's case: exit 0);
  live mode requires app/installation IDs + key via flag or
  `AUTOAI_APP_KEY_<AGENT>`, signs RS256 (iat−60 s, 10 min JWT), POSTs
  `/app/installations/{id}/access_tokens`, writes **only the token to stdout**;
  failures exit 2 to stderr. Installation tokens live ~1 h ⇒ tasks >~50 min
  need parent re-mint + agent restart from the same worktree (design choice
  recorded in `LAUNCHER-DESIGN.md`).
- **Child env must scrub `AUTOAI_APP_KEY_*`** (and every other agent's token):
  spawn with a clean env, not inherited shell state. The spike's mock
  workload explicitly unsets key-path vars inside the child as defence in
  depth.
- **Tier-0 HOME override does hold per-agent `git`/`gh` config** — proven:
  `$HOME/.gitconfig` (per-agent user/email) and `$HOME/.config/gh/hosts.yml`
  are per-agent files. But `env.sh` mode 600 is hygiene only: same-UID
  cross-read succeeded in the spike. Real containment = per-agent,
  per-repo-scoped, expiring server-side tokens. Never dump full envs to logs
  (spike artifacts contain dummy tokens only, by design).

---

## Recommended architecture + pool size on the Moto G84

**Ship Tier 0 now. `max_parallel=2`.** Queue everything else.

```
board ready tasks ──► launcher (trusted parent HOME, holds keys)
                        │  admission gates: MemAvailable>2GB · disk gate · no dup task
                        ├─ slot 1 ─► env/agent-a {HOME,XDG,clone@HEAD,branch,GH_TOKEN_a} ─► agent(dev)
                        ├─ slot 2 ─► env/agent-b {HOME,XDG,clone@HEAD,branch,GH_TOKEN_b} ─► agent(qa)
                        └─ queue ──► (starts when a slot frees; 3rd slot only for
                                      non-CPU tasks passing all gates)
merge orchestrator (separate track): fetch spike/* branch per task → merge 1-by-1 → Tech Lead on conflict
```

Why 2, honestly (not 3, not 15):

- **RAM:** MemAvailable is ~3.5–3.9 GB at rest with swap already 3.6 GB used.
  Mock trees peaked at 110 MB for 2, but real agent+harness+test children
  are several-hundred-MB class each; 2 leaves headroom for the host/OpenCode
  process itself (a long-running `node …github-project-sync` child was
  visible in `ps` during the spike — this device is shared and loaded).
  Android's low-memory killer / phantom-process limits are an unmeasured
  risk at higher counts.
- **CPU/thermal:** only 2 big cores; two CPU-bound mocks already stretched
  +17% each for 1.70× total. A 3rd CPU-bound agent buys little throughput
  and pays in heat/battery. Real agents are mostly LLM-waiting, so 2 slots
  still overlapping bursts is the sweet spot; CPU-heavy phases queue.
- **Disk is today's binding constraint, not RAM:** 1.8–1.9 GB free (100%)
  fluctuates with other sessions. This spike's repo costs 0.63 MB/agent,
  but real target repos + `node_modules` can be 100× that. Admission gate:
  spawn only if free disk > max(2 GB, 3× expected workspace), and clean
  worktrees after merge. **Until disk is freed, large-repo tasks must wait
  regardless of pool size.**
- 3rd slot: allowed only for non-CPU tasks (docs/review/read-only research)
  and only when all gates pass. `max_parallel` remains a launcher config,
  raised only with measurements (peak RSS sampler from this spike is the
  template).

## Migration path

1. **Tier 0 on phone (now, GO):** productionise `LAUNCHER-DESIGN.md` as the
   DevOps track's `agent-env` launcher; board-tied queue, pool=2, parent-minted
   per-agent tokens, merge orchestrator as separate task. Prerequisite
   hygiene: commit the base tree (HEAD clones miss untracked files — proven),
   free disk.
2. **Tier 1 proot (conditional, later):** only if pinned-toolchain
   reproducibility becomes a requirement. Build clean alpine from the
   already-local tarball + `apk add git nodejs python3` (tens of MB, needs
   disk freed), reuse the proven bind-mount design, accept ~2× syscall tax.
   Do not reuse the current 1.8 GB desktop rootfs.
3. **Tier 2 LAN (future, PO hardware decision):** mini-PC 16 GB runs all 15
   agent containers (sizing above); phone keeps board/coordination role.
   Same launcher interface (`HOME/XDG/WORKTREE/GH_TOKEN` → container env +
   binds) — Tier progression changes the sandbox, not the task contract.

## Risks

| Risk | Tier(s) | Mitigation |
|---|---|---|
| Same-UID cooperative isolation only; rogue agent reads sibling env/HOME (proven cross-read) | 0, 1 | Per-agent scoped expiring tokens; clean-env spawn; treat agents as trusted code; Tier 2 LAN for real sandboxing |
| Disk 100% (~1.9 GB free, fluctuating ±150 MB from concurrent writers) | all on phone | Admission disk gate; per-task quota; delete worktrees post-merge; free space before real repos |
| RAM/swap pressure + Android LMK/phantom killer may reap children | 0, 1 | Pool=2, MemAvailable gate, sampler-based caps; measure killer behaviour in production track |
| Thermal throttling / battery drain from sustained parallel bursts | 0, 1 | Pool=2, CPU-task admission cap, queue; spike measured +17% stretch at 2 CPU agents |
| HEAD clone misses uncommitted/untracked files (proven: token helper) | 0, 1 | Require committed base SHA; launcher refuses dirty source |
| Token leakage via env dumps/logs (1 h tokens in env) | 0, 1, 2 | Redacted env-print only; scrub `AUTOAI_APP_KEY_*`; keys only in parent custody |
| proot syscall tax (~2× file ops) + musl toolchain caveats | 1 | Benchmark per-repo before adopting; alpine-native packages only |
| Re-queued task branch collision | 0, 1 | Branch = task+role+slot+attempt (design); proven collision-free construction in spike |

## Artifacts & reproducibility

- Prototype: `experiments/prototypes/agent-env-spike/` — `run-all.sh`
  (Tier0→Tier1→Tier2), `results.txt` + per-tier raw files, copied-out
  `env-print-agent-*.txt` / `workload-output-agent-*.txt` (dummy tokens),
  `LAUNCHER-DESIGN.md`, `README.md`.
- No production code changed; no board/GitHub edits; no installs; temp
  roots cleaned (verified in Tier-0/Tier-1 output).
- Next actions for CEO: (1) approve Tier-0 launcher as DevOps-track task
  with `max_parallel=2`; (2) PO disk-freeing decision (blocks real-repo
  parallelism today); (3) decide whether Tier-2 LAN mini-PC enters roadmap
  (sizing herein); (4) merge-orchestrator spec as its own task.

---

## Implementation (Cycle 2, 2026-12-11) — production Tier-0 launcher

CEO decision executed: Tier 0 is now production code, following
`LAUNCHER-DESIGN.md` as adapted by the Cycle-2 instruction.

- **Launcher:** `scripts/agent-env.sh` (framework-shippable bash; deps: git,
  node for mint/SSOT-parse, flock, df, tee, realpath — no new deps).
  - `agent-env.sh run <agent-id> <task-id> [--source DIR] [--base REF]
    [--no-token] [--dry-run] -- <cmd...>`
  - `agent-env.sh cleanup <agent-id> <task-id> | --all | --all-stale [--dry-run]`
  - Env root `${AUTOAI_AGENT_ENV_ROOT:-$HOME/.autoai/agent-envs}` (never
    inside the source repo — refused exit 2). Per-task dir
    `<agent-id>--<task-id>/` = {`home/`, `xdg-config/`, `xdg-cache/`,
    `xdg-data/`, `worktree/`, `logs/cmd.log`, `env.sh` (mode 600, env NAMES
    only — token values are never written to disk)}.
  - Worktree: `git worktree add -b agent/<agent-id>/<task-id>` from the
    source repo at a ref that must resolve to a commit (`--base`, default
    `HEAD`); non-git source refused exit 6. Child cwd = worktree.
  - Child env spawned via `env -i` (scrubbed by construction): HOME/XDG_*,
    `AUTOAI_AGENT_ID/TASK_ID/ROLE/BRANCH/BASE_SHA`, `WORKTREE`,
    GIT_AUTHOR/COMMITTER identity, inherited PATH (+TERM/LANG/LC_ALL/TZ).
    Parent `AUTOAI_APP_KEY_*`, every `*_TOKEN`, and parent `GH_TOKEN` never
    reach the child.
  - Token (default): pre-flight SSOT check
    (`<source>/.agile_system/github-project.json`, `status == verified`,
    else exit 2 "not registered — see github-apps-status" **before** creating
    anything), then mint LAST via `node github-app-token.js --live` (helper
    resolved launcher-dir first, then `<source>/scripts/`) and export only
    that agent's 1 h `GH_TOKEN` into the child env. Mint failure removes the
    partial env, spawns nothing, exits 2. `--no-token` skips mint+registration
    (mock/local runs; child gets no `GH_TOKEN`).
  - **Pool:** flock semaphore, `max_parallel=2` HARD; a 3rd concurrent run is
    refused **exit 3** "pool full" (queue semantics = caller retries; no
    blocking, no gated 3rd slot). Env retained after exit for inspection;
    slot released when the child exits. Child fd 9 closed in the child so
    daemons cannot inherit the lock.
  - **Disk gate:** refuse a new env (exit 5) when free space on the env-root
    filesystem < `${AUTOAI_AGENT_ENV_MIN_FREE_MB:-1536}` MiB (1.5 GiB).
  - Timeout passthrough: `AUTOAI_AGENT_ENV_TIMEOUT_S` wraps the child in
    coreutils `timeout` (124 propagated). Child exit codes propagate
    verbatim; output is `tee`'d to `logs/cmd.log`. Exit-code table
    (2 usage/not-registered, 3 pool, 4 exists, 5 disk, 6 source/base) is in
    the script header.
  - Cleanup: `git worktree remove --force` + prune, then env dir removed;
    the branch `agent/<agent-id>/<task-id>` intentionally **survives** in
    the source repo for the merge orchestrator. Single cleanup is
    idempotent (missing dir → exit 0). `--all-stale` removes dirs older than
    `AUTOAI_AGENT_ENV_STALE_DAYS` (default 7); both `--all*` modes refuse
    exit 3 while any pool slot is held.
- **Test:** `scripts/test/agent-env-test.sh` — temp fixture git repo +
  minimal SSOT; **49/49 checks PASS**: dry-run zero side effects; sequential
  total **4895 ms** vs parallel **2453 ms** (sleep-2 mocks; slots held → 3rd
  run refused exit 3, no env created); isolation (own HOME marker/branch/
  worktree file, distinct commits parented on base, clean worktrees);
  scrub (poisoned parent `AUTOAI_APP_KEY_FAKE`/`GH_TOKEN`/`*_TOKEN` absent
  from child env-print, `env.sh`, and `cmd.log`; no `GH_TOKEN` under
  `--no-token`); existing-env exit 4; child exit 7 propagated; unregistered
  (`qa-agent` not_registered) + unknown agents refused exit 2 instantly (no
  mint/network); env-root-in-repo exit 2; disk gate exit 5; traversal exit 2;
  non-git/bad-base exit 6; cleanup + branch retention + `--all-stale`.
  Live mint NOT exercised in tests (already pilot-proven; helper `--dry-run`
  prints claims only, never a token).
- **Suites:** new suite green. Of the 9 pre-existing JS suites, 7 green;
  `github-app-token-test.js` and `github-apps-status-test.js` are RED at
  Cycle-2 integration time **only** on their hardcoded exactly-15 assertions
  against the roster track's already-applied 14-agent matrix
  (security/agentops in, cpo/cso/ml out) — roster-owned files, for the
  roster track/CEO integration cycle (this launcher touches none of them;
  `check-updates.sh` whitelist and `install.sh` lists likewise untouched
  per instruction).

### Deviations from LAUNCHER-DESIGN.md (all per Cycle-2 instruction unless noted)

1. **Branch** `agent/<agent-id>/<task-id>` (design: `spike/<task>/<role>`
   +slot/attempt). No attempt suffix: re-running the same agent+task is
   refused exit 4 until `cleanup` — retries are explicit.
2. **Worktree, not clone:** `git worktree add` (CEO) instead of the spike's
   `git clone --local`. Consequence: all worktrees share the source `.git`
   refs, so sibling branches are *visible* in each worktree (isolation =
   checked-out branch/HEAD/files/env, same-UID cooperative as before);
   benefit: near-zero copy cost and the merge orchestrator fetches the
   retained branch directly from the source repo.
3. **Pool hard-refuse:** exit 3 on the 3rd run (design allowed a gated
   non-CPU 3rd slot). Queue = caller retries; `max_parallel=2` is not
   overridable in v1.
4. **Disk gate 1.5 GiB** via `AUTOAI_AGENT_ENV_MIN_FREE_MB` (design:
   `max(2 GB, 3×workspace)` + MemAvailable admission). The MemAvailable
   gate is **not** implemented in v1 (recorded deviation).
5. **Dirty source warns, does not refuse** (design suggested refusing):
   the worktree is created from the committed ref only, so uncommitted work
   is excluded by construction (the spike's Risk-1 failure mode cannot
   leak into the env).
6. **Helper resolution order:** `<launcher-dir>/github-app-token.js` first
   (framework-installed layout), then `<source>/scripts/…`; the SSOT config
   always comes from the source repo. Git identity seeded into child HOME
   as `<agent> (AutoAi)` / `<agent>@autoai.invalid`
   (`AUTOAI_AGENT_GIT_EMAIL` override; machine-account noreply per §12.6
   is not yet in the SSOT).
7. **`cleanup --all`/`--all-stale` implemented** (design left stale
   undefined): mtime-based, default 7 days, pool-busy refusal exit 3.
8. Shebang follows the repo's Termux convention
   (`#!/data/data/com.termux/files/usr/bin/bash`, like every sibling
   script) — invoke as `bash scripts/agent-env.sh …` off-device.
9. **Cycle-3 smoke fixes (2026-12-11):** mint stderr temp moved from a
   hardcoded system-temp path (unwritable on Termux) to env-root-local
   `mktemp $ENV_ROOT/.tmp/agent-env-mint.XXXXXX.err` (dir 700, file 600,
   removed on every path; regression-asserted in the test suite, now
   51/51). Live smoke then exposed the helper's `--repo` pre-step
   (`GET /repos/<slug>` with a bare App JWT → HTTP 401; probe-verified
   `GET /app` 200 + `POST …/access_tokens` 201 with the same JWT), so the
   launcher now passes `--installation-id` from the SSOT instead: live
   smoke `GH_TOKEN_PRESENT=yes`, `repos_total=1`, token `exp` ≈ +60 min,
   cleanup/branch-delete/pool-free all verified, no mint temp leftovers.
