# V1 — Design

V1 is an iOS app for mapping personal climbing spray walls and setting routes
on them. It's similar in spirit to board apps such as the MoonBoard, but works
on any user-owned wall instead of one standard board.

This is a living document that describes the design as it stands now. How the
design got here is in [docs/decisions.md](docs/decisions.md), and how the hold
detector is trained is in [docs/ml-training.md](docs/ml-training.md).

*Last updated: 2026-12-01*

---

## 1. Goals

- Turn one photo of a spray wall into a tappable map of its holds.
- Make setting, saving and browsing routes on that wall quick.
- Work fully offline. Photos never leave the device.
- Keep the data model ready for later sync and sharing without building them
  now.

**Non-goals for the first release:** accounts, sharing, social features, AR, automatic
grading, hold-type labeling, and a regenerated "clean" wall image.

## 2. Scope

The first release supports **a single flat wall plane at any angle**: vertical or uniformly
overhanging. One perspective transform (homography) flattens any single plane
whatever its tilt ([D4](docs/decisions.md#d4--scope-one-flat-wall-plane-at-any-angle)).

Out of scope:

- walls made of several angled facets (e.g. a vertical section plus a roof),
- bolt-on volumes,
- walls too large to fit in one photo.

Steeper walls are foreshortened more in the photo, which lowers resolution
toward the far edge and makes automatic corner detection less reliable. That
is why manual corner adjustment is always available.

## 3. User stories

**Walls**
- Photograph a spray wall, or import a photo, and get its holds mapped.
- Manage several walls (e.g. a gym wall and a home wall).
- Re-scan a wall after holds change, without losing existing routes.
- Name each wall and optionally give it a location.

**Routes**
- Create a route by tapping holds on the wall image.
- Mark how each hold may be used (hand, foot, or both) and which holds are
  start and finish holds.
- Mark a route as "feet free" instead of specifying foot holds.
- Give each route a name, a V-grade and a setter.

**Browsing**
- Browse all routes on a wall, filtered by grade or setter and searched by
  name.
- Open a route to see its holds highlighted on the wall.

## 4. Data model

SwiftData with a versioned schema (`SchemaV1`) and a migration plan from the
first release ([D10](docs/decisions.md#d10--built-for-sync-and-sharing-later)).
Every entity has a UUID. All coordinates are normalized (0–1) with a top-left
origin.

```
Wall
  id: UUID
  name: String
  location: String?
  imageFileName: String     // JPEG in Application Support (D8)
  version: Int              // 1, 2, … per re-scan
  familyId: UUID            // shared by all versions of one physical wall
  isArchived: Bool          // superseded versions are read-only (D6)
  ownerId: UUID             // local user identity, for future sync
  createdAt, updatedAt: Date
  holds: [Hold]             // cascade delete
  routes: [Route]           // cascade delete

Hold
  id: UUID
  x, y, width, height: Double     // bounding box
  colorRed/Green/Blue: Double, colorName: String   // display only (D12)
  sizeRaw: String           // small | medium | large
  // computed: boundingBox, position (box center), color, size

Route
  id: UUID
  name: String
  grade: String             // "V0" … "V17"
  setter: String
  feetTypeRaw: String       // specific | anyFeet
  ownerId: UUID
  createdAt, updatedAt: Date
  holds: [RouteHold]        // cascade delete

RouteHold
  holdId: UUID              // a Hold on the same wall version
  usageRaw: String          // hand | foot | handAndFoot
  isStart: Bool
  isFinish: Bool
```

Usage and start/finish are independent, so a hold can be hand+foot *and* the
start, and several holds can be flagged as start or finish for matched hands
([D7](docs/decisions.md#d7--hold-usage-and-startfinish-are-independent)).

Enums are stored as raw strings with typed accessors, so adding a new case
doesn't break existing data.

## 5. Scan pipeline

All steps run on-device ([D1](docs/decisions.md#d1--everything-runs-on-device)).

```
Photo (camera or library), downscaled to a 4096 px long edge
  │
  ▼
1. Perspective correction        Vision rectangle detection → user adjusts corners
   (Scan/Perspective.swift)       → CIPerspectiveCorrection
  │
  ▼
2. Hold detection                Core ML object detector if bundled,
   (Scan/HoldDetection.swift)     else contour-analysis fallback (D11)
  │
  ▼
3. Feature extraction            dominant color via k-means (display only),
   (Scan/ScanPipeline.swift,      size category from box area
    Scan/ColorAnalysis.swift)
  │
  ▼
4. Manual correction (required)  add / delete / move / resize holds (D5)
  │
  ▼
5. Save                          image to disk, holds to the store
```

**Photo guidance.** The capture screen asks for the whole wall in frame, a
square-on angle, even lighting, and a clear wall. The camera shows a framing
guide.

**Wall image.** The flattened photo is the wall image, saved as a JPEG with a
4096 px long edge, typically 2–5 MB
([D3](docs/decisions.md#d3--use-the-perspective-corrected-photo-as-the-wall-image)).

**Size category** uses box area as a fraction of wall area: small < 0.0007,
medium < 0.003, otherwise large.

**Re-scan** runs the same flow, then archives the current version and saves a
new one with `version + 1` and the same `familyId`. The user is warned first
([D6](docs/decisions.md#d6--re-scanning-archives-the-old-version)).

## 6. Route visualization

Holds are marked with rings drawn just outside their box, never with tints or
fills, so the hold's real color and shape stay visible
([D9](docs/decisions.md#d9--highlight-holds-with-outline-rings-never-fills)).

| Hold | Marking |
|---|---|
| Hand | solid cyan ring |
| Foot | dashed yellow ring (only when feet are specified) |
| Hand + foot | solid cyan ring plus an outer dashed yellow ring |
| Start | additional green ring outside the usage ring |
| Finish | additional red ring, outside the start ring if both |
| Feet free | "FEET FREE" badge on the route; no foot rings |
| Unselected (editor / wall viewer) | faint white outline as a tap target |

A legend under the wall shows only the markings the route uses.

**Hit-testing.** A tap selects the hold whose center is nearest, within
`max(0.035, 0.75 × box diagonal)` in normalized units. Pinch-zoom (up to 8×)
separates dense or overlapping holds.

## 7. Architecture

SwiftUI views read the store with `@Query` and write through `ModelContext`.
Multi-step operations live in small stateless services
([D13](docs/decisions.md#d13--views-talk-to-swiftdata-directly-no-view-models)).

```
Views (SwiftUI)
  WallGallery · AddWallFlow (CameraCapture, CornerAdjust, ScanReview)
  WallDetail · RouteEditor · RouteDetail
      │                     │                       │
      ▼                     ▼                       ▼
  WallService          ExportService           ScanPipeline
  create / re-scan     JSON DTOs,              Perspective, HoldDetection,
  / delete             import / export         ColorAnalysis
      │                     │
      ▼                     ▼
  SwiftData store  +  ImageStore (JPEG files in Application Support)
```

| Layer | Technology |
|---|---|
| UI | SwiftUI |
| Persistence | SwiftData (local; CloudKit-compatible model) |
| Camera | AVFoundation (custom capture with guide overlay), PhotosPicker |
| Computer vision | Vision (rectangles, contours), Core Image (perspective correction) |
| ML | Core ML object detector, trained offline with Create ML |

**Export / import.** JSON export covers a wall's routes, a single route, or a
self-contained wall bundle (wall, holds, routes, base64 image). Importing a
bundle remaps every UUID. Importing routes into a wall skips any route whose
holds don't exist on that wall version.

## 8. Non-functional requirements

| Area | Target |
|---|---|
| Platform | iOS 18+ (SwiftData is notably more stable than on iOS 17) |
| Offline | Everything works with no network |
| Privacy | Photos never leave the device |
| Performance | 60 fps pan/zoom on the wall image; route overlay within 100 ms (targets, not yet measured) |
| Storage | ~2–5 MB per wall version; archived versions add to this |
| Data evolution | Schema changes go through `V1MigrationPlan` |

## 9. Implementation status

| Feature | Status |
|---|---|
| Camera capture with guidance, photo import | Built |
| Automatic corner detection + manual adjustment | Built |
| Hold detection | **Partial:** a first trained model is used when present, but isn't committed yet, so a fresh clone runs the contour fallback; accuracy is still being improved ([ml-training.md](docs/ml-training.md)) |
| Manual hold correction | Built |
| Route editor (usage, start/finish, feet free, grade, setter) | Built |
| Route viewing with rings and legend | Built |
| Multiple walls, grade/setter filters, name search | Built |
| Re-scan with archiving; archived versions viewable read-only | Built |
| JSON export/import (routes, wall bundles) | Built |
| Corrections exported as training data | Not started |
| Automated tests | Not started |

## 10. Open questions and future work

- **Archived versions:** should routes be carried forward to a new version by
  re-mapping holds, and should archived versions be restorable?
- **Clean wall image:** composite segmented holds onto an inpainted
  background. Needs a segmentation model (PyTorch → `coremltools`) and a
  third-party inpainting model such as LaMa; neither is available through
  Create ML or iOS.
- **Bigger walls:** multi-facet walls, volumes and oversized walls, via
  per-facet homographies, panorama stitching, or 3D reconstruction.
- **Hold types:** label crimps, jugs, slopers, pinches and pockets for search.
  Depends on segmentation.
- **Grade suggestions** from hold types and distances.
- **AR:** overlay routes on the real wall with ARKit.
- **Sharing:** accounts, route sharing, benchmark routes.
