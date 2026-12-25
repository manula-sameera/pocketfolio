# Working on PocketFolio

- Documentation is part of every change. Update the matching file in `docs/` in the same commit as the work.
- Record each decision in `docs/decisions.md` with its date and reason. Do not rewrite old entries; add a new one that replaces them.
- Raise both parts of `version` in `pubspec.yaml` in every pull request that changes the app. Merging into `main` publishes a release. See `docs/releases.md`.
- Add a library, model, font or data set to `docs/third-party.md` before using it. Check its licence file at the exact version.
- Keep the base app small. Anything large and optional is a download, not a bundled file.
- User documents never leave the device. Network access is for optional downloads and app updates only.
- Put every piece of interface text in the translation files. Never write it directly in a widget.
- Process PDFs one page at a time.
- Do not commit test pages unless their licence allows redistribution.
