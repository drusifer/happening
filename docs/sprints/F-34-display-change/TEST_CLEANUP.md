# F-34 test cleanup

The user approved removing ten redundant or empty tests alongside the
display-change fix. The new safeguard and failure-recovery tests are retained.

| Removed | Count | Coverage retained |
| --- | ---: | --- |
| Two identical hidden-state tests in `strip_controller_test.dart` | 2 | One identical case still covers ignoring collapse, expand and hover while hidden, then showing the strip. |
| `app/test/app_test.dart` | 7 | Six equivalent cases live in `features/timeline/timeline_focus_controller_test.dart`: mode delegation, send, restore, auto-restore, timer reset and notifier values. The seventh tested an empty initialize method; initial state is already covered in the dedicated suite. |
| Standalone `window_service_display_change_repro_test.dart` | 1 | `window_service_display_loop_test.dart` covers a changed probe with no native display event, metrics refresh, a fresh read and resize to width 1280. |

Kept the two visual goldens (known baseline failures), the five macOS-only
redirect-handler tests skipped on Linux, and similar strategy tests using
different platform fixtures. Those provide distinct coverage.
