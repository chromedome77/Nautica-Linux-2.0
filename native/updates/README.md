# Pacific patch reviews

This account's rollout checks at 10 a.m. America/New_York on December 21–27, 2026, and every Sunday thereafter. A user timer wakes three minutes after activation to catch up on the latest missed slot, even on first use. A missed week causes one check. The machine must be running with a user manager. A check can finish after its start time.

## Respond to a prompt

In Pacific-Native, open **System Settings → General → Software Update** or click the notification. Do Not Disturb keeps the prompt in Notification Center. Host notifications use the current desktop notification service. They can be delivered separately when running the Native preview.

From a foreground **host** terminal, run `pacific-patches --review` to repeat the local checks and see the matching Codex assessment. This command never starts a general-purpose interactive agent. If anything changed, run `pacific-patches --check` to generate a new proposal. You can also ask Codex to review the displayed reference. Check the exact versions, source, reboot needs and recovery options before approving changes. Opening a prompt, receiving a notification or modifying a plist cannot approve an installation. Only an interactive follow-up can request updates. Administration may require separate authorization.

The independent administrator service `wslg-auto-update.timer` can still apply Arch updates automatically. The scheduled review checks for its installed timer link. This does not determine whether the service is currently running. The review never changes administrator policy. A report can be obsolete if the system changes after a check.

## Read-only checks

- The host uses `checkupdates` with a temporary package database. Candidates are considered recommended for review. The checker matches fixed versions reported by `arch-audit` against these candidates. Critical counts use the advisory severity. A missing source is reported as unavailable.
- The checker compares the installed Native build with local packages under `~/Desktop/pacific-native/Packages/from-source`. The user preview takes precedence. It checks the newer archive against its adjacent checksum. Verify origin separately. This is a local build check with no remote Pacific release feed.
- The latest seven days of retained diagnostic counts can flag Native repairs. One renderer, session, display restoration or preference failure or at least three guest failures, service failures or timeouts in the same category warrant review. The 512-bucket store may cover less than a week. Counts indicate symptoms and require investigation.
- On a new, complete review the checker asks the local Ollama GPT-OSS 20B model for a second opinion on the counts. The only permitted output is a priority of security, native, system or uncertain. Missing or malformed responses produce an unavailable hint. The reviewer caps the local pass at 32 seconds and skips model calls when time runs short. Software Update shows the local priority, including skipped and unavailable results. This label remains with a cached recommendation until the next fresh assessment.
- The host requests an independent priority and possible restart scope from the signed-in Codex CLI using GPT-6.2 Sol with medium reasoning. The fixed local priority label accompanies the counts. Neither reviewer can approve or apply an update. This can use Codex quota. Input contains counts by component and severity, a local build flag and selected failure counts. Names, version strings, logs and file contents stay local. A complete review with the same full package set, local archive digest, diagnostics, host timer link and severities may reuse the advisory choices for under six days. The local checks always run. Missing data blocks the assessment and the foreground review. The ephemeral task runs with a read-only sandbox, shell, apps, hooks, search and subagents disabled. Only predefined response choices are accepted. Checks still produce local results when Codex is unavailable.
- The latest report is a private, atomically replaced plist at `~/.local/state/pacific-native/patch-review/Review.plist`, up to 64 KiB and 128 package details. Totals include other packages. Only that report directory is mounted read-only in Native. It is absent in compatibility guests. Existing session diagnostics use a separate bounded SQLite file.
- The prompt repeats on a changed proposal or after six days at the next check. The approval reference identifies the set of candidates and failure categories. It is never a password or proof of consent. Reports over eight days old are marked outdated.

## Service management

Run `bash native/updates/install.sh` from the pacific-native checkout, or `bash /usr/lib/pacific-native/updates/install.sh` after system installation. This is opt-in per account and assumes this checkout and Arch host. The timer starts after the user manager restarts if the session bus is unavailable. To activate the installed files in the current session, use the host terminal.

```sh
systemctl --user daemon-reload
systemctl --user start pacific-patch-review.timer
systemctl --user list-timers --all pacific-patch-review.timer
```

Run `pacific-patches` to inspect the last report. Run `pacific-patches --check` to check now. To stop scheduling and any ongoing check while keeping reports and prior packages, run `systemctl --user disable --now pacific-patch-review.timer` followed by `systemctl --user stop pacific-patch-review.service`. Neither command changes the host update service.

# Self-repair

`heal.py` repairs faults of Pacific-Native that keep coming, with Codex. `pacific-heal.timer` starts it 20 minutes after sign-in and every three hours. The switch is **System Settings → General → Software Update → Automatic updates**.

1. The services note a fault in `~/.local/state/pacific-native/Faults.plist`: the kind, and the file, function and line in Pacific's own code. Never a message or a value.
2. A fault that came three times in the installed version is given to Codex (`gpt-6.3-astra`, `xhigh`). It works on a copy of the source, in a sandbox without the person's files. The parts of the source that it reads are sent to OpenAI.
3. The patch must be small, must not touch the files in `GUARDED`, and may only add to tests. It is measured with git, not by what Codex says.
4. A second Codex reviews it. All tests that passed before must still pass, the package must build, and the desktop must start on a hidden screen.
5. `pacific-update` hands it to the updater of the administrator, which checks the package by its own rules.
6. It is used from the next sign-in on. If its fault goes on or a new one begins, it is taken back by itself.

At most two tries a day, and one per fault and version. The log is in Software Update, or `heal.py --log`. `heal.py --undo` takes the last patch back. The patches are on the branch `self-repair` of the source, whose place stands in `~/.config/pacific-native/source`.

Not covered: crashes of the Swift program itself, because they leave no place in the code yet, and everything that runs as administrator.

What it doesn't protect against: a program that already runs as this person can write false faults or change the source. It gains nothing by that which it couldn't do before, because the updater keeps administrator files out.
