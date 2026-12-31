# Scoring definitions

Server X01 AVG is three times completed visit points divided by darts thrown. F9 includes complete visits inside the first nine darts. A 180 increments only maxima, 140–179 only big, and 100–139 only tons. Aggregate finishes retain their declared double flag. Checkout attempts on individual darts use the existing Swift double attempt threshold of 50. Unmeasured fields should be omitted. The X01 overview and the advanced report use separate datasets.

The controller overview reads the last 100 completed web X01 matches. It filters by exact display name. The average is weighted by darts thrown. Players sharing a name are grouped together. Imported Apple data, practice branches, mirrors and alternate modes are excluded.

## Advanced report

Open **MiniHub statistika** in Apple settings or **All modes · Napredna statistika** in the web controller. The read-only GET /api/v1/statistics/modes endpoint accepts days of 0 (all), 7, 30, 90 or 365. The workspace query includes completed web games without a source tag and the latest nondeleted matches and modeResults. TV mirrors and practice forks do not enter the report. A profile UUID groups renamed players. Without an ID the exact name is used, so guests sharing a name can be combined. Web players recorded by name remain separate from linked profiles. No historical migration occurs.

| Category | Measurements |
|---|---|
| X01 | Dart-weighted recorded average, highest visit and checkout, mean reported F9 and checkout percentage, scoring bands |
| Cricket | Marks, dart-weighted MPR and per-game MPR |
| Highscore | Best and mean round and score |
| Shanghai | Finishes, triples and scores |
| Killer | Eliminations, lives lost and fastest Killer |
| Around the Clock | Fewest and mean darts |
| Bob’s 27 | Best and mean score, doubles |
| Checkout Practice | Success percentage and highest successful target |
| Kup | Placement and finals |
| Kup duel | Win percentage and losses |

The report uses the last 20 measured values in chronological order. With ten measurements the difference compares the last five against the prior five. Lower values are better for placement and darts to finish. Target ratios use intended targets when recorded, otherwise the recorded field counters. A checkout target represents a finish total. Win streaks are within the selected period. Source data can omit metrics. Large workspace performance and a complete shot-by-shot heatmap remain unverified.

## Hit maps

In an X01 report select All, Single, Double or Triple. Web colors are scaled to the most frequent visible bed. Apple users can select a segment on the board. Both single regions share one count. Darts recorded as misses contribute to recorded coverage and the unfiltered total. There is no measured radial position or Cartesian impact coordinate. A visit total provides no bed information. Face values include bust darts and may exceed credited points.

The heat object uses decimal keys equal to four times the segment plus the ring multiplier. Misses normalize to key 1. Outer and inner bull are 101 and 102. Optional keys are absent when there is no evidence. X01 reports aggregate imported analytics.hits and individual web darts. For completed web matches predating heatVersion, a read-only recursive query follows the surviving head chain and excludes undone moves. This can add a query per legacy game. Existing history is never rewritten. Live games already open during upgrade may have partial counts until the report is rebuilt after completion.

The target matrix shows hits and attempts for other modes where supplied. Each tile displays a whole percentage rounded down. Red is below 40 percent, amber is 40 to below 70 percent and green starts at 70 percent. These are display thresholds. Checkout Practice targets can be totals up to 170. They are not individual beds.

## In-game statistics

Use the chart button during play. Live shows the current counters without writing a result. History lists finished entries for the current mode, including guests. Career uses a saved profile. The additional-mode dashboards support the latest ten results, 30 or 90 days, or all time. Opponent filters include shared multiplayer matches. Head-to-head totals and record comparisons only include two-player matches. Cup duels have their own history.

The existing X01 statistics calculations remain separate. Highscore stores visit totals only. The Cricket hit distribution counts actual fields, and the accuracy grid only uses declared aims. Killer attack accuracy counts darts thrown after attaining Killer status that removed an opponent’s life. Around the Clock elapsed seconds measure wall time from creating the round, including pauses. The optional closedFields, attacks, attackHits and elapsedSeconds counters are absent on older records. No historical backfill is required.

For a new mode, register a MatchMode, supply a GameModeStatisticsProvider to modeStats, and define the historical metrics, trend and target semantics in ModeSummary. Extend the MiniHub frame and TV renderer when the mode needs its own display. No profile identifiers are included in TVPerformance.

The TV Statistics display setting shows current counters. Completed competitive rounds show final counters when a winner frame is received. Older clients without performance data retain the standard scoreboard.
