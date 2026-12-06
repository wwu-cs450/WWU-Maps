## Plan: Load campus entrances and add OSRM routing

Calculate the shortest OSRM walking route from a real or developer-specified position to the campus building entrances.

**Steps**

1. Parse `app/assets/campus/campus.json` into building and entrance models.
2. Add a repository exposing `KRH` and all entrance coordinates.
3. Add an OSRM walking-route client with configurable endpoint/profile.
4. Route from the current position to every entrance and select the shortest result.
5. Display the entrance markers and selected OSRM polyline on the map.
6. Add debug-only location controls:
   - Tap a location on the map.
   - Enter latitude and longitude in a dialog.
   - Override GPS without requiring physical travel.
   - Resume the real GPS stream using a “Clear override” action.
7. Recalculate OSRM routes whenever the real or debug position changes.
8. Keep the existing map, floor-plan, and predefined path behavior unchanged.

**Scope exclusions**

- No indoor graph, stairs, elevators, cross-floor edges, or entrance-to-room routing.
- No existing Dijkstra graph expansion.
- No interior path drawn as part of this feature.

**Relevant files**

- `app/assets/campus/campus.json`
- `app/lib/features/map/presentation/map_page.dart`
- `app/lib/features/location/presentation/cubit/location_cubit.dart`
- `app/lib/features/location/domain/models/user_location.dart`
- `app/lib/main.dart`
- `app/pubspec.yaml`

**Verification**

1. Test all entrance coordinates parse correctly.
2. Inject an out-of-state coordinate and verify every entrance is queried.
3. Verify the shortest OSRM route is selected.
4. Test map-tap and text-coordinate overrides.
5. Reject invalid coordinates.
6. Verify clearing the override resumes GPS.
7. Confirm debug controls are absent from release builds.
8. Run `flutter analyze` and targeted Flutter tests.

The detailed plan is saved at `/memories/session/plan.md`.
