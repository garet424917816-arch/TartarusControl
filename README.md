# Tartarus Control

A native macOS menu bar app for the **Razer Tartarus V2**: key remapping, per-app profiles, macros and RGB lighting. It does not use Razer Synapse, a kernel extension or root access.

Tartarus Control is an independent project and is not affiliated with or endorsed by Razer.

![Key bindings and the key editor](docs/images/customize.png)

## Features

- **Remapping:** every key, the D-pad, the thumb button and the scroll wheel. A key can send a key combination, a sequence, a mouse button or a macro, switch the profile, or open an app.
- **Hypershift:** a second layer of bindings while a key is held.
- **Profiles:** switch automatically with the active app, or with a window inside an app (for example, Camera Raw inside Photoshop). Import and export as JSON.
- **Macros:** record the keyboard and mouse buttons, edit steps, and use recorded, fixed, random or no delays.
- **Lighting:** built-in effects, plus Fire, Wheel, Tidal and Wave 2 drawn by the app, a gradient editor and per-key colors. Lighting can turn off with the display or when idle.
- **Key ripples:** rings of light spread from every key you press, on top of the current effect. They can be dark, light or colorful, and you can set their speed, width and number. They work with every effect except Off and Reactive.
- **Languages:** English and Ukrainian.

The app makes no network connections. Profiles and logs stay on your Mac in `~/Library/Application Support/TartarusControl`.

## Screenshots

| | |
|---|---|
| ![Hypershift layer](docs/images/hypershift.png) Hypershift: a second layer of bindings | ![Lighting effect with key ripples](docs/images/lighting.png) Lighting: an effect with key ripples |
| ![Gradient editor](docs/images/gradient.png) Gradient editor | ![Per-key colors](docs/images/key-colors.png) Per-key colors |
| ![Macro editor](docs/images/macros.png) Macro editor | ![Key ripples, animated](docs/images/ripples.gif) Key ripples: dark, then colorful |

<img src="docs/images/menu-bar.png" alt="Menu bar panel" width="300">

## Requirements

- macOS 15 or later on Apple Silicon.
- Razer Tartarus V2 (USB ID `1532:022B`). This is the only model it supports and the only one it was tested with. The Tartarus Pro and other models will not work.

## Installing

1. Download the zip from Releases, or build the app yourself (see below).
2. Move `TartarusControl.app` to `/Applications` and open it.
3. The app is not notarized by Apple, so macOS blocks a downloaded copy on first launch. Go to System Settings > Privacy & Security and click Open Anyway. Only do this for a copy you trust.
4. Grant both permissions in System Settings > Privacy & Security:
   - **Accessibility:** to replace the keypad's key presses with your bindings.
   - **Input Monitoring:** to read the keypad.
5. Restart the app after granting Input Monitoring.
6. Click the icon in the menu bar (the app has no Dock icon) and open the window to edit your bindings.

When run from `/Applications`, the app registers itself to launch at login. You can turn this off in the menu bar panel.

Quit other software that remaps the same keypad, such as SteerMouse. Two remappers running at once produce wrong keys.

The first profile has starter bindings: for example, key 01 types A, key 02 is Command-S and key 20 is Space. Change or clear them in the window.

Only import profiles from people you trust: an imported key can open any installed app.

## Building

Requires Swift 6 (Xcode or the Command Line Tools).

```bash
git clone <this repository>
cd TartarusControl
./Tools/build-app.sh      # creates build/TartarusControl.app
```

### Signing

By default the app is signed ad-hoc, and macOS asks for both permissions again after every rebuild. To keep them, use a permanent certificate:

1. In Keychain Access choose Certificate Assistant > Create a Certificate, type Code Signing, self-signed root.
2. Build with its name:

```bash
TARTARUS_SIGN_IDENTITY="My Certificate" ./Tools/build-app.sh
```

## How it works

- A `CGEventTap` intercepts key events. Events from the Tartarus are recognized by the sender ID of the underlying HID event, so your main keyboard is untouched. This uses two undocumented system functions (`CGEventCopyIOHIDEvent` and `IOHIDEventGetSenderID`), so a future macOS release could break it.
- While the engine is running, the app takes over the keypad's mouse interface to read the scroll wheel. If another app already holds it, the wheel works as it does from the factory.
- Lighting is sent as USB control transfers, in the device's normal mode.
- The editor window is a separate process that runs only while it is open.

## Known limits

- Apps that read raw HID input, such as some games and Wine or Proton, do not see the remapped keys.
- Bindings do not work on the login screen, and need a few seconds after you log in.
- A held scroll wheel click is released automatically after 20 seconds.
- CapsLock cannot be held, because macOS does not report its release.
- While key ripples are on, the app draws the built-in effects itself, so they can look slightly different from the ones the keypad draws.

## Reporting a problem

Open an issue with your macOS version, the steps, and the relevant lines of `engine.log` from `~/Library/Application Support/TartarusControl`. The logs are written in Ukrainian and do not record what you type. They do contain profile names, and `activation.log` also contains the apps you switch to and window titles, so check a log before posting it.

## Credits

Made by Serhii Redkov with a lot of help from [Claude Code](https://claude.com/claude-code).

## License

The source code is licensed under GPL-2.0, see [LICENSE](LICENSE). Some artwork belongs to Razer and is not covered by it, see [NOTICE.md](NOTICE.md).
