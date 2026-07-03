# SprayWall

iOS app for mapping personal climbing spray walls and setting routes on them —
the v1 implementation of [DESIGN.md](DESIGN.md).

Photograph a wall → the app perspective-corrects the photo and detects holds →
review/correct the detection → create routes by tapping holds → browse routes
with hold highlighting.

## Running

Open `SprayWall.xcodeproj` in Xcode (16+) and run the **SprayWall** target on an
iOS 18+ simulator or device. From the command line:

```sh
xcodebuild -project SprayWall.xcodeproj -target SprayWall -sdk iphonesimulator -configuration Debug build
```

On the simulator there is no camera; use **Choose from Library** (add test
photos with `xcrun simctl addmedia <device> photo.jpg`).

## What's implemented (MVP scope, DESIGN §7)

1. **Wall scanning** — camera (custom AVFoundation capture with guide overlay)
   or photo-library import; automatic wall-corner detection (Vision rectangle
   detection) with the required manual corner-adjust fallback; homography
   flatten via `CIPerspectiveCorrection`.
2. **Hold detection** — pluggable detector behind the `HoldDetecting`
   protocol, followed by classical feature extraction (k-means dominant color,
   size category). See "The ML model" below.
3. **Manual correction** (required, DESIGN §2.1) — scan review screen: add
   missed holds, delete false positives, move and resize boxes.
4. **Routes** — tap-to-add holds with nearest-center hit-testing and
   pinch-zoom disambiguation; per-hold usage (hand / foot / hand+foot) plus
   independent start/finish flags; feet-free toggle; name, V-grade, setter.
5. **Route viewing** — outline rings drawn just outside each hold's box (never
   tint/fill): green = start, red = finish, cyan = hand, dashed yellow = foot,
   combined cue for hand+foot, plus a "feet free" badge and legend.
6. **Multiple walls** — gallery with thumbnails.
7. **Re-scan with archiving** — re-scanning warns, then archives the current
   wall version (image, holds, routes, read-only) and creates version n+1;
   routes are never silently orphaned.
8. **Export/import JSON** — routes JSON per wall/route, and a self-contained
   wall bundle (wall + holds + routes + image) for backup/sharing. Imports
   remap UUIDs; route imports validate hold references and skip mismatches.

Data is SwiftData with a **versioned schema + migration plan** (`SchemaV1`),
UUIDs on every entity, an `ownerId` local-user concept for future sync, and
wall images stored as files in Application Support (never inline blobs).

## The ML model (not bundled)

Per DESIGN §3.3, the custom hold-detection model is trained **once, at
development time** — it needs a labeled dataset of wall photos, which is the
project's single biggest effort and can't be conjured from code.

- The app looks for a compiled Core ML model named **`HoldDetector`** in the
  bundle. Train an object detector with **Create ML** (bounding boxes),
  drag the resulting `HoldDetector.mlmodel`/`.mlpackage` into the Xcode
  project, and `MLHoldDetector` takes over automatically — no code changes.
- Until then, a classical contour-analysis fallback proposes candidate boxes.
  It over/under-detects by design expectation; the manual-correction screen
  (a required feature precisely for this reason) makes scans usable anyway.
- Bootstrapping the dataset: public hold datasets (e.g. Roboflow Universe,
  check licenses) + your own captures; SAM as an offline labeling aid.

## Layout

```
SprayWall/
  App/        SprayWallApp (SwiftData container + migration plan)
  Models/     SchemaV1 (Wall, Hold, Route, RouteHold), shared enums, LocalUser
  Scan/       Perspective (quad detect + flatten), HoldDetection (ML + fallback),
              ColorAnalysis (k-means), ScanPipeline (orchestration)
  Services/   ImageStore (files on disk), WallService (create/re-scan/delete),
              ExportService (JSON DTOs, import/export)
  Views/      WallGallery, AddWallFlow, CameraCapture, CornerAdjust,
              ScanReview, WallDetail (+ WallViewer), RouteEditor, RouteDetail
      Shared/ WallCanvas + ZoomableView, hold ring overlays + legend, JSONDocument
```
