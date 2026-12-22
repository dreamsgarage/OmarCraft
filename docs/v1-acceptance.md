# OmarCraft v1 acceptance

**Status:** approved 2026-10-17. Each criterion is a claim that is either true or false on the reference
machine (Omarchy 4.0.4, the author's laptop). Results go in the table at the end, PASS/FAIL, with the
commit hash. Nothing ships with a FAIL in the *Must* rows.

## Fixture

- Installed before the run: `wordcraft-bin`, `deckcraft-bin`, `gridcraft-bin` (0.7.0-1).
- Not installed: the other ten. No source builds, no `storytold-*` bundles.
- `~/.cache/omarchy/omarcraft/` and `~/.local/state/omarchy/omarcraft/` deleted before the first-run
  checks, present for the rest.
- The update state is produced with the cache edit in `Testing.md` § 6 (FigCraft bumped to 99.0.0-1
  after installing it), then cleared with `bin/omarcraft refresh -f`.

## Must

**Placement and plugin hygiene**

- `omarchy plugin validate` passes on a `git archive` export of the commit.
- `omarchy plugin add <url> --enable` places the icon in the **right** section, after power or wherever
  `--enable` puts right-section widgets, never left or centre.
- Enabling the plugin runs no `yay`, no `pacman`, writes nothing under `~/.config` and creates no
  `.desktop` file. (`find ~/.config -newer <marker>` is empty; `pacman -Q` unchanged.)
- The plugin folder contains no symlink, no file outside the documented layout, and no reference to
  `sudo` or `pkexec` except as a negation in docs.

**Panel**

- Left click opens the panel under the icon within 1 s on a warm cache; a second click closes it; a click
  outside closes it; `Esc` closes it; `Tab` moves to the neighbouring bar panel.
- With the fixture, the hero meta reads exactly `3 OF 13 INSTALLED`; INSTALLED lists WordCraft, DeckCraft,
  GridCraft with `0.7.0-1`; AVAILABLE lists the other ten with `Install <version> · prebuilt, no
  compiling`; chips read `Install all · 10`, `Creative · 9`, `Office · 1`.
- Nothing installed (fixture apps removed): INSTALLED is hidden, meta reads `NOTHING INSTALLED YET`,
  cursor starts on the first available row.
- Every string is fully visible at the default font size: no elided name, subtext, chip or meta.
- The panel uses only theme colours: switching the theme (`omarchy theme set <other>`) recolours it with
  no restart and no hard-coded colour remains visible.

**Actions**

- `Enter` on an installed row launches the app; `Enter` again while it runs focuses the existing window
  (window count stays 1).
- `Enter` on an available row shows the confirm line naming `<id>-bin <version>` and the terminal; `Esc`
  closes the line and nothing runs; `Enter` again opens exactly one floating Omarchy terminal running
  exactly one `omarchy-pkg-aur-add <id>-bin`, which prompts for the password and installs with **no**
  `cargo`, `rustc` or `makepkg build` in the process tree at any time.
- `grep -rE 'sudo|pkexec|pacman -S' --exclude-dir=.git .` in the plugin folder matches only negated
  sentences in docs; the AUR helper is called in exactly one place in code, the update job.
- While the job runs: the row shows the spinner and `Installing…`, the hero reads `INSTALLING <NAME>…`,
  every install/update action is disabled, launch of other installed apps still works.
- When the job ends successfully: within 1 s the row is under INSTALLED with its version, the meta count
  is `4 OF 13 INSTALLED`, and the app launches (single-app job only).
- `a` (or the *Install all* chip) confirms with the full package list and runs one `omarchy-pkg-aur-add`
  with every missing `-bin` package on one line; group chips do the same for their group; no launch
  afterwards.
- With the FigCraft update fixture: meta reads `N OF 13 INSTALLED · 1 UPDATE`, the bar shows `1 󰔵` in
  the urgent colour, FigCraft sits in an UPDATES · 1 section with an `↑ 99.0.0` badge next to
  *Update all · u* (row layout: `Update ready 0.6.0-1 → 99.0.0-1`); `Enter` or a click on FigCraft
  opens FigCraft, no question (0.5.9; until 0.5.8 it asked *Update ⏎* / *Launch instead* / *Cancel*);
  `u` opens a confirm `Update FigCraft · a terminal will open…` with *Update ⏎* and *Cancel*;
  everything returns to normal after `bin/omarcraft refresh -f`.
- `omarchy bar set omarcraft.productivity layout rows` and `… tiles`, and the `t` key, switch the layout
  live with the panel open; the cursor, confirm and job state survive the switch.
- Opening the panel with the network down (`nmcli networking off`) shows the cached list, the meta
  `OFFLINE · CACHED LIST`, and never a blank or "Detecting…" panel; `state` still returns in < 0.3 s.
- A job whose terminal is killed mid-way leaves no `job.json` older than 30 min reported as running;
  the hero reads `LAST JOB FAILED` and the next successful job clears it.

**Safety**

- `bin/omarcraft install 'x;rm'`, `install ../x` and `install photocraft-git` are refused with a message;
  the only package names in any `yay` invocation match `^[a-z0-9-]+-bin$`.
- Right click on the icon checks the AUR (the refresh control spins); middle click switches the layout.
- Removing the plugin (`omarchy plugin remove`) leaves every installed app installed.

**Offline tests**

- `bash tests/run.sh` passes, including new cases for `state` JSON shape, sectioning, group counts,
  meta-line priority, job lifecycle (`job.json` present / stale / absent) and id validation.

## Should

- Middle click refreshes and, with the update fixture, sends exactly one notification; a second middle
  click sends none.
- `omarchy-shell omarcraft.productivity status` returns the state JSON; `install wordcraft` from IPC
  starts the job without the confirm line; `launch nope` returns a message, not an exception.
- `state` completes in under 0.3 s on a warm cache (`time bin/omarcraft state`).
- `omarchy plugin update` from one phase commit to the next fast-forwards, validates and leaves the panel
  working without a shell restart when only `bin/` or docs changed.

## Validation results

| # | Claim | Commit | Result | Note |
|---|---|---|---|---|
| 1 | `omarchy plugin validate` on the folder | e7d2615 | PASS | working folder; export check pending at tag time |
| 2 | Icon in the right section | e7d2615 | PASS | `omarchy bar move … --section right` after update; fresh `plugin add` with the new manifest default pending |
| 3 | Hero meta `3 OF 13 INSTALLED`, sections and chips as specified | e7d2615 | PASS | screenshot 2026-10-17 17:18; v2 hero `4 OF 13 INSTALLED · 2 UPDATES` and the UPDATES section screenshotted with the cache fixture at fd7439f |
| 4 | Available rows dimmed, installed full | e7d2615 | PASS | screenshot |
| 5 | No elided string at the default size | e7d2615 | PASS | all 13 rows, chips and meta visible in the screenshot |
| 6 | `j` activates then moves the cursor; `Enter` on an available row shows the confirm naming `<id>-bin <version>` and the terminal | e7d2615 | PASS | driven with `wtype`; screenshot of the confirm line |
| 7 | `Esc` closes the confirm, then the panel | e7d2615 | PASS | driven with `wtype` |
| 8 | Launching an installed app whose window is open focuses it (window count stays 1) | e7d2615 | PASS | via IPC `launch deckcraft` |
| 9 | IPC refuses unknown and unsafe ids, reports no updates | e7d2615 | PASS | `launch nope`, `install 'x;rm'`, `update` |
| 10 | No `sudo`, `pkexec`, helper or `pacman -S` string in code | e7d2615 | PASS | test `no package-manager or privilege strings in the script`; docs use negations only |
| 11 | Offline tests | e7d2615 | PASS | 71 passed |
| 12 | Shell loads the plugin with no QML error | e7d2615 | PASS | log clean after `omarchy restart shell`; one transient "File name case mismatch" from the old shell during the git fast-forward, gone after restart |
| 13 | Real install: one terminal, one Omarchy command, no compiling, row moves to INSTALLED, app launches | 17ce259 | PASS (user) | SoundCraft installed by the user through the panel at 17:34: `last-job.json` `install soundcraft` exit 0, `soundcraft-bin 0.7.0-1` present, tile shown under INSTALLED on the next open |
| 14 | Group install, one command with every package | 5b48856 | PASS (user) | 2026-10-18, the *Creative* chip: eight packages in one terminal, one password prompt, chip gone afterwards |
| 15 | ~~Studio opens as a web app~~ | | dropped | Studio removed from scope 2026-10-17 |
| 16 | Update state: badge, row, *Update all*, one notification | 5b48856 | PASS (user) | 2026-10-18, real AUR bumps 0.7.0 → 0.8.0: WordCraft alone at 08:03, then DeckCraft, GridCraft and SoundCraft with *Update all* at 08:35 in one pacman transaction, job exit 0. The notification was not exercised: the updates were found by a manual refresh, which shows the badge and does not notify; the six-hourly check notified correctly in the fixture test of 2026-10-17 |
| 17 | Interrupted job reported as failed within 5 s, cleared by the next success | 5b48856 | PASS (user) | 2026-10-18, PdfCraft install interrupted at the password prompt: `LAST JOB FAILED` and the interrupted line, cleared by the next job |
| 18 | Offline: cached list, `OFFLINE` meta, panel instant | 5b48856 | PASS with a defect | 2026-10-18: offline state correct, but `omarcraft state exited with status 15` repeated in red. Cause: every state read retried the failed check and every failed check poked the panel, so reads killed one another. Fixed in the next commit (retry at most every ten minutes, reads never killed, state read 0.2 s instead of 0.8 s); re-tested by the user after the fix: PASS, no red line |
| 19 | Theme switch recolours the panel live | 5b48856 | PASS (user) | 2026-10-18 |
| 20 | Fresh `plugin add` places the icon right and installs nothing | 5a9311a | PASS | 2026-10-18, from the public URL after `plugin remove`: cloned, validated, enabled, placed in the right section after the tray by itself; package count unchanged (972); status answered with no error |
| 21 | Remove from the panel: confirm, one terminal with Omarchy's drop command, tile back under AVAILABLE | 51d29ba | PASS (user) | 2026-10-18 |
| 22 | Memospot: tile, Notes chip, install, launch, remove through the same paths | 18ef9d3 | PASS (user) | 2026-10-18 |
| 23 | 0.5 · Install Typesetter from its tile: `omarchy-pkg-add typesetter` in the floating terminal, tile turns installed, it launches | f4a2e0a | PASS | 2026-10-19, installed from the tile, launches |
| 24 | ~~0.5 · Install KolourPaint~~ | | dropped | KolourPaint removed from 0.5 scope 2026-10-19 (the user); it had passed. Suite is now 16 tools |
| 25 | 0.5 · Repo update badge: a stale system shows `↑ system`; Enter opens the confirm, which runs Omarchy's update | | PASS (user) | 2026-10-23, user-confirmed on the v0.5 branch: Typesetter showed the repo update badge, and the confirm ran Omarchy's update |
| 26 | 0.5 · Install Vikunja: one AUR job with `vikunja-desktop-bin` and `vikunja-bin`; user desktop entry appears | f4a2e0a | PASS | 2026-10-19, one job, user desktop entry present |
| 27 | 0.5 · First Vikunja launch: server on 127.0.0.1:3456, app opens, notification shows the URL; register, create a task | f4a2e0a | PASS | 2026-10-19, registered a local account, created a task |
| 28 | 0.5 · Vikunja lifecycle: close window → app quits, server stops within 5 s, port free, dot off; *Quit* from tray → same | c948963 | PASS | 2026-10-19: closing the window stopped the server, dot off; tray *Quit* passed earlier |
| 29 | 0.5 · Vikunja from the app launcher starts the server too | f4a2e0a | PASS | 2026-10-19, from the app launcher: server started, tile dot on |
| 30 | 0.5 · Remove Vikunja: a running app quits first, both packages dropped, desktop entry gone, data kept | 221de40 | PASS | 2026-10-19 06:37, removed from the panel with Vikunja open: one job, both packages dropped, user desktop entry gone, data folder kept, server stopped; but the app went on running from deleted files. Removal now quits it first; retest; re-tested 2026-10-19 by the user: removed with the window open, the window closed on its own, packages dropped, data kept |
| 31 | 0.5 · Vikunja's tray icon stays hidden: every launch puts it on the bar's Hide list (re-hidden after *Show*) | 70ed63e | PASS | 2026-10-19 06:30: first launch from the panel hid it live. A first try failed: writing the file alone did not reach the running bar (its tray kept stale settings) until a shell restart; OmarCraft now asks the shell to reload, like `omarchy-shell-config`. Then changed at the user's request from hiding once to hiding at every launch; re-tested 06:36: hidden again on launch after being shown. 07:2x: shown again after every plugin reload (measured with `debugBarGeometry`: the bar re-applies the tray's settings from when it was built); the panel now re-hides it on reload, measured hidden after two reloads |
| 32 | 0.5.1 · Vikunja is gone: no tile, the Notes chip names Memospot only, the hero counts fifteen | 9b284a6 | PASS | 2026-10-23 16:45, on the author's machine: *13 OF 15 INSTALLED*, no Vikunja tile, `state` has no `serverRunning`; the Notes chip is hidden because Memospot is installed (group complete) |
| 33 | 0.5.1 · Update over 0.5.0 with Vikunja installed: its desktop entry and launcher deleted once, one notification, data folder and packages kept | 9b284a6 | PASS | 2026-10-23 16:44, installed plugin switched from 0.5.0 (acdb8d4) with Vikunja installed and running: entry and `launch` deleted, data folder kept, the live server's pid file kept, one *Vikunja left OmarCraft* notification in the history, the app launcher now uses the package's own entry |
| 34 | 0.5.1 · Closing a job's terminal at the password prompt: the panel says *Last job was interrupted*, nothing installed | 5170074 | PASS (user) | 2026-11-22 17:55–17:58, on 0.5.8: an update of SolidCraft from the panel; the password prompt closed unanswered at 17:57 (sudo: no password given), the panel read *LAST JOB FAILED* and *Last job was interrupted · see the terminal* (the author's screenshot), the package log shows nothing installed (`last-job.json`: exit 130, interrupted). An update job, not an install: the same path |
| 35 | 0.5.2 · Planify tile in Notes: the chip names Memospot and Planify, the hero counts sixteen, an existing install shows Planify as *New* | | n/a | Replaced in 0.5.8: Notes merged into Office, the hero counts every tool (rows 68–71). Closed with the author 2026-11-22 |
| 36 | 0.5.2 · Install Planify from its tile: one job, `omarchy-pkg-add planify` from the Arch repos, nothing compiled | | PASS | 2026-10-24 07:56: OmarCraft's *Installing Planify…* terminal (journal), `pacman -S --noconfirm --needed -- planify` from the Arch repos (package log), planify 4.20.0-2 installed, nothing compiled |
| 37 | 0.5.2 · Launch Planify from the tile; a second launch focuses its window (class `io.github.alainm23.planify`) | 10dbbf4 | PASS (user) | 2026-11-25, the author: Planify clicked twice; the second click brought its window forward |
| 38 | 0.5.2 · Remove Planify from the panel: package dropped, tile back under Available, data kept in `~/.local/share/io.github.alainm23.planify` | | n/a | Dropped with the author 2026-11-22: removing from the panel is proven on rows 21 and 30; Planify adds nothing new |
| 39 | 0.5.2 · Update over 0.5.1 with `omarchy plugin update`: Planify appears as *New*, nothing is installed | | n/a | Replaced by row 77 (every earlier release, 0.5.1 included, upgrades; offline tests for *New*). Closed with the author 2026-11-22 |
| 40 | 0.5.2 · Source-build guard: an AUR install whose package would compile a dependency stops before the helper runs, names it, and is recorded as failed | 8301a16 | PASS (user) | 2026-10-24: Install on Kanri (`kanri-bin`, then in the catalog) stopped with *needs libsoup*, status 3, nothing installed; live check of all AUR tools: only kanri-bin refused |
| 41 | 0.5.2 · Planify after a real install: board view usable, idle memory measured with its background services | | PASS | Idle memory measured: 153 MiB, 1 process (README, *Beyond ArtCraft*); in daily use on the author's machine since 2026-10-24 |
| 42 | 0.5.4 · Every tool installed, online: the panel is not `OFFLINE`; the refresh button (`r`) ends without a red line | 5d596f4 | PASS (user) | 2026-11-07 15:06, the author's machine, 16 of 16 installed, plugin pointed at the branch and the shell restarted: the first read checked the list at once (15:06:46), the panel online; the author: "refresh works" |
| 43 | 0.5.4 · WordCraft and GridCraft from Omarchy's repo: no badge, their tooltip shows Omarchy's version (`omarcraft list` reads `(omarchy repo)`) | 5d596f4 | PASS | 2026-11-07 15:07, the live panel (IPC `status`): WordCraft 0.15.2-1 and GridCraft 0.16.1-1 from `omarchy`, no badge, 0 updates, while the AUR has 0.16.0 and 0.17.0 |
| 44 | 0.5.4 · The other machine of the report: after `omarchy plugin update` and `omarchy restart shell`, the two stuck `↑ system` badges are gone and the hero is online | 8bf4802 | PASS (user) | 2026-11-07, the author: "second machine works" |
| 45 | 0.5.4 · An AUR app with a newer AUR build still shows `↑ x.y`, and its update runs the AUR helper for that one package | 59101aa | PASS (user) | 2026-11-08: LightCraft 0.18.1-1 → 0.19.0-1 from the AUR, shown as an AUR update (`↑ 0.19.0`, source bin); the author updated it from the panel at 17:33: one `update lightcraft` job, exit 0, `lightcraft-bin 0.19.0-1` installed |
| 46 | 0.5.4 · Remove GridCraft, then install it from its tile: the tile says *from Omarchy's repo*, the terminal runs `omarchy-pkg-add gridcraft-bin`, no badge afterwards | | n/a | Only while FOLLOW_APP_REPOS is on; off since 0.5.7. Back if the switch is turned on |
| 47 | 0.5.4 · When Omarchy's repo ships a newer WordCraft or GridCraft: `↑ system`, Enter runs Omarchy's update, the badge clears | | n/a | Only while FOLLOW_APP_REPOS is on; off since 0.5.7. Back if the switch is turned on |
| 48 | 0.5.4 · A third machine (a notebook): the plugin updated or added at 0.5.4, the panel online, WordCraft and GridCraft follow Omarchy's repo (installed: no stuck badge; not installed: *from Omarchy's repo*) | 8bf4802 | PASS (user) | 2026-11-07, the author: "the 3rd computer behaves as expected" |
| 49 | 0.5.5 · Network input is bounded: an oversized or malformed catalog or AUR answer never reaches the panel, a download over its limit is refused whole, the panel's data stays small | | PASS | 2026-11-07, 234 offline tests (18 new), each bound broken on purpose and caught |
| 50 | 0.5.5 · Update on the author's machine: online, every tool as before, the state read small and fast | 59101aa | PASS | 2026-11-08 17:26, plugin pointed at the branch and the shell restarted: the first read checked the list at once (format 3), online, 16 installed, state 9 KB read in 0.17 s, no OmarCraft line in the shell log |
| 51 | 0.5.6 · A repo app whose repo has a newer build than the system's lists shows `↑ system` (the author's machine: GridCraft 0.16.1 → 0.17.0, WordCraft 0.15.2 → 0.16.0 in Omarchy's repo) | 5956a2f | PASS | 2026-11-08, live panel after `omarchy restart shell`: the first read checked at once, 2 updates, both `↑ system` from `omarchy`, the system's lists untouched |
| 52 | 0.5.6 · *Update all* (`u`) with only repo apps pending opens one confirm naming each app and version and runs Omarchy's update, which installs exactly those builds; the badges clear | 8b6715e | PASS (user) | 2026-11-08 19:12–19:13: one `system-update` job (wordcraft, gridcraft), exit 0; `pacman -Syu` upgraded gridcraft-bin 0.16.1 → 0.17.0, wordcraft-bin 0.15.2 → 0.16.0 and mise-bin; 0 updates after. Since the next build this path is for tools from the Arch repos only (rows 54–56) |
| 53 | 0.5.6 · The list is fetched again at the six-hourly check, not only after a day | | PASS | 2026-11-08, offline test (a list seven hours old is checked again) |
| 54 | 0.5.6 · When Omarchy's repo ships a newer WordCraft or GridCraft: the badge shows the version (`↑ x.y`), Enter installs just that app in one terminal (`yay -U` from `https://pkgs.omarchy.org/…`, pacman checking the signature), and nothing else is updated | | n/a | Only while FOLLOW_APP_REPOS is on; off since 0.5.7. Back if the switch is turned on |
| 55 | 0.5.6 · An update that would need another package installs nothing and names it, pointing to Omarchy's update | | PASS | 2026-11-08, offline test |
| 56 | 0.5.6 · *Update all* with only Typesetter or Planify pending runs Omarchy's update; with an app that updates alone pending, it updates that app alone | | PASS | 2026-11-08, offline tests and the panel logic checked in Node on live data |
| 57 | 0.5.6 · Upgrade from every earlier release with `omarchy plugin update`: fast-forward, validation, the old data read, back online | | PASS | 2026-11-09, `tests/upgrade-paths.sh` against GitHub: 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5 and 0.5.6 all `ok`, 16 tools online |
| 58 | 0.5.6 · The second machine, on 0.5.4: `omarchy plugin update` (or, if it refuses, the reinstall) brings it to 0.5.6 | | n/a | The author has no other machine (2026-11-10, as row 78) |
| 59 | 0.5.7 · WordCraft, Omarchy's 0.16.0 installed, AUR 0.17.0: `↑ 0.17.0`; Enter runs `yay -S aur/wordcraft-bin` in one terminal; afterwards `pacman -Qi wordcraft-bin` shows 0.17.0 and a packager other than Omarchy, and the badge is gone | eb75032 | PASS (user) | 2026-11-09 18:27: Enter on WordCraft, one `update wordcraft` job, exit 0; pacman.log `upgraded wordcraft-bin (0.16.0-1 -> 0.17.0-1)` from `~/.cache/yay/wordcraft-bin/` (the AUR build); `pacman -Qi`: 0.17.0-1, Packager *Unknown Packager* (was Omarchy); About WordCraft: 0.17.0 (5574b326); badge gone |
| 60 | 0.5.7 · *Update all* with GridCraft (AUR 0.18.0) and an ordinary AUR app pending: one job, both from the AUR, nothing else updated | 543a04c | PASS (user) | 2026-11-09 18:33: *Update all*, one `update` job (pdfcraft, deckcraft, gridcraft, cadcraft, soundcraft, figcraft), exit 0; one `pacman -U` of the six AUR builds from `~/.cache/yay/`, GridCraft 0.17.0-1 → 0.18.0-1 (Packager *Unknown Packager*, was Omarchy) and five ordinary AUR apps; nothing else upgraded; 0 updates after |
| 61 | 0.5.7 · Omarchy's update after rows 59 and 60, its repo still older: WordCraft and GridCraft stay on the AUR builds (no downgrade) | 7fd71ed | PASS (user) | 2026-11-09 18:34: `omarchy update` with Omarchy's repo at WordCraft 0.16.0-1 and GridCraft 0.17.0-1: pacman warned `wordcraft-bin: local (0.17.0-1) is newer than omarchy (0.16.0-1)`, upgraded only `owe`, no downgrade (the only `downgraded` line in pacman.log is 2026-11-06's, from 0.5.2); WordCraft 0.17.0-1 and GridCraft 0.18.0-1 kept, 0 updates after |
| 62 | 0.5.7 · Remove GridCraft, install it from its tile: no *from Omarchy's repo*, the terminal runs `yay -S --needed aur/gridcraft-bin`, the job ends with exit 0 | | skipped | 2026-11-09, the author skipped this optional live check; the install path is covered offline (`yay -S --noconfirm --needed -- aur/gridcraft-bin`, the check on the plain name, a failed install reported, `omarchy-pkg-aur-add` kept for AUR apps no repo ships) and `yay -Si -- aur/wordcraft-bin` resolved to the AUR's build live |
| 63 | 0.5.7 · Omarchy's repo newer than the AUR: no badge, no error, the next AUR release offered when newer | | PASS | 2026-11-09, offline tests (a newer build and a higher pkgrel installed) |
| 64 | 0.5.7 · The AUR without a build of an app a repo ships: the app follows the repo as in 0.5.6 | | PASS | 2026-11-09, offline test |
| 65 | 0.5.7 · Switch on (`FOLLOW_APP_REPOS=1`): every 0.5.6 test passes unchanged | aa6fca6 | PASS | 2026-11-09, the 267 earlier tests run with it on; 20 new tests with it off; ten breaks, each caught |
| 66 | 0.5.7 · Upgrade from every earlier release (`tests/upgrade-paths.sh`), back online with every tool | aa6fca6 | PASS | 2026-11-09, against the local branch: 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5 and 0.5.6 all `ok`, online, 16 tools, 7 updates (WordCraft and GridCraft among them) |
| 67 | 0.5.7 · The other machines, after the release: `omarchy plugin update`, the two badges, Enter, rows 59 and 61 on each | | n/a | The author has no other machine (2026-11-10, as row 78) |
| 68 | 0.5.8 · The live `catalog.rs` gives 17 apps; the panel shows 20 tools (17 + Typesetter, Memospot, Planify) | 7880687 | PASS (user) | 2026-11-10: the panel shows `20 OF 20 INSTALLED`; `list` 22 lines, AniCraft and MailCraft (added by ArtCraft on 2026-11-10) not packaged yet, so not shown |
| 69 | 0.5.8 · Three categories with the decided members; Craft Anything alone in the footer | 7880687 | PASS (user) | 2026-11-10 screenshots: Office (7, Memospot and Planify included), Creative (8), 3D Art (4), Craft Anything alone at the bottom; order Office, Creative, 3D Art (the author, 2026-11-10) |
| 70 | 0.5.8 · Accordion: Enter opens and closes a category; the state survives a shell restart; 3D Art opens by itself once for the new apps | 7880687 | PASS (user) | Open and closed categories kept across several shell restarts (`openCategories` in the shell settings); opening by itself for new apps: offline tests |
| 71 | 0.5.8 · No version number anywhere in the panel: badges, confirms, rows, subtexts | 7880687 | PASS (user) | 2026-11-10 screenshots: badges read Update / New, no version anywhere in the panel; offline test over every panel text |
| 72 | 0.5.8 · Update all with two apps pending: one job, then `✓ Updated A and B`, gone on the next key | 0.5.8 | PASS | 2026-11-17 11:23: *Update all* opened one terminal, *Updating PhotoCraft VectorCraft LightCraft …* (journal), and one package run upgraded 16 Craft apps at 11:29 (package log). The summary line is covered by the panel-logic tests |
| 73 | 0.5.8 · Install SolidCraft, TextureCraft and MaterialCraft with `3` (one job), launch each from its tile, remove one | 7880687 | PASS (user) | 2026-11-10 02:03: MaterialCraft and SolidCraft installed in one `pacman -U` (TextureCraft before, 22:38); 3D Art `4 of 4` |
| 74 | 0.5.8 · Install and launch Craft Anything from the footer | 7880687 | PASS (user) | 2026-11-09 22:05: Craft Anything installed from the footer and launched (the author: "craft anything is amazing") |
| 75 | 0.5.8 · An old menu entry `install-group notes` still installs Office's missing apps | | PASS | Offline tests: `group notes` is `office`, `missing notes`, and an older menu entry's `install-group notes` installs Office's missing apps in one job. The author's machine has no OmarCraft menu section |
| 76 | 0.5.8 · A list that parses to 0 apps: `check` says so, the panel keeps the built-in list | 7880687 | PASS | Offline tests (a list with no readable app: `check` and `list` say so, the built-in list is used) |
| 77 | 0.5.8 · Upgrade from every earlier release, back online with every tool | 24eb0f9 | PASS | 2026-11-11, `tests/upgrade-paths.sh`: 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5 and 0.5.6 all `ok`, online, 22 tools listed (20 shown) |
| 78 | 0.5.8 · The other machines after the release |  | n/a | The author has no other machine (2026-11-10) |
| 79 | 0.5.7 · The review of 0.5.6 (#14528): a mirror that never finishes cannot hold a check: `checkupdates` stops at 2 minutes, a background refresh at 5, the panel ends a run still going after 5; the previous answer is kept | | PASS | 2026-11-10, offline tests (a never-ending fake mirror cut off in 1 s, no process left), three breaks caught. Rows 68–78 are 0.5.8's |
| 80 | 0.5.7 · On the author's machine after the fix: a normal check still completes (online, the lists read, the badges right) | 8c7a678 | PASS | 2026-11-10 02:30, on the author's machine with the same code merged into 0.5.8 (70e7d79): `refresh -f` completed in 5 s, the repo lists refreshed, the panel online, 22 tools listed (ArtCraft added AniCraft and MailCraft, both not packaged yet), no warning |
| 81 | 0.5.9 · A click on an installed app with an update pending opens the version you have: no question, no terminal; the *Update* badge stays (SolidCraft, the author's report of 2026-11-22) | c0a001d | PASS (user) | 2026-11-25, the author: PdfCraft (*Update* badge, 0.21.1 → 0.22.0) opened with a click; no question, no terminal, the badge stayed (screenshot). PdfCraft's own popup offered its update, which is the app's updater, not OmarCraft (craft-libs#2629 and #572, RFC-0082) |
| 82 | 0.5.9 · The same with `Enter` on the tile, and in the rows layout (`t`) with a click on the row and its ▶ (no update icon on the row any more) | c0a001d | PASS (user) | 2026-11-25, the author: `Enter` on FilmCraft, then in rows a click on EffectCraft's row and its ▶, opened them; asked why the rows show no red, hence row 93 |
| 83 | 0.5.9 · *Update all · u* still updates: one question naming the apps with *Update ⏎* and *Cancel* (no *Launch instead*), the terminal updates exactly those packages, the badges clear | 10dbbf4 | PASS (user) | 2026-11-25, the author: *Update all · u* asked *Update 5 apps · a terminal will open and ask for your password* with *Update ⏎* and *Cancel* only; one job updated FilmCraft, PdfCraft, EffectCraft, DesignCraft and SolidCraft; the summary line and the badges as expected |
| 84 | 0.5.9 · Right-click an installed app (*Remove* question), then left-click it: the app opens, the question closes, nothing is removed | c0a001d | PASS (user) | 2026-11-25, the author: right-click on EffectCraft showed the *Remove* line, a left click closed it and launched the app, nothing removed; the same with PdfCraft |
| 85 | 0.5.9 · Offline tests of the rule: a click on an installed app launches, whatever question is open, and waits only while a job works on that app; the panel goes through it and offers no *Launch instead* | | PASS | 2026-11-22, 319 offline tests (3 new) and 65 panel-logic tests (16 new); the 0.5.8 rule put back breaks 8 of the panel-logic tests, the 0.5.8 panel breaks all 3 new checks |
| 86 | 0.5.9 · ArtCraft's list is read again (`catalog.toml`): `omarcraft list` prints no warning and 22 tools, MailCraft in Office and AniCraft in Creative, not installed, *Install · prebuilt, no compiling* | 697532f | PASS | 2026-11-22 20:3x, on the author's machine: `refresh -f` read ArtCraft's list, `list` printed no warning and 22 tools, MailCraft (Office, 0.15.0-1) and AniCraft (Creative, 0.2.1-1) available from the AUR; the panel's state 20 installed, 2 available |
| 87 | 0.5.9 · The panel shows them: Office `… of 8`, Creative `… of 9`, the hero `20 OF 22 INSTALLED`, *New* on both until the panel closes | 697532f | PASS (user) | 2026-11-22/25, the author: MailCraft and AniCraft showed as *New* in Office and Creative; both installed from their tiles on 11-22 22:41 (row 90) |
| 88 | 0.5.9 · While ArtCraft's list cannot be read, the panel says *Could not read ArtCraft's app list*; `list` and `check` give the first failed read's time | | PASS | 2026-11-22, offline tests (an unreadable list, the time kept over a later check, cleared by a readable list) |
| 89 | 0.5.9 · `✓ Updated` names only the apps whose newer build is installed; an update that left the old version names nothing | | PASS | 2026-11-22, panel-logic tests (all landed, one landed, none landed, one removed meanwhile) |
| 90 | 0.5.9 · Optional, if the author wants MailCraft: install it from its tile, one job, `mailcraft-bin` from the AUR, nothing compiled; it opens, and a second click focuses its window | c0a001d | PASS (user) | 2026-11-22 22:41–22:43, the author: AniCraft and MailCraft installed from their tiles, one job each (*Installing AniCraft…*, *Installing MailCraft…*), `anicraft-bin` 0.2.1-1 and `mailcraft-bin` 0.15.0-1 from the AUR, nothing compiled, each opened after its install (desktop ids `ai.storyteller.anicraft`, `io.github.billsecond.mailcraft`). MailCraft's Google sign-in is blocked by Google, not by OmarCraft |
| 91 | 0.5.9 · An app ArtCraft lists before it has a package is not recorded as seen; the update forgets, once, those recorded by 0.5.8, so MailCraft and AniCraft show as *New* | | PASS | 2026-11-22, offline tests (a hidden last app, the one-time forgetting, the author's 0.5.8 state); on the author's machine see row 87 |
| 92 | 0.5.9 · Upgrade from every earlier release, back online with every tool | fde38a4 | PASS | 2026-11-22, `tests/upgrade-paths.sh` (memory-capped): 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5, 0.5.6 and 0.5.8 all `ok`, online, 22 tools; also on 697532f, before the seen fix |
| 93 | 0.5.9 · Rows (`t`): an app with a newer build reads *Update ready* in red, as a tile shows its red *Update* badge | 10dbbf4 | PASS (user) | 2026-11-25, the author: in rows the five apps read *Update ready* in red |
| 94 | 0.6.7 · Quiet updates are off by default: no command writes ArtCraft's version file until `quiet-updates on` | | PASS | 2026-11-25, offline tests (every earlier command of the suite ran, no file) |
| 95 | 0.6.7 · `on` lists the installed ArtCraft apps only (no community app, no tool beyond ArtCraft), keeps what others wrote, records its own; `status` names them | 2665bb0 | PASS | 2026-11-25, on the author's machine: `quiet-updates on` listed the 17 ArtCraft apps installed (the 16 Craft apps and Craft Anything; not MailCraft, SolidCraft or the tools beyond ArtCraft), each `{"ManagedBy":"OmarCraft"}`, recorded as its own, the second `on` changed nothing; every listed app's binary reads `CRAFT_VERSIONS_FILE` |
| 96 | 0.6.7 · An ArtCraft app it lists offers no update itself; its log says it follows the launcher's choice | 2665bb0 | PASS (user) | 2026-11-25, the author: an ArtCraft app's *Help › Check for Updates* said it follows the version chosen in the launcher, so it does not update itself |
| 97 | 0.6.7 · Installs and removals from OmarCraft keep the list in step; a version file that is not the launcher's never fails a job and is left as it is | | PASS | 2026-11-25, offline tests |
| 98 | 0.6.7 · `off` takes out exactly OmarCraft's entries, and a file left empty goes; the file `CRAFT_VERSIONS_FILE` names is the one used | | PASS | 2026-11-25, offline tests |
| 99 | 0.6.7 · Upgrade from every earlier release, back online with every tool | 2665bb0 | PASS | 2026-11-25, `tests/upgrade-paths.sh` (memory-capped): 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5, 0.5.6 and 0.5.8 all `ok`, online, 22 tools |
| 100 | 0.7 · The author's machine after the update: ArtCraft's list is read from getartcraft.com with ArtCraft's signature, no line in the panel, StencilCraft, LoopCraft and NoteCraft known and hidden | 1c361b5 | PASS | 2026-12-06 15:13, on the author's machine (OmarFolio): the first check after the update read the list (cache format 8, `catalog-list-read` written, no `catalog-problem`, 25 tools), `omarcraft list` prints no warning and names the three as *not packaged yet*; after `omarchy restart shell` the panel answers 22 installed, 3 not packaged, no error, `listUnreadable` false. Before the update the same machine had the built-in list and no warning |
| 101 | 0.7 · The machine that says *Could not read ArtCraft's app list* since 2026-11-28 (updated from 0.5.8 after the list moved): after `omarchy plugin update` and `omarchy restart shell` the line is gone | | n/a | no machine to check it on: on 2026-12-06 the author ran the update and the restart on OmarFolio and said that neither OmarFolio nor his other notebook ever showed the line, and which machine made the handover's screenshot is not known. The case itself is covered by the offline test of the marker 0.5.8 left and by `tests/upgrade-paths.sh` from 0.5.8 (rows 102 and 103) |
| 102 | 0.7 · Each way the list can fail is on record with its reason and has its line once it has lasted a day; the last list read stays; a list with a wrong or missing signature is never used | 1c361b5 | PASS | 2026-12-06, offline tests (the four reasons, the day's wait, the last list kept, a changed byte, a missing, an oversized and a foreign-key signature, a list ending in more newlines); and the real command in a throwaway folder with the list's address answering an error, a wrong signature and nothing: `moved`, `signature`, `unreachable` on record, the check itself succeeding, cleared by the next good read |
| 103 | 0.7 · Upgrade from every earlier release, back online with every tool, ArtCraft's list read (the real list, its signature, the pinned key) | 1c361b5 | PASS | 2026-12-06, `tests/upgrade-paths.sh` (memory-capped): 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5, 0.5.6, 0.5.8 and 0.6.7 all `ok`, online, 25 tools, *ArtCraft's list read*. 0.5.8's own check writes its marker there, and it is gone after the upgrade |
| 104 | 0.7 · `omarchy-plugin-validate` passes and the marketplace's baseline scan reports nothing new | 1c361b5 | PASS | 2026-12-06: `omarchy-plugin-validate` ok; `tests/marketplace-baseline.mjs` on the same tree: review-required, the package-manager capability only (the README's `omarchy pkg drop` and `yay` lines, as 0.6.7), no findings |
| 105 | 0.7.1 · The marketplace review of 0.7.0 (#17199): an app is offered only when it comes with OmarCraft or a list ArtCraft signed named it; after a signature check that fails, an app only an unsigned list named is gone and installs from no command | 5ce06cf | PASS | 2026-12-06, offline tests (the review's case with the real commands: `install`, `job install`, `state`; the update from an unsigned cache; a cache of the signed era kept over an update); the real command in a throwaway folder against the real server: a cache as 0.6.7 left it with one extra app, the list answered with a wrong signature: `signature` on record, the app gone, `install` and `job install` say *unknown app*, and the next good read clears the record; `tests/upgrade-paths.sh`: the eleven earlier releases and 0.7.0 all `ok`, *ArtCraft's list read*; `omarchy-plugin-validate` ok, baseline scan as 0.6.7 |
| 106 | 0.7.2 · Quiet updates list NoteCraft with ArtCraft's own apps; SolidCraft and MailCraft, which do not read the version file, stay out; `status` names NoteCraft; its removal takes its entry out | | PASS | 2026-12-22, offline tests |
| 107 | 0.7.2 · NoteCraft's own build obeys the entry: with OmarCraft's entry it offers nothing and asks nothing; without it, or with only other apps named, it asks | | PASS | 2026-12-22, on the author's machine (OmarFolio): the installed `notecraft-bin` 0.0.41-1, started offscreen in a sandbox (a headless compositor, throwaway folders, no network), three times. No version file: its log shows the check, `latest release check finished: Err("couldn't reach GitHub …")`. `{"apps":{"notecraft":{"ManagedBy":"OmarCraft"}}}`: `NoteCraft follows the launcher's choice (Unknown); no update offered here`, and no check. Only other apps named, as on the machine that day: the check again. Its source says the same (AlienTechSoftware/notecraft at 54e9c1f: `crates/craft-update/src/pins.rs`, `crates/ui-egui/src/update_card/updater.rs`) |
| 108 | 0.7.2 · A check keeps the list in step: an install that had quiet updates on before 0.7.2 lists NoteCraft at its first check, with no job; apps installed or removed outside OmarCraft are followed; an app pinned in the launcher and a file that is not the launcher's are left alone; with quiet updates off a check writes nothing | | PASS | 2026-12-22, offline tests (409 in all, 9 new for rows 106 and 108). Three deliberate breaks, each caught: NoteCraft out of the rule (4 tests fail), no step at a check (3), the step taken with quiet updates off (3) |
| 109 | 0.7.2 · The author's machine (quiet updates on since 2026-11-25; on 2026-12-22 13:25 NoteCraft 0.0.41 offered 0.0.42 while the panel showed no update): after the update and a check the version file names NoteCraft, and NoteCraft opens with no prompt while its newest release is ahead of the package | 49991cf | PASS (user) | 2026-12-22, on the author's machine (OmarFolio). 13:51: the build installed (the README's development steps, no shell restart: no `.qml` changed); its first check added NoteCraft's entry to the version file, the only change in it (18 apps), and `quiet-updates status` names NoteCraft. 13:53, the author: NoteCraft opened and the prompt did not appear, while NoteCraft's 0.0.42 (released 12:50) was still ahead of `notecraft-bin` 0.0.41-1; its log at that start: `NoteCraft follows the launcher's choice (Unknown); no update offered here` |
| 110 | 0.7.2 · Upgrade from every earlier release, back online with every tool, ArtCraft's list read | d0bdc7a | PASS | 2026-12-22, `tests/upgrade-paths.sh` (memory-capped, from the local branch): 0.1.0, 0.2.0, 0.5.0, 0.5.1, 0.5.2, 0.5.3, 0.5.4, 0.5.5, 0.5.6, 0.5.8, 0.6.7, 0.7.0 and 0.7.1 all `ok`, online, 25 tools, *ArtCraft's list read* |
| 111 | 0.7.2 · `omarchy-plugin-validate` passes and the marketplace's baseline scan reports nothing new | d0bdc7a | PASS | 2026-12-22: `omarchy-plugin-validate` ok; `tests/marketplace-baseline.mjs` (marketplace at e500d94): review-required, the package-manager capability only (the README's five `omarchy pkg drop` and `yay` lines, as 0.7.1), no findings |
