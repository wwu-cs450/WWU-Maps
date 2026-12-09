<p align="center">
  <img src="docs/images/banner.png" alt="The WWU Maps app icon over line drawings of the Kretschmar Hall / Chan Shun Pavilion floor plans" />
</p>

<h1 align="center">WWU Maps</h1>

<p align="center">
  <a href="https://github.com/wwu-cs450/WWU-Maps/actions/workflows/ci.yml"><img src="https://github.com/wwu-cs450/WWU-Maps/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI" /></a>
  <img src="https://img.shields.io/badge/Flutter-stable-02569B?logo=flutter&logoColor=white" alt="Flutter stable" />
  <img src="https://img.shields.io/badge/Dart-3.13%2B-0175C2?logo=dart&logoColor=white" alt="Dart 3.13+" />
  <img src="https://img.shields.io/badge/platforms-iOS%20%7C%20Android-blue" alt="Platforms: iOS and Android" />
  <img src="https://img.shields.io/badge/map%20data-OpenStreetMap-7EBC6F?logo=openstreetmap&logoColor=white" alt="Map data: OpenStreetMap" />
</p>

<p align="center">
  <b>WWU Maps</b> finds your way around <a href="https://www.wallawalla.edu">Walla Walla University</a>, from the parking lot to the room.
</p>

WWU Maps is a Flutter app. It shows the campus on OpenStreetMap with building floor plans drawn on top. Search for a room and it shows you where the room is and how to get there: a walking route to the building's nearest entrance, then a path through the building.

The first building mapped is Kretschmar Hall / Chan Shun Pavilion (KRH-CSP), floors 1 to 3.

## What it does

- **Campus map:** OpenStreetMap tiles via [`flutter_map`](https://pub.dev/packages/flutter_map).
- **Indoor floor plans:** each floor is a georeferenced GeoJSON file, drawn with rooms, doors, walls and stairs in their real position on the map.
- **Floor selector:** switch between the floors of a building.
- **Room search:** type a room number (for example `210`). The map switches to that room's floor, moves to it and highlights it.
- **Your location:** a blue dot and accuracy circle from the device's GPS, with a dialog explaining what to do if location is off or not allowed.
- **Walking directions to the building:** a walking route from where you are to the nearest building entrance, with every entrance marked on the map and a card showing the route. Routes come from a public [OSRM](https://project-osrm.org) server using OpenStreetMap footpaths, so this needs an internet connection.
- **Indoor routes (early):** after a search, the app draws the shortest path through the building to the room.

## Getting started

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (stable channel; the app needs Dart 3.13.5 or newer).

The Flutter project lives in `app/`, so run every Flutter command from there:

```sh
cd app
flutter pub get
flutter run
```

In VS Code you can instead use the **app** launch configuration in `.vscode/launch.json`.

### Debugging options

- **Fake your location:** debug builds have a button in the bottom-right corner for setting your location by tapping the map or typing coordinates, so you can test routes without walking anywhere. It is left out of profile and release builds.
- **Show the indoor path graph:** `flutter run --dart-define=SHOW_PATH_PLANNING_DEBUG_NODES=true` draws the graph's nodes on the map.
- **Use another routing server:** walking routes use FOSSGIS's public OSRM server by default. Point the app at another one with `--dart-define=OSRM_BASE_URL=<url>` and `--dart-define=OSRM_PROFILE=<profile>`.

## Checks

CI runs on every pull request and on pushes to `main` (see `.github/workflows/ci.yml`). Run the same checks locally from `app/` before you push:

```sh
dart format .          # CI fails if anything is left unformatted
flutter analyze
flutter test
```

The tests load the real floor plan files, so they also catch mistakes in hand-edited GeoJSON.

## Project layout

```
app/                     The Flutter app
  lib/features/          One folder per feature, each split into domain / data / presentation
    campus/              Campus buildings and their entrances
    location/            GPS location, and the debug location override
    map/                 Map screen, floor plans, floor selector, route drawing
    search/              Room search
    outdoor-routing/     Walking routes to building entrances (OSRM)
    path-planning/       Indoor path graph and shortest-path finder
  assets/maps/           Floor plans as GeoJSON, one file per floor
  assets/campus/         Building and entrance data
  test/                  Tests, laid out like lib/
docs/                    Architecture and floor plan docs
reference/               Original floor plan images and the room list they were checked against
.claude/skills/          The trace-floor-plan skill for turning plan images into GeoJSON
```

## Documentation

- [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md): how the code is organised into features and layers, how cubits and repositories fit together, how to add a feature and how to test it.
- [docs/FLOOR_PLANS.md](docs/FLOOR_PLANS.md): the floor plan GeoJSON format, how the app draws it, how to edit a floor and how to add a new building.

## Adding a building or floor

Floor plans start from an image of the plan and end as a GeoJSON file in `app/assets/maps/<BUILDING>/`. You can trace it by hand in QGIS, or have Claude Code trace it with the [`trace-floor-plan`](.claude/skills/trace-floor-plan/SKILL.md) skill. Remember to list the new file under `assets:` in `app/pubspec.yaml`. The full steps are in [docs/FLOOR_PLANS.md](docs/FLOOR_PLANS.md#adding-a-building).
