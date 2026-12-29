# Stride project workflow

Use Git for every code update in this project.

- Inspect `git status`, existing branches, and recent commits before changing files.
- Keep `main` as the release baseline. Use descriptive `feature/`, `fix/`, or `chore/` branches for new work, with focused commits that explain the changes. Preserve uncommitted user changes. Do not rewrite history or force-push.
- Run `python3 Tests/verify_project.py` and, from `CloudServer`, `npm run check` and `npm test` before calling a change verified. On a Mac, also build and test the iOS app in Xcode when feasible. Report anything not tested.
- Never commit secrets, private Apple keys, signing credentials, real .env files, local build output, or personal fitness data. Use .env.example for templates.
- Keep the existing offline-first design: free usage must not require login or a cloud service; paid sync requires active entitlement and explicit consent.
- Review diffs, commit completed changes, and report commit IDs. Integrate approved, tested changes into main without discarding other work.
- Push only to a user-authorized Git remote. If no remote is configured, retain the repository and update the saved Git bundle as a portable backup of the commits and refs.
