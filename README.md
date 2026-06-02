# midikeyboard

midikeyboard is a native macOS virtual MIDI keyboard. It creates a CoreMIDI virtual source named `MIDIKeys Virtual Keyboard`, lets you play notes from the computer keyboard or on-screen piano, and lets you edit the key-to-note layout.

## Features

- Virtual CoreMIDI source for DAWs, synths, and MIDI monitor apps.
- QWERTY key playback with note-on/note-off handling and repeat suppression.
- Clickable on-screen piano.
- Click-to-remap workflow: choose a computer-key square, then click a piano note or unassign it.
- Detects the current macOS keyboard layout and uses staggered physical rows in the on-screen keyboard.
- Customizable key mappings with persisted velocity, MIDI channel, octave shift, and presets.
- Named layout presets saved as transferable JSON files in `~/Documents/midikeyboard Presets`.
- Optional background keyboard interception so mapped keys can keep driving the virtual MIDI source while other foreground app keystrokes are blocked.
- Customizable background keyboard toggle shortcut, defaulting to `Command + K`.
- JSON import/export for sharing or backing up layouts.
- Escape key and toolbar button for all-notes-off.

## Build

To create a directly runnable SwiftUI `.app` bundle:

```sh
Scripts/build-app.sh
open .build/release/midikeyboard.app
```

The SwiftUI source can also build as a Swift Package executable:

```sh
swift build
swift run midikeyboard
```

If you see Swift errors such as `this SDK is not supported by the compiler`, install/select a matching Xcode or Command Line Tools release, then rerun the build.

## Use

1. Start midikeyboard.
2. In your DAW or synth, select `MIDIKeys Virtual Keyboard` as a MIDI input source.
3. Click the play area in midikeyboard and press mapped computer keys.
4. To remap visually, click a key square in the computer keyboard grid, then click a note on the piano.
5. To unassign a key, click its square and choose Unassign.
6. To save a transferable layout preset, enter a preset name and click Save. Presets are written to `~/Documents/midikeyboard Presets`.
7. Use Reset in Presets to restore the detected default layout.
8. Turn on Background keyboard if you want mapped keys to keep playing, even when they are pressed with modifiers, while another app is frontmost. Foreground apps are prevented from receiving keyboard commands. The global toggle shortcut defaults to `Command + K`; use Customize in the Background keyboard section to record a different shortcut.

The default layout is the bundled FL Studio preset.

macOS may require Accessibility or Input Monitoring permission before background interception can receive keyboard events. When Background keyboard is enabled, midikeyboard attempts to consume keyboard events before other apps receive them; macOS may still reserve or protect some system-level shortcuts.
