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
