# Pacific patch reviews

This account's rollout checks at 10 a.m. America/New_York on December 21–27, 2026, and every Sunday thereafter. A user timer wakes three minutes after activation to catch up on the latest missed slot, even on first use. A missed week causes one check. The machine must be running with a user manager. A check can finish after its start time.

## Respond to a prompt

In Pacific-Native, open **System Settings → General → Software Update** or click the notification. Do Not Disturb keeps the prompt in Notification Center. Host notifications use the current desktop notification service. They can be delivered separately when running the Native preview.

From a foreground **host** terminal, run `pacific-patches --review` to repeat the local checks and see the matching Codex assessment. This command never starts a general-purpose interactive agent. If anything changed, run `pacific-patches --check` to generate a new proposal. You can also ask Codex to review the displayed reference. Check the exact versions, source, reboot needs and recovery options before approving changes. Opening a prompt, receiving a notification or modifying a plist cannot approve an installation. Only an interactive follow-up can request updates. Administration may require separate authorization.

The independent administrator service `wslg-auto-update.timer` can still apply Arch updates automatically. The scheduled review checks for its installed timer link. This does not determine whether the service is currently running. The review never changes administrator policy. A report can be obsolete if the system changes after a check.

## Read-only checks

- The host uses `checkupdates` with a temporary package database. Candidates are considered recommended for review. The checker matches fixed versions reported by `arch-audit` against these candidates. Critical counts use the advisory severity. A missing source is reported as unavailable.
- The checker compares the installed Native build with local packages under `~/Projects/NauticaOS/Packages`. A direct user preview symlink takes precedence. The account launcher script uses the installed system metadata. The checker verifies newer archives against the shared SHA256SUMS. Verify origin separately. This is a local build check with no remote Pacific release feed.
- The latest seven days of retained diagnostic counts can flag Native repairs. One renderer, session, display restoration or preference failure or at least three guest failures, service failures or timeouts in the same category warrant review. The 512-bucket store may cover less than a week. Counts indicate symptoms and require investigation.
- On a new, complete review the checker asks the local Ollama Gemma 4 26B A4B QAT model for a second opinion on the counts. The only permitted output is a priority of security, native, system or uncertain. Missing or malformed responses produce an unavailable hint. The reviewer caps the local pass at 32 seconds and skips model calls when time runs short. Software Update shows the local priority, including skipped and unavailable results. This label remains with a cached recommendation until the next fresh assessment.
- The host requests an independent priority and possible restart scope from the signed-in Codex CLI using GPT-6.2 Sol with medium reasoning. The fixed local priority label accompanies the counts. Neither reviewer can approve or apply an update. This can use Codex quota. Input contains counts by component and severity, a local build flag and selected failure counts. Names, version strings, logs and file contents stay local. A complete review with the same full package set, local archive digest, diagnostics, host timer link and severities may reuse the advisory choices for under six days. The local checks always run. Missing data blocks the assessment and the foreground review. The ephemeral task runs with a read-only sandbox, shell, apps, hooks, search and subagents disabled. Only predefined response choices are accepted. Checks still produce local results when Codex is unavailable.
- The latest report is a private, atomically replaced plist at `~/.local/state/pacific-native/patch-review/Review.plist`, up to 64 KiB and 128 package details. Totals include other packages. Only that report directory is mounted read-only in Native. It is absent in compatibility guests. Existing session diagnostics use a separate bounded SQLite file.
- The prompt repeats on a changed proposal or after six days at the next check. The approval reference identifies the set of candidates and failure categories. It is never a password or proof of consent. Reports over eight days old are marked outdated.

## Service management

Use `bash native/updates/install.sh --manual` to refresh the account’s checker without changing the schedule. Run `bash native/updates/install.sh` from the pacific-native checkout, or `bash /usr/lib/pacific-native/updates/install.sh` after system installation. This is opt-in per account and assumes this checkout and Arch host. The timer starts after the user manager restarts if the session bus is unavailable. To activate the installed files in the current session, use the host terminal.

```sh
systemctl --user daemon-reload
systemctl --user start pacific-patch-review.timer
systemctl --user list-timers --all pacific-patch-review.timer
```

Run `pacific-patches` to inspect the last report. Run `pacific-patches --check` to check now. To stop scheduling and any ongoing check while keeping reports and prior packages, run `systemctl --user disable --now pacific-patch-review.timer` followed by `systemctl --user stop pacific-patch-review.service`. Neither command changes the host update service.

# Staged repair review

**Nautica Care → Repairs** shows the last review. The timer runs without arguments and cannot contact providers, apply a patch or undo an installation. The separate system package updater is unchanged.

**Software Update → Allow manual repair reviews** controls eligibility. Running `heal.py --stage` explicitly can send a limited fault description and source changes to configured online providers. Claude diagnoses the fault, Codex proposes a patch in a separate source tree, local checks run, and a fresh Claude review must approve the result. The tests use simulated providers. A reviewed patch stays local for separate inspection and deployment.

Use `heal.py --log` to see decisions. Keep the previous verified desktop package and its source for recovery.
