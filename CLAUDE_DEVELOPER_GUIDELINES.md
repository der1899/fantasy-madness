# Working with Claude on Fantasy Madness

Guidance for the **developer** working with Claude (an AI coding agent) on this
project. `CLAUDE.md` holds the rules Claude follows; this file is for the person.
It's based on what worked, and what didn't, while building steps 1–5.

## The workflow that works

1. **Plan before code.** For anything bigger than a small fix, ask for a plan
   first: the slices, the files touched, and numbered questions for you.
2. **Answer by number.** "1. Agreed 2. Option A 3. Note for later" is the
   fastest way to settle decisions with nothing lost.
3. **Build in slices.** Each slice is small enough to review in one sitting
   and ends with tests passing and a summary for you.
4. **Review, then approve.** Claude never commits or pushes without your
   approval (see `CLAUDE.md`). Approval for one slice doesn't carry to the next.
5. **Park ideas instead of expanding scope.** "Add it to Future Ideas" keeps a
   slice focused without losing the thought (`docs/Future_Ideas.md`).

## Habits that make reviews better

- **Use the app before approving a slice.** Ten minutes in the simulator
  catches what neither of you will see in a summary. The most valuable
  feedback in this project (human names, positions on picks, the league
  switcher title) came from hands-on use.
- **Ask "what's riskiest here?"** on slices that touch shared API types
  (`Packages/FantasyCore/Sources/FantasyCore/API`), the Xcode project file, the
  database, or the rules. Claude will point you to the parts worth reading.
- **Ask for evidence.** "Show me the test run" or "show me a screenshot" is
  always fair. Claude verifies its work, but it has occasionally reported
  something as done before checking. Asking for proof catches that early.
- **Send screenshots of problems.** Claude can read images; a screenshot is
  often faster and clearer than describing a layout issue.
- **Ask for a test with every bug fix**, so the bug can't come back silently.

## Communicating

- **Say what's running on your machine**, e.g. "my server is running on
  8080" or "I just restarted it." Claude runs its own check servers on other
  ports (see `CLAUDE.md`), but a heads-up prevents surprises. Once, a check
  sent requests to the developer's own server and database by mistake; that's
  why the rule exists.
- **Give short messages one sentence of context.** "Sure, use made-up school
  names too" is clearer than "sure lets update the school names."
- **Rules questions are yours.** Claude asks instead of inventing game rules.
  When a rule changes, `docs/RULES.md` changes in the same commit.
- **Interrupt freely.** A message while Claude is working ("wait", "what's
  the status?") is read after its current step, and it stops to answer.

## Sessions and handoffs

- **Start a fresh session  (or new conversation) for each new batch of priorities.** Long sessions
  get summarized and lose detail. `CLAUDE.md`, the docs, and git history carry
  everything that matters between sessions.
  - How to start one well: open with a line or two of context, like:
"New priorities for Fantasy Madness: [your list]. Read CLAUDE.md and docs/Future_Ideas.md first, then propose a plan."
  - If you stopped mid-work, add "check for a handoff note."
  - Your new priorities are a natural point to start one
- **Ask for a handoff when you stop mid-work** ("I'm logging off; save what
  you need"). Claude writes a note with what's done, what's uncommitted, and
  the exact next step, then stops any servers it started. There is no standing
  handoff note: when nothing is in progress, the repo is the handoff.
- **Durable lessons go in `CLAUDE.md`**, not in chat. If you correct
  Claude about how to work ("never touch my server", "always scroll in UI
  tests"), ask it to add the rule so future sessions follow it too.

## Things worth asking Claude for

- **"Explain this file / flow to me."** Useful for learning the codebase,
  such as how a pick travels from the app to the server and back over websockets.
- **A second-pass review** of a slice before you approve it, focused on bugs
  rather than style.
- **Automatic tests on GitHub (CI)**, so FantasyCore and server tests run on
  every push. Not set up yet; a good early priority.
- **Estimates and trade-offs.** "What's the simplest version of this?" and
  "what would you cut?" keep features small.

## Where things live

| What | Where |
| --- | --- |
| Rules Claude follows | `CLAUDE.md` |
| Game rules | `docs/RULES.md` |
| System design | `docs/System_Architecture.md` |
| Decision history | `docs/QandA.md` |
| Ideas for later | `docs/Future_Ideas.md` |
| How to run and test everything | `README.md` |
