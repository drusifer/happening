# Software development lifecycle

## 1. Toolchain and environment

Happening is a Flutter desktop app with a native Linux GTK/C++ runner and a separate Dart OAuth proxy. The existing build interface is GNU Make, with `Makefile.windows` providing Windows settings. Agents use `bobp make`; there is no mise or Task configuration. This document describes the current process without changing it.

| Component | Current baseline |
| --- | --- |
| App | `app/pubspec.yaml` and committed `app/pubspec.lock`; version source is `app/assets/version.txt`, currently 1.6.1. |
| Working SDK | Local `$HOME/flutter` reports Flutter 3.50.1 stable / Dart 3.14.0. `FLUTTER` and `DART` Make variables default to commands on PATH and can be overridden. |
| Flatpak SDK | Working manifest `flatpak/works.gs.happening.yml` pins Flutter 3.50.1. This is an uncommitted correction; the older 3.47.7 pin supplies incompatible Dart 3.13.5. |
| Native Linux | Clang/C++, CMake, Ninja, pkg-config and LLD; GTK 3, libsecret, GStreamer, WebKitGTK 4.1 and libsoup 3 development packages. The Makefile prefers `/usr/lib/llvm-22/bin` when present. |
| macOS / Windows | Xcode and CocoaPods on macOS; Flutter Windows desktop prerequisites, Visual Studio C++ tools, Windows SDK, PowerShell and GNU Make on Windows. These platforms are not freshly verified in this session. |
| Proxy | `proxy/pubspec.yaml` and `proxy/pubspec.lock`; declared Dart constraint `>=3.3.0 <4.0.0`. |
| Helpers | Python 3 for repository scripts; no Python environment manifest. Root npm metadata contains ancillary Codex tooling, not app build tasks. |

## 2. Setup

Install the platform prerequisites, Git, GNU Make, Python 3, the Bob Protocol CLI and a compatible Flutter SDK on PATH. Then run `bobp make setup`. Setup installs the repository pre-commit hook, fetches city data, invokes the platform setup script and resolves app packages. It uses the network and is not an OS package installer.

Linux and macOS setup scripts clone the moving Flutter stable branch into `$HOME/flutter` when absent; they do not enforce the working 3.50.1 version. The Windows fallback clones stable into `.flutter/flutter`. Select and verify the intended compatible SDK before setup. Toolbox Linux setup also checks a browser handler shim for OAuth.

Use `bobp make help` to discover targets. There is no `install` target. `Makefile.windows` currently defaults Python to an Inkscape installation path; override `PYTHON` with an available Python executable where necessary.

## 3. Build and verification commands

`bobp make` captures output in `build/build.out` and posts status to `agents/CHAT.md`. Avoid concurrent wrapper commands: a long-running app and another command can overwrite or intermix that shared output. Preserve incident logs separately when needed.

| Command | Behavior / output |
| --- | --- |
| `bobp make run-linux` | Runs Flutter on Linux with `GDK_BACKEND=x11` and the selected LLVM PATH. |
| `bobp make run-macos` / `run-windows` | Runs the corresponding desktop target; Windows removes its ephemeral build directory first. |
| `bobp make test` | `flutter test --coverage` in `app`; accepts `FILE` and Flutter `ARGS` overrides. |
| `bobp make test FILE=test/path_test.dart` | Runs a focused app test file. |
| `bobp make win-test` | Analysis followed by app tests. |
| `bobp make test-watch` | Coverage tests in watch mode. |
| `bobp make integration-test-linux` | Flutter integration tests on Linux/X11; the target selects the available Mutter Xwayland authority file. |
| `bobp make integration-test-macos` / `integration-test-windows` | Platform integration tests. |
| `bobp make analyze` | Flutter analysis of app source, tests and integration tests when present. |
| `bobp make lint` | Style analysis, Dart Code Linter metrics/unused-file checks and formatting verification. |
| `bobp make format` | Formats `app/lib` and `app/test`. |
| `bobp make update-goldens` | Regenerates `app/test/goldens` references; review image changes deliberately. |
| `bobp make test-tools` | Python unit tests for `agents/tools/test_*.py`. |
| `bobp make build-linux` / `build-macos` / `build-windows` | Release build for that platform. Linux output is `app/build/linux/<arch>/release/bundle`. |
| `bobp make clean` | Runs `flutter clean` in `app`. |

`run` and `integration-test` print dispatch guidance; use a platform suffix. There are no `test-q`, `distclean`, generic `build`, or `security-scan` targets. App targets depending on the package stamp run `flutter pub get` when the app manifests change.

