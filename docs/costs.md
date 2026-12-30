# What Lyreboard costs to run

Updated 2026-12-29. The prices are list prices in USD. Per-call costs are **measured** on prod from the `agent_calls` table (`/usage`), not estimated.

## Where money is spent

| Service | What uses it | Price |
|---|---|---|
| **Claude Haiku 5.5** | Margin *notice* (each finished line); *spelling* (each finished paragraph) | $0.10 / M input, $0.50 / M output |
| **Claude Sonnet 5.6** | *Think* (`Q?`, up to 4 tool turns, medium effort); *Research* (web lookups); *Read list* (a photo of a list) | $2 / M input, $10 / M output |
| **Web search** | *Research* only | $10 per 1,000 searches, plus result text as input |
| **Fly Sprites** | The app, SQLite and pictures | CPU $0.0385/CPU-hour; memory $0.021875/GB-hour; storage $0.50/GB-month awake, $0.02 asleep. **Compute is billed only while awake.** |
| **MCP server** | Agents calling Lyreboard's tools | No Claude cost: the agent's own model runs on its side |

Claude calls go through the Fly Sprites **Anthropic connector**, which holds an API key scoped to a dedicated *Lyreboard* workspace in the Claude Console. That workspace has a **$50/month spend limit**, and the org has the same limit. That's the hard guarantee, whatever the code does.

## Cost per call (measured)

| Agent | Model | Per call |
|---|---|---|
| Notice, spelling | Haiku 5.5 | about $0.0002 |
| Think (`Q?`) | Sonnet 5.6 | **about $0.008** (one question was about 2 model calls; 3 questions came to $0.025) |
| Research | Sonnet 5.6 + search | **$0.04–0.06** (about 14k input tokens, mostly search results) |
| Read list | Sonnet 5.6 | about $0.004 (estimated: one photo at about 1,500 input tokens) |

Sonnet 5.6 came out about 15% cheaper than 5.5 on Think and about 25% cheaper on Research, because it reads fewer tokens to get to an answer.

## The guards in the app

- **Per-task daily dollar ceilings** across everyone except the owner: notice $0.50, spelling $0.50, think $2, research $2, read list $1. **Worst demo day: about $6.**
- **Per-visitor and overall daily counts** on top of that, so no one visitor uses up the day.
- **An owner seatbelt:** $5 a day, against a bug that loops.
- At a limit, the feature rests and says why in plain words ("Sorry friend, Lyreboard's a bit too popular…"), a "Features reduced" banner shows, and it's all back at midnight UTC.
- Every model call is recorded with its tokens, searches and cost; the owner sees the totals on `/usage`.

## What that adds up to

| | Per day | Per month |
|---|---|---|
| You writing heavily (200 lines, 10 `Q?`, 5 lookups) | about $0.40 | $5–12 |
| The demo, realistic (20–100 visitors) | $0.20–1 | $5–30 |
| The demo, saturated every day (all ceilings hit) | about $6 | about $180, but the $50 workspace limit stops it first |
| Fly Sprite (awake around the clock) | about $0.18 | $5–6 |

A spike of 1,000 people at once costs about $0.12 an hour in compute, so compute won't balloon; one sprite slows down before it gets expensive. Claude spending is capped per task, per day and per month.

**Bottom line:** about **$10–40 a month** at hackathon scale, with a hard stop at $50 for Claude.

## Not doing: open sign-ups
Lyreboard is a personal agent with a demo sandbox for anyone curious. There are no accounts for other people, so there's no per-user cost to plan for.
