# Target Audiences

> Owned by: CMO — draft v1, pending market validation (O3-KR3)

## Ideal Customer Profiles (ICPs)

1. **Solo founder / indie hacker** — one person building a product with AI coding agents
   (Cursor, Claude Code, Codex, opencode). Pain: no process, no product discipline, scope
   creep, "death by 1000 agent prompts". Wants a turnkey org that just runs.
2. **Bootstrapper / micro-SaaS operator** — has revenue, needs a repeatable build→release→
   feedback loop while they focus on sales. Pain: hiring a real team is unaffordable; manual
   automation (n8n/Zapier) doesn't think, it just wires.
3. **AI-agent power user on mobile** — runs agents from a phone/tablet (Termux, Android
   browsers). Pain: most agent dashboards are desktop-only (File System API, `showDirectoryPicker`);
   wants a Control Tower that works in Chrome on Android with zero clicks.
4. **Agency / consultant** — ships client MVPs; wants a repeatable "company in a box" to
   attach to each client repo. Pain: inconsistent delivery process across projects.

## Personas

### "Tania the Indie Hacker" — solo founder (primary)
- 30s, technical, 1 product, 1 helper AI agent.
- **Job to be done:** "Run my startup like a real company without hiring one."
- **Pain points:** no roadmap, no QA, no one to review my own code, feedback lost in chat.
- **Why AutoAiStartup:** 15 specialized agents + Scrum Master state machine = process
  without a team; 4 human gates keep her in control; installs into her existing CLI agent.

### "Marco the Mobile-First Builder"
- Runs everything from a Moto-class Android device; builds in Termux.
- **Job to be done:** "See and steer my pipeline from my pocket."
- **Pain points:** desktop-only dashboards; broken on mobile browsers.
- **Why AutoAiStartup:** Android-first HTTP dashboard, zero-click ceremonies, resume-after-
  interruption — built and validated on the founder's own device.

### "Dana the Agency Lead"
- Ships MVPs for clients; needs repeatability and a paper trail.
- **Job to be done:** "Give every client engagement a real SDLC."
- **Why AutoAiStartup:** one `install.sh` per client repo; deterministic board states;
  feedback intake → dev → review → deploy → close, auditable end-to-end.

## Market Sizing Note
- Pre-launch: 1 active user (founder, Moto G84). ICP segments above are hypotheses to be
  validated via feedback-ingest after first public release. Do not quote TAM figures yet.
