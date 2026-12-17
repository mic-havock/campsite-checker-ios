# Kamp Scout for iOS

Native iOS app for [Kamp Scout](https://kampscout.com). It searches Recreation.gov campgrounds through the same API as the website.

This version covers campground search, campground details, and campsites. Open a campsite for its photos, attributes, availability calendar, and email alerts. Wilderness permits are the next screen to build.

## Related projects

- Web app: [mic-havock/campsite-checker](https://github.com/mic-havock/campsite-checker)
- API: [mic-havock/ridb-backend](https://github.com/mic-havock/ridb-backend)

## Open the app

Requirements: Xcode 27.3 on macOS, targeting iOS 26.

1. Open `KampScout.xcodeproj`. Close and reopen it if Xcode was already showing a missing KampScoutKit package.
2. Select the Kamp Scout target and choose your signing team.
3. Run on a simulator or a device.

The first build writes `AppIcon.png` from `scripts/generate-app-icon.py`. You can also run that script yourself before opening the project.

The app talks to `https://api.kampscout.com/api` by default. Use the API button in the search screen to point at a local backend instead, for example `http://127.0.0.1:3000/api` from the simulator. Local HTTP is allowed only for local networking.

## Shared library

`KampScoutKit` is a Swift package in the `KampScoutKit` folder. The Xcode app links that folder as a local package. You can test the API client without Xcode:

```bash
swift test --package-path KampScoutKit
```

The package needs Swift 6.
