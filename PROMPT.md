# Prompt

How to start building yfme in a new repository.

1. Make an empty GitHub repository called `yfme`.
2. Put everything in this folder at its root, commit and push.
3. Give your agent access to it and paste this:

---

> Build **yfme**, "your fav me": one private chat with yourself, on every device you own. Drop anything into
> it, of any size: reels, videos, photos, files, whole folders, links, voice notes, text, and whatever you
> copy. Find it anywhere in seconds, even by a word spoken in a video. It runs on Android, iOS, Windows,
> macOS and Linux, with no account and no server.
>
> **Deliver everything in one go.** The result is a **draft GitHub release `v1.0.0`** in this repository with
> all the work done: every screen and every feature in `docs/spec.md`, and an installable build for all five
> systems. Do not split it into smaller releases, do not leave a feature for a next version, and do not stop
> to ask whether to continue. I will open the draft release, install it and use it.
>
> **Read in this order before writing code:** `AGENTS.md`, `docs/spec.md`, `docs/architecture.md`,
> `docs/design.md`, `docs/plan.md`, `docs/findings.md`, and the README files in `reference/`. Then look at every
> picture in `prototype/screens/`: that is exactly how the app must look.
>
> **Start from the code in `reference/`.** It is tested: `core` pairs, syncs and moves files, `saver` saves
> videos from links, and `smart` reads pictures, hears speech and finds by meaning. Move it into the app the
> way the plan says. Do not write those parts again from nothing.
>
> **Then work through `docs/plan.md` from F1 to Z3.** For each task: write its tests first, build it, run all
> checks in `AGENTS.md`, commit, tick its box, and add an entry in `docs/progress/`. Keep the file names and
> interfaces exactly as written, because later tasks use them. If you can run helpers, do group F yourself
> first, then give each helper one group at a time, on its own branch, with only that group's folders to
> edit, and merge each group when its checks pass.
>
> **Look at what you build.** Make pictures of every screen with the test helper and compare them with the
> prototype side by side. Fix every difference you can see.
>
> **No device at hand?** Use the Windows, macOS and Linux machines of GitHub Actions to build and test on
> those systems. For what needs a real phone, finish the code, test the rest, and write the exact check in
> `docs/device-tests.md`. Keep going.
>
> **Something in the plan does not work?** Write what you saw in `docs/findings.md`, use the closest way that
> does work within the rules in `AGENTS.md`, and keep going.
>
> **You are finished when** every box in `docs/plan.md` is ticked, all checks and builds are green on the same
> commit, no page has a dead button or placeholder, and the draft release `v1.0.0` has every file attached.
> Then send me the link to the draft release, what is in it, and the list from `docs/device-tests.md`.

---

If the agent stops before that, paste:

> Read `AGENTS.md` and `docs/progress/`, then continue `docs/plan.md` from the first unticked box. Keep going
> until the draft release `v1.0.0` is ready with everything in it.
