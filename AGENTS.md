## Code Comments

- Default: no comments.
- `///` doc comments: only on `public`/`open` API (per SwiftLint `missing_docs`).
- `//` allowed only for non-obvious "why": framework quirks, workarounds,
  hazards (ordering/concurrency/lifetime), rejected alternatives.
- Never comment what the code already says — rename/refactor instead.