## 4. Dependency management

Change app dependencies in `app/pubspec.yaml` and retain the resolved `app/pubspec.lock`. The package prerequisite on app targets resolves changed manifests; setup also resolves packages. Review manifest and lockfile changes together. Proxy dependencies use their separate manifests and `bobp make proxy-setup`.

Neo owns application dependencies and implementation; Tank owns build mechanisms and environment documentation. Toolchain and packaging changes need their corresponding review and platform verification. Do not introduce a new package manager or build layer as incidental refactoring.

## 5. Quality gates and known baseline

Use focused regression tests while implementing, followed by the complete app tests and lint gate. Run `test-tools` for changes to Python tooling, and relevant native build/integration checks for platform behavior. A behavior-preserving refactor needs a green baseline before extraction; existing failures must be repaired or resolved through explicit triage, not treated as a general waiver.

Pre-sprint diagnostic evidence recorded 622 passing tests, 5 platform skips, and 2 golden failures in `app/test/goldens/timeline_strip_golden_test.dart` (`build/freeze-diagnostics-tests.out`). During the F-35 reliability sprint, Phase 1 repaired the golden baseline and Phases 2–9 completed all code/test work through `build/f35-phase9/full-test.out` (**730 PASS / 5 macOS OAuth skips / 0 FAIL**), `build/f35-phase9/lint.out` (`bobp make lint` exit `0`: `0` analyzer warnings, `0` unused files, `125/0` formatted; 4 retained pre-existing complexity warnings in `AsyncGate.send`, `WindowService._onDisplayChangedInner`, and calendar helpers), and `build/f35-phase11/build-linux-clean.out` (`bobp make build-linux` exit `0` after reverting the disposable Phase 11 spike toggle). No production or Dart test files changed after Phase 9.

The idle/suspend timeline freeze remains a reliability incident until real-hardware soak closes. Earlier incident forensics showed a plain native repaint request did not restore updates (draw counter `5741`), while a debugger frame-clock thaw (`1 -> 0`) resumed drawing (`5810`). F-35 isolated `66s` headless `mutter` Xwayland runs in Phases 11–12 (`docs/sprints/F-35-reliability/NATIVE_FINDING.md`, `PHASE12_UAT_RESULTS.md`) confirmed clean `DOCK`/`55px` strut reservation, steady `10s` `TimelinePainter` paints, and `AppDiagnostics`/`HappeningDiagnostics` progression in clean release and debug runs (`build/f35-phase12/{release,debug}/`). However, `app/integration_test/` does not exist (no automated suite behind `bobp make integration-test-linux`), `xdotool`/`xwininfo` are unavailable for native pointer simulation here, and user-scheduled real-hardware sleep/wake (`20` cycles) and `48h` soak remain **`PENDING`**; dependable unattended-use readiness stays withheld. See [the reliability review](TIMELINE_RELIABILITY_REVIEW.md) and [freeze diagnostics](FREEZE_DIAGNOSTICS.md).

The installed pre-commit hook runs Gitleaks on staged changes with `.gitleaks.toml`, then checks filenames for Windows compatibility. Gitleaks 8.30.1 is installed and has passed earlier commits. Follow the user's instruction to rely on this automatic check; do not add redundant scans or manually search source for credentials.

## 6. Change workflow and ownership

Requests and incidents enter through the user and shared team records. Use the agreed sprint plan in `task.md`, distinguish defect fixes from behavior-preserving refactors, and retain existing working-tree changes from other contributors. Morpheus owns architecture, Neo implementation, Trin verification, Smith user acceptance, Tank build/environment mechanisms and Oracle documentation coordination.

The current reliability sprint is local-first. Existing uncommitted diagnostics, review notes and the Flatpak SDK correction must be preserved. The local app instance, PID 237798 at this checkpoint, is being observed and must remain untouched unless its owner directs otherwise.

Current work authorizes planning, implementation and local verification. There is no new authorization to commit, push, merge, tag, install a package or deploy this sprint's changes. Earlier release actions are complete. Source-control publication and release actions remain owner-directed; do not infer a new release from this refactor request.

## 7. Versioning and distribution

Use the existing procedure: `bobp make set-version VERSION=X.Y.Z`, or `bobp make sync-version` to propagate the current version. `app/assets/version.txt` is authoritative; the script synchronizes app metadata, pubspec version and the MSIX four-part version. It expects a plain semantic version without a build suffix.

