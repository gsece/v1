# Spray Wall Route App — Requirements & Design

## Overview

An iOS app that lets users photograph a climbing spray wall, generates a clean visual representation of the wall using ML/computer vision, and allows users to create, save, and browse climbing routes by marking holds on the generated image.

Reference: similar in concept to the **MoonBoard app**, but for arbitrary user-owned spray walls rather than a single standardized board.

---

## 1. User Stories

### Wall Management
- As a user, I can take a photo of a spray wall and have the app detect and map all holds.
- As a user, I can manage multiple spray walls (e.g., my gym's wall, my home wall).
- As a user, I can re-scan a wall when holds have been added, removed, or repositioned.
- As a user, I can give each wall a name and optionally a location.

### Route Creation
- As a user, I can create a route by tapping holds on the wall image.
- As a user, I can designate holds as: **start**, **finish**, **hand-only**, or **hand+foot**.
- As a user, I can create routes that use specific foot holds or allow "any feet" (feet free).
- As a user, I can assign a **name**, **grade** (V-scale), and **setter** to each route.
- As a user, I can see selected holds highlighted (circled or tinted) on the wall image.

### Route Browsing
- As a user, I can browse all routes on a given wall.
- As a user, I can filter routes by grade, setter, or name.
- As a user, I can tap a route to see the holds highlighted on the wall image.

---

## 2. Functional Requirements

### 2.1 Wall Scanning & Hold Detection

| Requirement | Detail |
|---|---|
| **Input** | A single photo of a spray wall. **v1 supports a single flat wall plane at any angle** — vertical or uniformly overhanging — because perspective correction (homography) flattens any one plane regardless of its tilt. Out of scope for v1: walls that combine **multiple angled facets** (e.g. a vertical section plus a roof), walls with **bolt-on volumes**, and walls too large for one frame (see Open Questions). Steeper angles foreshorten the image, so the manual corner-adjust fallback matters more. |
| **Hold detection** | Detect individual holds as **bounding boxes** (object detection): position (x, y on wall), bounding box, dominant color, approximate size. Pixel-precise outlines (segmentation) are **not** required for v1 — the core interaction (tapping holds) only needs hold locations. |
| **Wall image** | v1 uses the **perspective-corrected photo itself** as the wall image. No hold compositing, background inpainting, or "regenerated" image in v1 (deferred — see 3.5 and Open Questions). |
| **Accuracy** | The system should aim for high accuracy. A manual correction flow is a **required** feature (not optional) so users can add missed holds or remove false positives after scanning. When automatic wall-corner/perspective detection fails, the user can adjust the corners manually. |
| **Re-scan** | Users can re-photograph a wall to update the hold map. Because new holds get new UUIDs and are **not** matched to old ones, **all routes on that wall would be invalidated.** To avoid silent data loss, re-scan must **archive the existing wall version (its image, holds, and routes) and create a new wall version** rather than mutating in place, and must warn the user before proceeding. (See Route Data Model 2.3 and Open Questions.) |
| **Photo guidance** | The app should guide users on how to take a good photo: lighting, distance, whole wall in frame, and shooting as **square-on (perpendicular) to the wall plane** as possible to minimize foreshortening on angled/overhanging walls. |
| **Photo source** | Users can take a new photo with the camera, or upload an existing photo from their photo library. |

### 2.2 Wall Image

The wall image is the core visual artifact. **For v1 it is the perspective-corrected photo**, which keeps the pipeline simple and avoids segmentation/compositing risk. It should:

- Be a **perspective-corrected (flattened, front-on) photo** of the wall.
- Preserve holds' **real colors, shapes, and relative sizes** as they appear in the photo (no re-rendering).
- Be stored at sufficient resolution for users to zoom in and identify individual holds.
- Support an **overlay mode** where selected route holds get a visual highlight (colored circle, tint, glow, or outline) drawn on top of the photo.

> **Deferred to future (not v1):** a "cleaned-up" regenerated image — holds composited onto a clean/inpainted background with shadows, gear, and people removed. This requires instance segmentation plus inpainting (see 3.5) and is high-effort for mostly aesthetic benefit. v1 relies on a decent capture + perspective correction instead.

> **Note on color:** detected hold color is lighting-dependent and should be treated as **display metadata only** — never as a stable identity or matching key for holds.

### 2.3 Route Data Model

```
Route {
    id: UUID
    wallId: UUID               // references a specific Wall version
    name: String
    grade: String              // V-scale, e.g., "V5"
    setter: String
    feetType: enum { specific, anyFeet }
    holds: [RouteHold]
    createdAt: Date
    updatedAt: Date
}

RouteHold {
    holdId: UUID               // references a Hold on the wall
    usage: enum { hand, foot, handAndFoot }   // how the hold may be used
    isStart: Bool              // part of the start position (a start hold is still a hand hold)
    isFinish: Bool             // the finish hold
}
// Note: usage + isStart/isFinish are independent dimensions. This lets a hold be,
// e.g., a hand+foot hold that is also the start, and supports matched-hand
// starts/finishes (multiple holds flagged isStart/isFinish). This replaces the
// earlier single `role` enum, which could not express "hand+foot" (a user story)
// and conflated start/finish status with hand/foot usage.

Wall {
    id: UUID
    name: String
    location: String?          // optional
    imageURL: URL              // file on disk (Application Support); NOT stored inline in the DB
    holds: [Hold]
    version: Int               // increments on re-scan
    isArchived: Bool           // true for superseded versions kept for their routes
    createdAt: Date
    updatedAt: Date
}
// Re-scanning creates a NEW Wall (new id, version + 1) and marks the previous
// one isArchived = true, preserving its holds and the routes that reference them.
// Routes are never silently orphaned. See 2.1 (Re-scan) and Open Questions.

Hold {
    id: UUID
    wallId: UUID
    position: CGPoint          // normalized x, y on the wall image (0.0–1.0)
    boundingBox: CGRect        // normalized bounding rectangle
    color: HoldColor           // detected dominant color — DISPLAY ONLY, not an identity key
    size: enum { small, medium, large }
    shape: HoldShape?          // optional; deferred with segmentation (not populated in v1)
}
```

> **Persistence note:** `imageURL` points to an image file stored on disk (e.g. Application Support), not a `Data` blob inline in the store. Storing 2–5 MB blobs inline in SwiftData bloats the store, hurts fetch/memory performance, and interacts poorly with CloudKit sync. If an inline attribute is used instead, it must be marked `@Attribute(.externalStorage)`.

### 2.4 Route Visualization

When a route is selected for viewing, holds are highlighted by **drawing an outline/ring around the recognized hold shape — not by tinting or filling the hold**. This keeps each hold's real color and shape fully visible. In v1 the "recognized shape" is the detected bounding box, so the ring is an ellipse/rounded outline fitted just outside that box; once segmentation is available (future), the outline can trace the hold's true contour.

- **Start holds** (`isStart`) — green ring (or a distinct "start" indicator). Retains its underlying usage styling.
- **Finish holds** (`isFinish`) — red ring (or a distinct "finish" indicator).
- **Hand holds** (`usage == hand`) — ring in a neutral accent color.
- **Foot holds** (`usage == foot`, when `feetType == specific`) — a distinct ring (e.g., smaller, dashed, or a different color).
- **Hand+foot holds** (`usage == handAndFoot`) — a ring that combines both cues (e.g., the hand accent plus a foot sub-indicator).
- **"Any feet" indicator** — when `feetType == anyFeet`, display a label/badge indicating feet are free rather than marking specific foot holds.
- Rings are semi-transparent and drawn just outside the hold's edge so the hold underneath stays fully visible.

### 2.5 Future-Proofing for Sharing

While v1 is personal-use only, the architecture should support future multi-user features:

- Use **UUIDs** for all entities (walls, routes, holds).
- Design the data model to be **serializable** (Codable) for future API sync.
- Store data locally using a solution that can later sync (e.g., SwiftData with CloudKit compatibility, or a local DB that can export/import).
- Keep **user identity** as a concept in the model even if v1 only has one implicit user.
- Route and wall data should be **exportable/importable** (JSON) from day one.

---

## 3. ML / Computer Vision Approach

### 3.1 Problem Breakdown

The wall scanning pipeline has three sub-problems:

1. **Wall detection & perspective correction** — identify the wall boundary in the photo and correct for perspective distortion to produce a flat, front-on view. A homography flattens **any single plane regardless of tilt**, so a uniformly angled/overhanging wall is supported; only multi-facet walls and bolt-on volumes are not. Falls back to manual corner adjustment when auto-detection fails (more likely at steep angles).
2. **Hold detection** — detect individual holds as **bounding boxes** (v1). Pixel-precise **segmentation** (outlines/masks) is a later enhancement, needed only for the deferred regenerated-image feature (2.2), not for tapping holds.
3. **Hold classification** — extract dominant color (display only) and size for each detected hold; shape/type is deferred with segmentation.

### 3.2 Approach: Fully On-Device (No Server)

Since there's no server infrastructure available, the entire pipeline runs on-device using Core ML and the Vision framework. This is Apple's standard approach for offline ML on iOS and is well-supported.

| Component | Technique |
|---|---|
| Perspective correction | Vision framework edge/line/rectangle detection → compute homography → warp image, with a manual corner-adjust fallback. Classical CV, not ML — Apple provides it built-in. A single homography flattens **any one plane regardless of tilt**, so uniformly angled/overhanging walls work; it **cannot** flatten multi-facet walls or bolt-on volumes. Strong foreshortening at steep angles lowers effective resolution toward the far edge and makes auto corner-detection less reliable — hence the manual corner adjust. |
| Hold detection (v1) | A **custom-trained Core ML object-detection model** (bounding boxes), bundled into the app or downloaded on first use. This is the one piece that requires actual model training (see 3.3 below). Create ML can train this directly. |
| Hold segmentation (future) | Pixel-precise masks for the deferred regenerated-image feature. **Create ML has no segmentation template**, so this requires a PyTorch model (e.g. a YOLO-seg / Mask R-CNN variant) exported via `coremltools`. Out of scope for v1. |
| Hold classification | Dominant color extracted from the detected box (via k-means, a simple non-ML algorithm) — display only. Size derived from bounding-box area relative to wall area. |

**Pros:** Fully offline, no server costs, fast iteration, privacy-friendly (photos never leave the device).
**Cons:** Requires a trained hold-detection model — this is the real engineering effort. Needs a bootstrap training set before any users exist (cold start, see 3.3). On-device model size/speed constraints. Accuracy depends on training data quality and quantity.

### 3.3 What "Training a Model Locally" Actually Means

Since you're new to ML, here's a plain-language walkthrough of what this involves in practice.

**The goal:** you need a model that, given a photo of a wall, locates every climbing hold. This task is called **object detection** (bounding boxes) or **instance segmentation** (pixel-precise outlines). **v1 uses object detection** — boxes are all the tapping interaction needs, and, importantly, Apple's Create ML can train a detector directly. Segmentation gives nicer hold shapes for the deferred regenerated-image feature but has **no Create ML template** (it needs the PyTorch + `coremltools` path), so it is explicitly out of v1 scope.

**"Training locally" is a bit of a misnomer — there are two separate things:**

1. **Training the model** (happens once, on a computer, before the app ships) — this is where you show the model thousands of example photos with holds already labeled, and it learns to recognize holds on its own. This does **not** happen on the user's iPhone — it happens on your Mac (or a cloud GPU) during development.
2. **Running the model** (happens on-device, in the app) — once trained, the model is converted to Core ML format and bundled into the app. This is fast (fractions of a second) and runs entirely offline on the user's phone. No further training happens on-device.

So "on-device ML" really means: **train once on a dev machine, run forever on the phone.**

**Step-by-step, here's what building that trained model looks like:**

1. **Collect photos** — several hundred to a few thousand photos of spray walls / climbing holds, from different angles, lighting, and wall types. Variety matters more than raw quantity.
2. **Label the data** — for each photo, draw a box or outline around every hold. This is done with an annotation tool (e.g., [Roboflow](https://roboflow.com), [CVAT](https://www.cvat.ai), or Apple's own tools). This is the most time-consuming part — expect this to be the bulk of the effort.
3. **Choose a base model** — instead of designing a neural network from scratch (which requires deep expertise and huge datasets), you start from a model **pre-trained on general objects** (e.g., a YOLO variant or Apple's recommended architectures) and **fine-tune** it on your hold-labeled photos. Fine-tuning needs far less data than training from zero because the model already knows general shapes/edges/textures.
4. **Train** — feed the labeled dataset into the model over many passes ("epochs"). **Create ML** (Apple's no-code/low-code training tool, built into Xcode) trains an **object detector** (bounding boxes) with a simple drag-and-drop UI — no need to write training code by hand. This is the v1 path. Note: Create ML does **not** offer instance segmentation; if you later want pixel-precise masks, that requires the **PyTorch → `coremltools`** route (e.g. a YOLO-seg variant), which has a steeper learning curve. Keep segmentation out of v1.
5. **Evaluate** — test the model on photos it hasn't seen, check how many holds it finds correctly vs. misses vs. false-detects.
6. **Export to Core ML** — convert the trained model to `.mlmodel`/`.mlpackage` format (Create ML does this automatically; PyTorch models need the `coremltools` library).
7. **Bundle into the app** — the `.mlpackage` file ships inside the app (or is downloaded on first launch). The Vision framework loads it and runs inference on each photo the user scans.

**Realistic path for a solo/first-time ML project:**

- **Start with Create ML** (part of Xcode, no separate install). It's designed exactly for this: "give me labeled photos, I'll produce a Core ML **object-detection** model." You don't need to understand neural network internals to use it.
- **Solve the cold start first:** you need training photos *before* you have any users generating them. Seed the dataset with **public climbing-hold datasets** (e.g. Roboflow Universe has several hold-detection sets — check each license) plus your own captures of a few real walls under varied lighting/angles. The user-correction → retraining loop only helps *after* launch.
- **Bootstrap your labels cheaply:** rather than manually drawing boxes on thousands of photos by hand, use a general-purpose segmentation tool like **SAM (Segment Anything Model)** *offline, as a one-time labeling aid on your dev machine* — you run it locally to auto-generate hold outlines, take their bounding boxes as detection labels, then just correct its mistakes instead of drawing from scratch. This is not part of the shipped app; it's a development-time labeling shortcut.
- **Start small and iterate:** train an initial model on a few hundred photos, see how it performs, add more labeled data where it struggles (e.g., it's bad at small crimps, or dark-colored holds), retrain. This loop is normal and expected.
- **Accuracy expectations:** don't expect perfect detection on v1. This is exactly why the manual correction UI (2.1) is a required feature, not a nice-to-have — it lets users fix what the model gets wrong, and those corrections can become your next round of training data.

**Effort/time reality check:** for a solo developer, expect the labeling + training loop to be the single biggest time investment in the whole project — likely more than the app UI itself. It's iterative: train → test on real walls → find failure cases → label more of those → retrain.

### 3.4 Recommended Pipeline

```
Photo Input (camera or photo library)
    │
    ▼
[1. Perspective Correction]  ← On-device (Vision framework, classical CV)
    │   Detect wall edges/corners
    │   Apply homography transform
    │   Output: flat, front-on wall image
    │
    ▼
[2. Hold Detection]          ← On-device (custom-trained Core ML object detector)
    │   Detect individual holds
    │   Output: list of bounding boxes
    │
    ▼
[3. Hold Feature Extraction] ← On-device (classical CV, no ML)
    │   For each detected hold box:
    │     - Dominant color (k-means on box pixels) — display only
    │     - Size category (bbox area / wall area)
    │     - Position (center of bbox, normalized)
    │
    ▼
[4. Wall Image (v1)]         ← On-device
    │   Use the perspective-corrected photo directly as the wall image.
    │   (Regenerated/composited "clean" image is deferred — see 3.5.)
    │
    ▼
[5. Manual Correction UI]  ← Required feature
        User reviews detected holds
        Add missed holds / remove false positives / adjust boxes
        (corrections can be saved as future training data)
```

### 3.5 Regenerated "Clean" Wall Image (Future — not v1)

> This is a **deferred enhancement**, not part of v1. It depends on instance segmentation (3.2) and a bring-your-own inpainting model — neither is available through Create ML or built into iOS, and the compositing has real quality risks (segmentation-edge artifacts, relighting mismatches). v1 ships the perspective-corrected photo directly (2.2). Documented here for future reference.

The "cleaned-up photo" output could be achieved by:

1. Take the perspective-corrected photo as the base.
2. For each detected hold, extract its segmented pixels (requires a segmentation model, not just detection).
3. Composite the holds onto a **clean wall background** — either:
   - A uniform color sampled from the wall surface between holds.
   - An inpainted version of the wall. Note: there is **no Apple-provided inpainting**; this requires converting a third-party model (e.g. LaMa) via `coremltools`.
4. Apply mild sharpening/contrast to the holds for clarity.
5. Store as a high-resolution PNG.

---

## 4. Technical Architecture

### 4.1 Tech Stack

| Layer | Technology |
|---|---|
| **UI** | SwiftUI |
| **Data persistence** | SwiftData (local, CloudKit-ready for future sync) |
| **Camera** | AVFoundation (custom camera with guide overlay) |
| **On-device CV** | Apple Vision framework |
| **On-device ML** | Core ML (custom-trained hold **object-detection** model) |
| **Model training (dev-time only)** | Create ML (Xcode) for object detection, optionally SAM as an offline labeling aid |
| **Image processing** | Core Image, Core Graphics |

### 4.2 App Architecture

```
┌─────────────────────────────────────────────┐
│                   SwiftUI Views             │
│  ┌──────────┐ ┌───────────┐ ┌────────────┐ │
│  │ Wall     │ │ Route     │ │ Camera     │ │
│  │ Gallery  │ │ Editor    │ │ Capture    │ │
│  └────┬─────┘ └─────┬─────┘ └──────┬─────┘ │
│       │             │              │        │
│  ┌────┴─────────────┴──────────────┴─────┐  │
│  │          View Models (MVVM)           │  │
│  └────┬─────────────┬──────────────┬─────┘  │
│       │             │              │        │
│  ┌────┴──┐    ┌─────┴────┐   ┌────┴─────┐  │
│  │ Wall  │    │ Route    │   │ Scan     │  │
│  │Service│    │ Service  │   │ Pipeline │  │
│  └───┬───┘    └────┬─────┘   └────┬─────┘  │
│      │             │              │         │
│  ┌───┴─────────────┴──────────────┴──────┐  │
│  │         SwiftData (Local Store)       │  │
│  └───────────────────────────────────────┘  │
└─────────────────────────────────────────────┘
```

### 4.3 Key Screens

1. **Wall Gallery** — grid of saved walls with thumbnails. Add new wall button.
2. **Camera / Photo Import** — capture or select a wall photo. Overlay guide for alignment.
3. **Scan Review** — shows detected hold boxes overlaid on the perspective-corrected photo. User can add/remove/adjust holds, and adjust wall corners if perspective detection was off.
4. **Wall Detail** — the wall image with a list of routes. Tap a route to see it highlighted.
5. **Route Editor** — tap holds to add them to a route. Set each hold's usage (hand / foot / hand+foot) and flag start/finish holds. Set name, grade, setter. Toggle feet-free mode. Dense/overlapping holds are disambiguated by nearest-center hit-testing with zoom (see 5, Non-Functional).
6. **Route View** — wall image with the selected route's holds highlighted per the visualization rules.

---

## 5. Non-Functional Requirements

| Requirement | Target |
|---|---|
| **Platform** | iOS 18+ recommended (SwiftData is notably more stable than in iOS 17; still leverages latest SwiftUI/Vision APIs). Drop to iOS 17 only if a wider install base is required and the SwiftData rough edges are acceptable. |
| **Offline use** | Fully offline. Wall scanning, route creation, viewing, and editing all run on-device with no network dependency. |
| **Performance** | Wall image renders at 60fps when panning/zooming. Route overlay appears within 100ms of selection. **Hold hit-testing:** tapping resolves to the intended hold via nearest-center matching; when holds are dense/overlapping, zoom is used to disambiguate. |
| **Storage** | Wall images stored as files on disk (referenced by `imageURL`), not inline in the DB. Estimated ~2–5 MB per wall image; archived re-scan versions add to this. |
| **Data migration** | SwiftData models use **versioned schemas + a migration plan** from day one, since the model is intended to sync/evolve. |
| **Privacy** | Photos never leave the device — all ML processing is on-device. |
| **Export** | Routes exportable as JSON. Wall + routes exportable as a bundle for backup/sharing. |

---

## 6. Open Questions & Future Considerations

- **Route difficulty estimation:** Could the app suggest a grade based on hold types and distances? (Future ML feature.)
- **Social features (future):** User accounts, route sharing, leaderboards, "benchmark" routes.
- **Wall versioning:** *Decided for v1* — re-scan archives the old wall version (image + holds + routes) and creates a new version (2.1, 2.3). Open: should users be able to browse/restore archived versions, or migrate routes forward by re-mapping holds? (Future.)
- **Regenerated "clean" wall image:** the composited/inpainted image (3.5), which needs segmentation + a BYO inpainting model. Deferred; revisit once detection is solid.
- **Multi-facet walls, volumes, and oversized walls:** v1 handles a single flat plane at any angle (including uniform overhangs), but not walls combining several angles (vertical + roof), bolt-on volumes, or walls too large for one frame. How to handle these — per-facet homographies, 3D reconstruction, or panorama stitching? (Future.)
- **AR overlay:** Could ARKit be used to overlay routes onto the real wall in real-time? (Future feature.)
- **Hold type vocabulary:** Should the app learn/label hold types (crimp, jug, sloper, pinch, pocket) for searchability? (Depends on segmentation/shape data, deferred.)

---

## 7. MVP Scope (v1)

The minimum viable product includes:

1. ✅ Photograph a spray wall and detect holds as bounding boxes (with required manual correction).
2. ✅ Perspective-correct the photo into the wall image (no regenerated/composited image in v1).
3. ✅ Create routes by tapping holds (hand / foot / hand+foot usage, start & finish flags, feet-free toggle).
4. ✅ Save routes with name, grade, setter.
5. ✅ Browse and view routes with hold highlighting.
6. ✅ Support multiple walls.
7. ✅ Re-scan a wall (archives the previous version and its routes; no silent data loss).
8. ✅ Export/import routes as JSON.

**Not in v1:** User accounts, sharing, social features, AR, auto-grading, instance segmentation, regenerated "clean" wall image, multi-facet/volume walls, oversized walls, hold-type labeling. (Single flat walls at any angle, including uniform overhangs, **are** supported.)
