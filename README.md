# Digital Sextant

An iOS app that determines your approximate geographic position by photographing
individual bright stars — an automated take on classical celestial navigation. This is
an educational/hobby app: GPS stays available purely as a ground-truth comparison
("here's what celestial navigation computed vs. your actual GPS position"), not as an
input to the position calculation itself.

Full design rationale lives in the plan this was built from:
`~/.claude/plans/clever-knitting-riddle.md` (on the machine that generated this code).

## Important: this needs a Mac to build

This code was written in a Linux environment with **no Swift toolchain and no
Xcode available**, so **nothing here has been compiled, run, or tested on-device**.
Everything below is source code and data written directly from the design plan and
from domain knowledge of celestial navigation and the relevant iOS APIs (CoreMotion,
AVFoundation, CoreLocation) — not verified output. Treat this as a strong first draft
to build and debug on a real Mac + iPhone, not as finished, working software.

Concretely, expect to spend real time on:
- Fixing any Swift compiler errors Xcode surfaces (some APIs, especially AVFoundation
  device/format APIs, are fiddly and version-sensitive).
- Verifying the sign conventions called out explicitly in code comments in
  `AttitudeService.swift` and `StarCentroidRefiner.swift` — these are flagged because a
  flipped sign produces plausible-but-wrong output with no obvious symptom.
- Tuning camera exposure/ISO settings in `CameraCaptureService.swift` for actual
  handheld night-sky conditions (see "Biggest open risk" below).
- Filling in the `EphemerisServiceTests.testGreenwichMeanSiderealTimeAgainstIndependentOracle`
  test, currently a stub — it needs a real reference value from an independent source
  (see the TODO comment in that file).

## Setup on a Mac

1. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).
2. From this directory, run `xcodegen generate` to produce `DigitalSextant.xcodeproj`.
3. Open the generated project in Xcode.
4. In the `DigitalSextant` target's signing settings, select your own Apple Developer
   Team (the `DEVELOPMENT_TEAM` in `project.yml` is left blank on purpose).
5. Build and run on a **physical iPhone** — the Simulator can't exercise the camera or
   CoreMotion, both of which this app fundamentally depends on.

## Project layout

```
DigitalSextant/
  DigitalSextantApp.swift       — @main entry point
  Models/                       — Star, Sight, PositionFix
  Services/
    SphericalGeometry.swift     — shared great-circle math (pure Foundation, no iOS deps)
    EphemerisService.swift      — GMST/GHA/star-position math (pure Foundation, no iOS deps)
    SightReductionSolver.swift  — the position-fix solver (pure Foundation, no iOS deps)
    StarCatalogRepository.swift — loads the bundled star catalog
    AttitudeService.swift       — CoreMotion wrapper (altitude/azimuth of the boresight)
    CameraCaptureService.swift  — AVFoundation capture (locked focus/exposure)
    StarCentroidRefiner.swift   — pixel-centroid based correction of the raw attitude
    LocationService.swift       — CoreLocation, used only for star-picker filtering + GPS comparison
  ViewModels/, Views/            — SwiftUI, MVVM
  Resources/StarCatalog.json    — bundled star data, see caveat below
DigitalSextantTests/            — XCTest unit tests for the math services
project.yml                     — XcodeGen project spec
```

The three files marked "pure Foundation, no iOS deps" above are the ones you could, in
principle, build and test in a plain command-line Swift Package on any platform (Linux
included) if you want to iterate on the math without touching Xcode at all — they don't
import any iOS-only frameworks.

## Star catalog data — verify before relying on it

`Resources/StarCatalog.json` contains the ~58 traditional navigational stars (Nautical
Almanac / Pub. 249 list) with J2000 RA/Dec/magnitude, **transcribed from memory** during
this app's initial build rather than pulled from a live catalog file. Treat the values
as approximate (good to roughly the nearest arcminute, but not verified against a
source) and cross-check against an authoritative reference — the current Nautical
Almanac, the Astronomical Almanac, or the Yale Bright Star Catalogue — before trusting
them for anything beyond this app's own teaching purposes. A transcription error here
would silently bias every fix computed using that star.

## Biggest open risk: handheld astrophotography

The single biggest unproven assumption in this whole project is whether a handheld
iPhone can actually get a usable image of a single star: it forces a tradeoff between
exposure time (star-trail blur from hand shake) and ISO noise, and modern phones'
computational noise-reduction pipelines may actively suppress a single bright point
source as "sensor noise." `CameraCaptureService.swift` locks focus to infinity and sets
a starting custom exposure (1/4s, high ISO), but this is a guess, not a tuned value.
**Recommend prototyping just the raw capture pipeline on real hardware, pointed at a
real star, before investing further time in the rest of the app.**

## What's deliberately NOT in this MVP

No AR star-chart overlay, no sight history/persistence across app launches, no iPad
support, no tutorial content beyond minimal in-app copy, no Sun/Moon/planet sights
(fixed stars only). See the plan file for the reasoning behind each cut.

## Verification once you're on a Mac

**Unit tests** (`DigitalSextantTests/`, runnable in the Simulator — no hardware needed):
- `EphemerisServiceTests`: JD/GMST at the J2000.0 epoch against exact closed-form
  values, a self-consistency check on the sidereal rate coefficient, and a no-oracle
  sanity check that Polaris' predicted altitude approximates observer latitude.
- `SightReductionSolverTests`: synthetic noiseless and noisy multi-star fixes recover
  a known observer position within tolerance; degenerate cases (too few sights,
  clustered/near-parallel stars) throw the expected errors instead of returning
  garbage.

**Manual on-device tests** (camera + CoreMotion need a physical device):
1. **Do this first**: hold the phone straight up (screen facing sky) and confirm
   `AttitudeService` reports altitude ≈ 90°; then hold it level and pointed at known
   true north and confirm altitude ≈ 0°, azimuth ≈ 0°. A wrong sign here silently
   corrupts every downstream sight, so don't trust anything else until this checks out.
2. On a clear night, identify real bright stars via a reference planetarium app
   (Sky Guide, Stellarium, etc.) and confirm the in-app star picker's visible-star list
   roughly matches reality.
3. Capture 4-5 sights spread across different compass bearings (not clustered — the
   app warns about this via the azimuth-spread indicator in the session view).
4. Compute the fix and compare to actual GPS. Expect tens of nautical miles of
   discrepancy given phone sensor noise, not GPS-grade accuracy — that gap is the
   point of the comparison, not a bug.