The script also attempts Snap metadata synchronization, but the current `'0.5.3+1'` value does not match its numeric-only replacement regex. This is an existing gap. Flatpak AppStream release entries in `flatpak/works.gs.happening.metainfo.xml` require manual version/date maintenance. Do not claim all distribution metadata is automatically synchronized.

| Command | Artifact / prerequisite |
| --- | --- |
| `bobp make dist` / `dist-linux` | Builds Linux, then writes `dist/happening-<version>-linux-<arch>.tar.gz`. |
| `bobp make dist-flatpak` | Builds the app from source in Flatpak; writes `dist/happening-<version>-linux-<arch>.flatpak`. |
| `bobp make dist-macos` | Creates the versioned DMG from the existing release `.app`; run `build-macos` first. |
| `bobp make dist-windows` | Builds Windows and creates the versioned ZIP. |
| `bobp make dist-windows-msix` | Builds Windows, runs `msix:create` and copies the versioned MSIX into `dist`. |
| `bobp make dist-proxy-linux` | Resolves proxy packages and compiles a versioned executable into `dist`. |
| `bobp make export-proxy-image` | Builds a local proxy container image and exports a versioned tar archive into `dist`. |

Flatpak uses GNOME Platform/SDK 51 and the LLVM 22 extension. The target ensures the user Flathub remote and Builder installation, downloads dependencies and uses `build/flatpak/{state,repo,app}`. In Toolbox it invokes host Flatpak through `flatpak-spawn --host`. Packaging includes the app, not the proxy. Building is not an installation or deployment.

The working 3.50.1 manifest has successfully produced `dist/happening-1.6.1-linux-x64.flatpak`; interactive installation/smoke verification and native freeze acceptance are outstanding. Preserve the user's existing system Flatpak installation when planning a later upgrade; the target's printed user-install example does not establish its installation scope. No 1.6.1 tag was created by this checkpoint.

## 8. CI and deployment

No checked-in CI workflow was found during this baseline inspection. Verification currently depends on the local commands above; this document does not establish an automated green gate.

`dist-macos-appstore` archives, exports and uploads through Xcode and requires App Store Connect configuration. `deploy-forgejo` exports the proxy image and invokes `$HOME/Projects/pi-patch/cluster/scripts/forgejo-publish.sh`, an external adjacent-repository publisher. These are publishing operations, not ordinary local checks. They are outside the current reliability sprint authorization and were not executed.

Before any later deployment, complete local acceptance, obtain the owner's release direction, verify the chosen artifact and installation scope, and record the observed outcome. Never substitute a successful build for a working deployed application.

## 9. Known deviations and gaps

- The app's declared SDK minimum `>=3.5.0` understates the resolved dependency requirement for Dart 3.14.0; SDK selection is not uniformly pinned across setup paths.
- Pre-sprint golden failures were repaired in F-35 Phase 1 (current verified suite: `730 PASS / 5 macOS OAuth skips / 0 FAIL`, lint exit `0`). Remaining verification gaps: `app/integration_test/` does not exist (`integration-test-linux` has no suite), macOS/Windows native targets were not locally built or run in this Linux session, and user-scheduled hardware sleep/wake + `48h` soak remain `PENDING`.
- No standard `install`/`distclean` targets or checked-in CI gates exist; Windows has a machine-specific Python default.
- Snap version propagation and manual Flatpak release metadata need attention in an explicitly scoped release task.
- Bob Protocol inventory reports `0.4.0` against installed CLI `0.5.1`. No protocol/tooling update was performed during this sprint.

## 10. Conformance and maintenance

Tank maintains this document against actual Make targets, platform setup scripts and package manifests. Stage0/Stage3 conformance checks keep the workflow and remaining gaps explicit; this is not a clean-checkout rebuild, install certification, or unattended-use release approval.

For environment verification, use the existing setup, test and lint targets, relevant platform build/integration checks and native acceptance scenarios; record exact results and remaining exceptions. Do not clean the active incident workspace or interrupt its app (`PID 237798` at incident capture) merely to perform this documentation check. Resolve baseline failures before behavior-preserving extraction, and update this document when the build process changes.

Last verified: 2026-12-05 by Tank against F-35 reliability sprint local working tree (`Makefile`, `app/pubspec.{yaml,lock}`, `app/lib` imports, `build/f35-phase9/{full-test,lint}.out`, `build/f35-phase11/build-linux-clean.out`, and `build/f35-phase12/{release,debug}/`; without `clean`/`install` or interrupting observed incident workspace).
