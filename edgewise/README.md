# Edgewise

A Mac menu bar app that turns the edges of your trackpad into controls while you hold one key.
Let go, and it is a normal trackpad again.

Inspired by [this short](https://youtube.com/shorts/6cSkyeH_jl4) about ZincWolf Trackpad. The code, name and look are original, and it is not connected to ZincWolf.

| Hold Right Option, then… | What happens |
| --- | --- |
| Slide along the right edge | Volume |
| Slide along the left edge | Screen brightness |
| Slide across the top, then lift | Runs one of your buttons |
| Slide along the bottom | Skips back or forward in a video |
| Tap the top edge | Play / Pause |
| Tap the top right corner | Mute |
| Draw a shape in the middle | Runs the action you chose for it |

The hold key, buttons and shapes can all be changed in Settings, and you can draw your own shapes.

## Install

Needs macOS 13 or later and a built-in trackpad or Magic Trackpad.

1. On GitHub, open **Actions → Edgewise Mac app**, pick the latest run, and download **Edgewise** under Artifacts. You need to be signed in to GitHub.
2. Unzip it until you see `Edgewise.app`, and move that to Applications.
3. Open it. macOS will block it, because it isn't signed with a paid Apple developer account. Go to **System Settings → Privacy & Security**, scroll down and choose **Open Anyway**.
4. Turn on Edgewise under **Accessibility** when asked.

To build it yourself, install Xcode and run `scripts/build.sh`. The app appears in `dist/`.

If you replace the app with a newer build, macOS may stop trusting it. Remove Edgewise from the Accessibility list, then add it again.

## Good to know

- Finger positions and brightness use private Apple frameworks, because there is no public way to do either. That rules out the Mac App Store, and a macOS update could break them.
- Nothing leaves your Mac. The app makes no network connections, and only looks at key presses while the hold key is down.
- Skipping sends arrow keys (or J and L) to the app in front, so click the video first.

## Code

- `Sources/EdgeCore`: gestures and shape matching, with tests in `Tests/`
- `Sources/CMultitouch`: reads finger positions
- `Sources/Edgewise`: the app itself
