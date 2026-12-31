# FRAME

A black and white iPhone camera that shows composition frames while you take photos and videos. iOS 17 or later. Liquid Glass appears on iOS 26 and later; older versions get a frosted look.

## Install from a Windows PC

1. Create a free account at github.com and make a new repository. Private is fine.
2. Upload everything in this folder, including `.github`. If the upload page skips `.github`, choose **Add file > Create new file**, name it `.github/workflows/build.yml`, and paste in the contents of that file.
3. Open the **Actions** tab. The build starts by itself. When it has a green tick, open it and download **FRAME**. Unzip it to get `FRAME.ipa`.
4. Install Sideloadly on the PC, connect the iPhone by cable, drop in `FRAME.ipa`, and sign in with an Apple ID.
5. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**, then trust your Apple ID in **Settings > General > VPN & Device Management**.

With a free Apple ID the app stops opening after 7 days and has to be installed again. A paid Apple Developer account lasts a year and is needed for the App Store.

## Install from a Mac

Open `Frame.xcodeproj` in Xcode 26 or later. Under **Signing & Capabilities**, choose your team and change the bundle identifier to something of your own. Connect the iPhone and press Run. The Simulator has no camera.

## Where things are

| Folder | What it does |
| --- | --- |
| `Frame/Core` | Frame geometry, scene suggestions, ND maths, sample pictures |
| `Frame/Camera` | Camera, photos, video, scene detection |
| `Frame/Views` | Screens and controls |

To add a frame: add a case to `FrameID`, its text to `Composition.all`, its lines to `GeometryBuilder.raw`, a picture to `SampleArt.draw`, and the scenes that suggest it to `SceneKind.frames`.

## What ND can and cannot do here

An iPhone has no glass filter inside. FRAME darkens the shot by lowering ISO first, then using a faster shutter. That controls brightness, but a faster shutter means less motion blur, which is the opposite of what glass ND gives you. In Film mode the app tells you when a clip-on glass ND would help, and how strong.
