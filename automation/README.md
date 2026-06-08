# HOBL Daily Automation

A thin scheduler that re-submits HOBLweb plans on a daily cadence, fully unattended.
The actual workload execution, queueing, retries and dashboards stay in HOBLweb —
this layer only **presses Submit at the right time**.

## How it works

You create a "template" plan **once** in the HOBLweb UI (Plans → New Plan → pick a
profile + scenarios → Submit). Note the resulting **PlanID** from the URL, e.g.
`http://localhost/plan/Create?PlanID=24` → PlanID `24`.

Add that PlanID to `schedule.config.json` with a `runsPerDay` value. Then each
day at the registered trigger time, [`daily_run.ps1`](daily_run.ps1):

1. Reads the template plan's content from HOBLweb (`POST /plan/PlanContentByID`)
2. Sets `Meta.AutoResubmit = runsPerDay - 1` on the first scenario
3. POSTs that content back as a **brand-new plan** (`POST /plan/Create`, the same
   call HOBLweb's UI makes when you click Submit)

HOBLweb then runs the new plan, and at the end of each cycle re-queues itself
until `AutoResubmit` reaches zero — so `runsPerDay = 3` produces 3 full cycles.

The original template plan is never modified; each submission is a fresh row in
HOBLweb's plan list.

## Required: HOBLweb Poke task

HOBLweb's queue only advances when something pokes its `/plan/Poke` endpoint.
Install once, as administrator:

```cmd
schtasks /create /ru system /sc minute /mo 1 /tn "HOBLweb Poke" ^
  /tr "cmd.exe /C curl http://%COMPUTERNAME%/plan/Poke" /f
```

`daily_run.ps1` refuses to run if this task is missing.

## Files

| File | Role |
|---|---|
| [schedule.config.json](schedule.config.json) | Declarative job list. Edit to add DUTs / change cadence. |
| [daily_run.ps1](daily_run.ps1)               | Orchestrator. Fired by Task Scheduler. |
| [lib/submit.ps1](lib/submit.ps1)             | HOBLweb API helpers (read plans, submit, retry). |
| [lib/monitor.ps1](lib/monitor.ps1)           | Post-submit live progress monitor (`Invoke-HoblMonitor`). |
| [register_schedule.ps1](register_schedule.ps1) | One-time: registers the Windows scheduled task as SYSTEM. |

## Quick start

```cmd
:: 1. Create your template plan in HOBLweb UI; note its PlanID.
::    Open http://localhost/, click Plans, build the plan, Submit.

:: 2. Edit schedule.config.json and set planId / runsPerDay.

:: 3. Smoke-test by hand:
powershell -ExecutionPolicy Bypass -File c:\hobl\automation\daily_run.ps1

:: 4. Register the daily trigger (ELEVATED PowerShell):
powershell -ExecutionPolicy Bypass -File c:\hobl\automation\register_schedule.ps1

::    To register at a different time of day (default 00:00), pass -Time HH:MM:
powershell -ExecutionPolicy Bypass -File c:\hobl\automation\register_schedule.ps1 -Time "02:30"

:: 5. Force-fire the registered task immediately (best end-to-end test):
schtasks /run /tn "HOBL Daily Automation"

:: 6. Inspect / disable / remove
schtasks /query  /tn "HOBL Daily Automation" /v /fo list
schtasks /change /tn "HOBL Daily Automation" /disable
schtasks /delete /tn "HOBL Daily Automation" /f
```

## Adding a DUT

Append a block to `jobs[]` in `schedule.config.json`:

```json
{
    "name":       "Lunarlake02_full",
    "planId":     31,
    "runsPerDay": 3,
    "enabled":    true
}
```

No script changes. The next scheduled (or manual) run picks it up.

## Changing the trigger time

Re-run `register_schedule.ps1` with `-Time HH:MM` (default `00:00`):

```powershell
.\register_schedule.ps1 -Time "02:30"
```

## Config reference (`schedule.config.json`)

| Field | Default | Meaning |
|---|---|---|
| `hoblwebBaseUrl`    | `http://localhost` | HOBLweb root URL. |
| `logDir`            | `<scriptDrive>\hobl_results\_automation_logs` | Log + lock-file directory. Empty string = use the default (the drive `daily_run.ps1` lives on, per HOBL's `$scriptDrive` convention). |
| `logRetentionDays`  | `30` | Daily logs older than this are deleted at end of run. `0` = never delete. |
| `overlap`           | `"skip"` | If a previous day's plan for the same profile is still `Active`, skip submission. (Only `skip` is implemented today.) |
| `submit.timeoutSec` | `30` | Per-HTTP-call timeout. |
| `submit.maxAttempts`| `5`  | Max attempts per HOBLweb call before giving up. 4xx errors are NOT retried. |
| `submit.backoffSec` | `[5, 15, 60, 180, 600]` | Wait between retries (seconds), indexed by attempt-1. |
| `monitor.enabled`   | `true` | After submit, stay attached and poll HOBLweb until the chain finishes. Set `false` for fire-and-forget. |
| `monitor.intervalSec` | `45` | Poll cadence in seconds. |
| `monitor.maxHours`  | `8` | Hard cap on monitor lifetime; logs a `WARN` and detaches if exceeded. |
| `jobs[].name`       | required | Free-text label used in logs. |
| `jobs[].planId`     | required | PlanID of the template plan in HOBLweb. |
| `jobs[].runsPerDay` | required | `1` = single run; `N` sets `AutoResubmit = N-1`. |
| `jobs[].enabled`    | required | Set `false` to pause without removing. |

## Logs

`daily_run.ps1` writes one log per **calendar day** at
`<logDir>\YYYYMMDD_daily.log` (UTF-8, append). A 3x/day schedule produces a
single grep-able file per day.

Each invocation is stamped with a `runId=YYYYMMDD-HHmmss` so multiple runs in
the same daily file can be told apart. Per-job lines record the template's
scenario names and the submit elapsed time, e.g.

```
2026-06-01 00:00:01 === run start id=20260601-000001; config=...; log=... ===
2026-06-01 00:00:02 >>> Job 'cadmus_intern_teams2' planId=30 runsPerDay=3
2026-06-01 00:00:02     template: profile=cadmus name=intern_teams2.ps1 state=Complete
2026-06-01 00:00:02     rows=4; set Seq[0].Meta.AutoResubmit=2
2026-06-01 00:00:02     scenarios: charge_off, teams2_3x3_audio, teams2_3x3_video, charge_on
2026-06-01 00:00:03     submit OK; elapsed=0.42s; redirect=/plan/Plans
2026-06-01 00:00:04     verified: new PlanID=31 state=Pending AutoResubmit=True
```

Per-scenario workload logs are written by HOBL itself into the usual
`<scriptDrive>\hobl_results\` folders — this layer doesn't duplicate them.

### Live progress monitor

When `monitor.enabled = true` (default), `daily_run.ps1` does **not** exit after
submitting. It polls HOBLweb every `monitor.intervalSec` seconds (default 45s)
and writes one line per active chain showing the current PlanID, cycle index,
plan state, **phase** (`prep` / `scenario` / `teardown` / `queued` / `done`),
and the row that's currently executing:

```
2026-06-02 00:21:57     verified: new PlanID=1042 state=Active AutoResubmit=True
--- monitor: tracking 1 chain(s); intervalSec=45; maxHours=8 ---
2026-06-02 00:22:42     [Pantherlake08_intern_teams2] PlanID=1042 cycle=1/3 state=Active phase=prep
2026-06-02 00:30:12     [Pantherlake08_intern_teams2] PlanID=1042 cycle=1/3 state=Active phase=scenario scenario=charge_off status=Running
2026-06-02 00:34:12     [Pantherlake08_intern_teams2] PlanID=1042 cycle=1/3 state=Active phase=scenario scenario=teams2_3x3_audio status=Running
...
2026-06-02 01:15:30     [Pantherlake08_intern_teams2] PlanID=1043 cycle=2/3 state=Active phase=prep
...
2026-06-02 02:48:00     [Pantherlake08_intern_teams2] PlanID=1044 cycle=3/3 state=Complete phase=done
2026-06-02 02:48:00     [Pantherlake08_intern_teams2] chain complete: 3/3 cycles, last PlanID=1044 state=Complete
--- monitor: all chains finished. ---
```

Phase is **inferred** from plan + row state (HOBLweb has no explicit "prep"
row): plan `Active` with every row still `Pending` → `prep`; plan `Active`
with a row `Running` → `scenario`; plan `Active` with every row past
`Pending` → `teardown`; plan `Pending` → `queued`; terminal plan state →
`done`.

The monitor exits when every chain reaches its target cycle count and a
terminal plan state (`Complete`, `Errored`, `Terminated`, …), or when
`monitor.maxHours` elapses (logs a `WARN` and detaches — the chain keeps
running in HOBLweb regardless). Duplicate consecutive status lines are
suppressed; a heartbeat is forced every 2 ticks (~90s at the default
interval) so the log shows it's still attached even when nothing has changed
(e.g. a long prep phase).

Set `monitor.enabled = false` to revert to the old fire-and-forget behavior
(useful for fast manual smoke tests).

## Exit codes

`daily_run.ps1`:

| Code | Meaning |
|---|---|
| `0` | All enabled jobs submitted (or correctly skipped). |
| `1` | Some jobs succeeded or were skipped, but at least one failed. |
| `2` | Every enabled job failed. |
| `3` | Pre-flight failed: HOBLweb unreachable, Poke task missing, config invalid, log dir not writable, or another `daily_run` already holds the lock. |

## Edge-case handling

- **Single-instance lock** — `<logDir>\daily_run.lock` records `PID|StartUTC`.
  If the recorded PID is dead, the lock is reclaimed; if alive, the new run
  exits with code `3`.
- **HOBLweb down** — pre-flight detects this and exits `3` without touching
  state.
- **Poke task missing** — pre-flight detects this and exits `3` (otherwise
  submitted plans would queue forever without advancing).
- **Template plan deleted** — job logs `ERROR` and is counted as failed; other
  jobs continue.
- **Profile already busy** — when `overlap = skip`, the job logs `WARN` and is
  counted as skipped (not failed).
- **Transient HTTP errors** — `submit.maxAttempts` retries with the configured
  backoff. 4xx errors are treated as permanent and not retried.
- **Verification mismatch** — after submit, the script re-lists plans, locates
  the freshly-submitted plan, and warns if `runsPerDay > 1` was requested but
  HOBLweb's `AutoResubmit` flag on the new plan is false. (HOBLweb's PlanData
  exposes `AutoResubmit` as a boolean flag; the remaining-count lives inside
  `Meta` on the plan content.)
- **Missed trigger (host asleep)** — Task Scheduler fires it as soon as the host
  comes back (`StartWhenAvailable`); `WakeToRun` also wakes the host at the
  scheduled time when possible. `MultipleInstances=IgnoreNew` prevents pile-up
  if the catch-up trigger and a regular trigger collide.

## Roadmap

Future stages (not implemented yet):

- **Result extraction** from `<scriptDrive>\hobl_results\` once HOBLweb finishes a cycle.
- Upload of those results to a cloud server.
