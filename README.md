# Zaki

A small animated character that lives on your Mac desktop. Talk or type to it from any app; it answers aloud
and can do things on the Mac. Its brain is the `claude` CLI you already have installed and signed in.

    ./build.sh && open build/Zaki.app

Needs macOS 14+, the Xcode Command Line Tools, and Claude Code.

| Do this | To |
|---|---|
| Hold ⇧⌥Space, speak, let go | Talk |
| Tap ⇧⌥Space, or click Zaki | Open or close the chat |
| Esc | Stop the current task, or close the chat |
| Drag | Move it (it remembers where) |
| Throw it | Watch it bounce off the screen edges |
| Hover over it | Pet it |
| Ask for a trick ("do a backflip"), or right-click, Do a Trick | See one of 14 tricks |
| Right-click, or the menu bar face | Settings: voice, language, model, connectors, open at login |

## What it can do without asking

Claude Code's default permission mode applies, with your home folder as the working folder: reading files and
read-only commands run without asking; anything else shows an Allow/Deny card with the exact command. "Allow in
this chat" lasts until New Chat. Reads of `.env`, `~/.ssh`, `~/.aws`, `~/.config` and keychains are blocked.
Your own Claude Code settings, hooks and allow-lists are not loaded.

Speech is recognized on the Mac. Your message, the name of the app in front, and whatever Zaki reads to answer go
to Claude under your account.

## Animations

When idle with the chat closed it does a trick or takes a short walk every 18 to 40 seconds. Turn that off with
"Tricks on His Own"; it is also off while macOS Reduce Motion is on. To add a trick, add a case to `Act` in
`Acts.swift` and its choreography in `perform`; the menu, Claude and the checks pick it up.

## Code

- `Brain.swift`: runs the CLI and speaks its stream-json protocol, including permission requests
- `Character.swift`: moods, spring animation, drawing
- `Acts.swift`: tricks, props and particles
- `Voice.swift`: microphone to text, and reading replies aloud
- `AppModel.swift`: conversation state and which mood to show
- `ChatView.swift`, `App.swift`: chat window; floating panels, hotkey, menu

## Checks

    build/Zaki.app/Contents/MacOS/Zaki --selftest        # parsing, tricks, then real conversations (uses your Claude plan; add --offline to skip)
    build/Zaki.app/Contents/MacOS/Zaki --demo FOLDER     # approval card end to end, saves pictures
    build/Zaki.app/Contents/MacOS/Zaki --render out.png  # every mood in one picture

macOS ties microphone and other permissions to the exact build, so it may ask again after a rebuild.

## Video

`video/make.sh` renders the promo film from the same character code, with a synthesised soundtrack. It needs ffmpeg
and python3 with numpy.

## License

[MIT](LICENSE)
