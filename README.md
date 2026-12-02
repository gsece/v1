# V1

iOS app for mapping personal climbing spray walls and setting routes on them.

> V1 is in early, active development and hold detection is still being
> trained. See [what's built so far](DESIGN.md#9-implementation-status).

V1 has been, and continues to be, developed with AI using Claude Code.

**How it works:** photograph your wall → V1 flattens the photo and detects
the holds → fix any detection mistakes → set routes by tapping holds → browse
routes with their holds highlighted.

## Features

- **Wall scanning** from the camera (with a framing guide) or the photo
  library, with automatic wall-corner detection and manual corner adjustment.
- **Hold detection** with a Core ML model when one is bundled, otherwise a
  contour-analysis fallback. Every scan ends in a review step to add, delete,
  move, and resize holds.
- **Route setting**: tap holds, mark each as hand, foot, or both, flag start
  and finish holds, or mark the route feet-free. Add a name, V-grade, and
  setter.
- **Route viewing** with rings drawn around holds, so their real color stays
  visible.
- **Multiple walls**, with grade and setter filters and name search.
- **Re-scanning** keeps the old version and its routes, read-only, instead of
  breaking them.
- **JSON export and import** for routes and whole walls, image included.

Everything runs on-device; photos never leave the phone.

## Running

Requires Xcode 16+ and iOS 18+. Open `V1.xcodeproj` and run the **V1** target
on a simulator. To run on a device, add your own development team under
*Signing & Capabilities*. From the command line:

```sh
xcodebuild -project V1.xcodeproj -target V1 -sdk iphonesimulator -configuration Debug build
```

The simulator has no camera, so use **Choose from Library**. Add test photos
with `xcrun simctl addmedia <device> photo.jpg`.

The trained hold-detection model isn't in the repository yet, so a fresh clone
uses the contour fallback. Detection is rough, but the review step makes scans
usable. See [docs/ml-training.md](docs/ml-training.md) for how the model is
trained and added.

## Documentation

- [DESIGN.md](DESIGN.md): how V1 works (scope, data model, scan pipeline,
  architecture) and what's built so far.
- [docs/decisions.md](docs/decisions.md): the key design decisions and why
  they were made.
- [docs/ml-training.md](docs/ml-training.md): training the hold detector.

## Project layout

```
V1/
  App/        App entry point and SwiftData container
  Models/     SchemaV1 (Wall, Hold, Route, RouteHold), shared types
  Scan/       Perspective correction, hold detection, color analysis,
              scan pipeline
  Services/   Image files, wall create/re-scan/delete, JSON export/import
  Views/      Gallery, scan flow, wall and route screens
    Shared/   Wall canvas with zoom, hold overlays, JSON document
docs/         Decision log and ML training guide
```
