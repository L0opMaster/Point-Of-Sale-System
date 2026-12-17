# How to use these prompts

One file = one Claude Code session. Open a **new** session for each stage, at the repo root, and paste:

> Read `MenaLeabTest/frontend_flutter_mobile_app/prompts/00_README_RULES.md`, `MenaLeabTest/frontend_flutter_mobile_app/PROGRESS.md`, then do **only** `MenaLeabTest/frontend_flutter_mobile_app/prompts/<stage file>`.

Run the stages in order. Do not start a stage until the previous one is marked DONE in PROGRESS.md. The full project background is in `../BUILD_PROMPT.md`; read only the sections a stage names.

## Rules for every session (keeps the context from filling up)

1. **Read little.** Never open a file over about 400 lines in full. Use `grep -n` to find the part you need, then read just those lines. Never read `*.g.dart`, `generated/`, `build/`, `pubspec.lock` or the `.arb` files in full.
2. **Copy with shell, not by reading.** To copy a file from `frontend-flutter-pos` use `cp` and `sed` (package rename `frontend_flutter_pos` to `frontend_flutter_mobile_app`). Do not paste copied code into the chat.
3. **Small batches.** Do one screen or one service at a time, run `flutter analyze` on just those files, fix, and move on.
4. **Keep command output short.** Pipe through `tail -20` or `grep`. Never print whole analyzer output or whole test logs.
5. **No subagents** unless the stage file says so.
6. **Stop at the stage's "Done when" list.** Do not start the next stage, even if there is room left.
7. **Before ending**, update `PROGRESS.md` (see the template in it): what was finished, what is half done, exact file names, and any problem found. The next session knows only what is written there.
8. If you notice the session is getting long (many large files read, many long outputs), stop, update PROGRESS.md with status PARTIAL and the exact next step, and tell the user to start a new session.
9. Do not edit `frontend-flutter-pos` or `backend-spring-boot` unless the stage says so. Do not commit unless asked.
10. Never say printing works unless it was tested on a real printer. Say "untested on hardware" instead.
