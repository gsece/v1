# Training the hold detector

How the custom hold-detection model is built and dropped into the app. For
where the model fits in the scan pipeline, see [DESIGN.md](../DESIGN.md#5-scan-pipeline);
for why it works this way, see [decisions.md](decisions.md).

> **Status:** a first model (`HoldDetector.mlmodel`, in `V1/Scan/`) has been
> trained with Create ML and is used by local builds. It isn't committed yet,
> so a fresh clone runs the contour-analysis fallback. Training data and tooling live in a local
> `Training/` folder that is gitignored (photos and third-party datasets are
> not redistributed).

## Training vs. running

- **Training** happens once, on a Mac, during development. A pre-trained
  object detector is fine-tuned on wall photos where every hold is labeled
  with a bounding box.
- **Running** happens on the phone. The trained model ships inside the app
  bundle and runs through Vision/Core ML, fully offline. Nothing is trained
  on-device.

## Task: object detection (bounding boxes)

The app only needs hold *locations* to support tapping, so the model is an
object detector. Create ML trains detectors directly. Instance segmentation
(pixel-accurate outlines) has no Create ML template and would need a PyTorch
model converted with `coremltools`; it is out of scope until the deferred
"clean wall image" feature is picked up.

## Workflow

1. **Collect photos.** Variety beats volume: different walls, hold colors,
   lighting, and angles. Sources:
   - public climbing-hold datasets (Roboflow Universe has several; check each
     license before use),
   - own captures of real walls,
   - photos of the target wall.
2. **Rectify the photos.** Run raw photos through the app's own perspective
   correction so training images have the same geometry the model sees at
   inference (a cropped, flattened wall), not raw camera frames:

   ```sh
   swift Training/tools/correct_photos.swift <rawDir> <outDir>
   ```

   The script is a macOS port of `V1/Scan/Perspective.swift`. When automatic
   corner detection fails it falls back to the same default inset the app uses.
3. **Label.** Draw a box around every hold. `Training/annotate.html` is a
   small local annotator (open it in a browser, load a folder of photos)
   that exports `annotations.json` in Create ML's object-detection format.
   SAM (Segment Anything) can speed this up as an offline aid: generate
   outlines, take their bounding boxes, then fix mistakes instead of drawing
   every box by hand. Labeling is the most time-consuming step.
4. **Train** in Create ML using the Object Detection template, with the
   labeled folder as training data (`Training/HoldDetector.mlproj`).
5. **Evaluate** on photos the model never saw (`Training/holdout_test/`):
   look at missed holds, false detections, and which hold types fail
   (small crimps and dark holds are typical weak spots).
6. **Iterate.** Add and label more examples of what failed, retrain.

## Dropping the model into the app

`MLHoldDetector` looks for a compiled model named `HoldDetector` in the app
bundle and takes over from the contour fallback automatically; no code changes
are needed.

1. Export `HoldDetector.mlmodel` (or `.mlpackage`) from Create ML.
2. Place it under `V1/` (currently `V1/Scan/HoldDetector.mlmodel`). The
   project syncs that folder, so Xcode compiles the model into the app bundle
   as `HoldDetector.mlmodelc` with no changes to `project.pbxproj`.
3. Keep the model out of plain git history (it is ~30 MB): use Git LFS or
   attach it to a release.
4. Scan a wall; the review screen shows "detected via Core ML model" when the
   model is active.

Detections below 0.3 confidence are discarded (`HoldDetection.swift`).

## Future: corrections as training data

Every scan ends with the user correcting boxes (adding missed holds, deleting
false positives). Those corrections are exactly the labels the next model
needs. Exporting them as training data is planned but not built.
