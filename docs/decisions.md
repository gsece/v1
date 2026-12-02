# Decision log

Append-only record of design decisions: what was decided, why, and what it
costs. [DESIGN.md](../DESIGN.md) describes the design as it is now; this file
records how it got there. When a decision is replaced, the old entry stays and
is marked **Superseded**, with a link to the entry that replaced it.

Entries D1–D14 were recorded retroactively when this log was started, so
their dates (month only) are approximate.

Format:

```
## Dn — Title
Date · Status (Accepted / Superseded by Dm)
Context — the problem or constraint
Decision — what was chosen
Consequences — what it enables and what it rules out
```

---

## D1 — Everything runs on-device

2026-07 · Accepted

**Context:** The app processes photos of private spaces (home walls), and there
is no backend to run or pay for.

**Decision:** Perspective correction, hold detection and feature extraction all
run on the phone with Vision and Core ML. No server.

**Consequences:** Works offline, photos never leave the device, and there are
no running costs. The trade-offs: the detector must fit on-device size and
speed limits, and model updates ship with app updates.

## D2 — Bounding boxes, not segmentation, for hold detection

2026-07 · Accepted

**Context:** Tapping a hold only needs its location. Pixel-accurate outlines
need a segmentation model, which Create ML cannot train.

**Decision:** Detect holds as bounding boxes with a Create ML object detector.

**Consequences:** Training stays in Create ML, with no PyTorch or
`coremltools`. Highlights are fitted to boxes, not true hold shapes, and the
regenerated wall image (D3) stays blocked.

## D3 — Use the perspective-corrected photo as the wall image

2026-07 · Accepted

**Context:** The original idea was a "clean" regenerated wall: holds composited
onto an inpainted background. That needs segmentation (D2), a third-party
inpainting model, and carries visible compositing artifacts.

**Decision:** The wall image is the flattened photo itself. The regenerated
image is deferred.

**Consequences:** A simple, faithful pipeline. Image quality depends on the
capture, so the app includes photo guidance.

## D4 — Scope: one flat wall plane at any angle

2026-07 · Accepted

**Context:** A single homography flattens any one plane, whatever its tilt.

**Decision:** Support vertical and uniformly overhanging walls. Multi-facet
walls (e.g. vertical plus roof), bolt-on volumes, and walls too large for one
frame are out of scope.

**Consequences:** Uses one perspective-correction step. Steep walls
foreshorten more, so manual corner adjustment is required, not optional.

## D5 — Manual correction is a required step

2026-07 · Accepted

**Context:** No detector will be perfect, especially before a trained model
exists.

**Decision:** Every scan goes through a review screen to add, delete, move and
resize holds. Wall corners can always be adjusted by hand.

**Consequences:** Scans stay usable even with a weak detector (see D11). The
corrections are also future training data.

## D6 — Re-scanning archives the old version

2026-07 · Accepted

**Context:** A re-scan produces new holds with new IDs that can't be reliably
matched to the old ones. Changing the wall in place would silently break every
route on it.

**Decision:** Re-scanning creates a new `Wall` with `version + 1` and the same
`familyId`, and marks the old version `isArchived`. Archived walls keep their
image, holds and routes, and are read-only. The user is warned before
re-scanning.

**Consequences:** Routes are never lost. Storage grows with each version, and
routes don't carry forward to the new version (see open questions in
DESIGN.md).

## D7 — Hold usage and start/finish are independent

2026-07 · Accepted

**Context:** An early draft gave each route hold a single `role` enum (start /
finish / hand / foot). That can't express a hand+foot hold, or a hand+foot hold
that is also the start.

**Decision:** `RouteHold` has `usage` (hand / foot / handAndFoot) plus separate
`isStart` and `isFinish` flags.

**Consequences:** Matched starts and finishes (several holds flagged) and
hand+foot starts can be expressed. Visualization has to combine two cues per
hold (D9).

## D8 — Images on disk, referenced by file name

2026-07 · Accepted

**Context:** Wall images are 2–5 MB. Inline blobs bloat the SwiftData store,
slow down fetches, and sync poorly with CloudKit.

**Decision:** Store JPEGs in Application Support. The store records only the
file name, not an absolute URL, because the app container path changes between
installs.

**Consequences:** The store stays small. Image files and records must be kept
in step on create and delete, and wall bundles embed the image separately.

## D9 — Highlight holds with outline rings, never fills

2026-07 · Accepted

**Context:** Tinting or filling a hold hides its real color and shape, which is
how climbers recognize holds.

**Decision:** Draw semi-transparent rings just outside each hold's box. Ring
style encodes usage, and extra outer rings mark start and finish.

**Consequences:** Holds stay fully visible. Start and finish currently differ
by color alone (green/red), which is an accessibility gap to fix.

## D10 — Built for sync and sharing later

2026-07 · Accepted

**Context:** The first release is single-user, but sharing and sync are likely later.

**Decision:** UUIDs on every entity, an `ownerId` from a local user identity,
Codable export DTOs, JSON export/import from day one, and a versioned SwiftData
schema with a migration plan from the first release.

**Consequences:** Adding sync later doesn't require a data rewrite. Imports
remap all IDs so they can't collide with local data.

## D11 — Pluggable detector with a classical fallback

2026-07 · Accepted

**Context:** The app needed to work before a trained model existed.

**Decision:** Detection sits behind a `HoldDetecting` protocol.
`MLHoldDetector` is used when a `HoldDetector` model is bundled; otherwise
`ContourHoldDetector` proposes candidates from Vision contours.

**Consequences:** The app is usable end-to-end without a model, and swapping
models needs no code changes. The fallback over- and under-detects, so it
leans on D5.

## D12 — Detected hold color is display-only

2026-07 · Accepted

**Context:** Measured color depends on lighting and camera.

**Decision:** Dominant color (k-means over the box) is stored as display
metadata only, never as an identity or matching key.

**Consequences:** Holds can't be matched across re-scans by color (another
reason for D6).

## D13 — Views talk to SwiftData directly (no view models)

2026-07 · Accepted. Replaces the MVVM layer sketched in the original
architecture.

**Context:** The first architecture sketch had MVVM view models and a separate
`RouteService` between views and storage.

**Decision:** Views use `@Query` and `ModelContext` directly. Multi-step
operations live in small services (`WallService`, `ExportService`,
`ImageStore`, `ScanPipeline`). Route editing stays in the view.

**Consequences:** Less boilerplate, in line with SwiftData's intended use. Some
persistence logic sits in views (route save and delete), which is harder to
unit test.

## D14 — Train on perspective-corrected images

2026-09 · Accepted

**Context:** At runtime the detector only ever sees flattened, cropped wall
images. Training on raw camera photos would teach it a different geometry.

**Decision:** Run training photos through a macOS port of the app's
perspective correction (`Training/tools/correct_photos.swift`) before labeling.

**Consequences:** Training and inference inputs match. The port has to be kept
in step with `Perspective.swift` by hand.
