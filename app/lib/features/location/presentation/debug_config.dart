import 'package:flutter/foundation.dart';

/// Whether the developer location-override controls are available.
///
/// Always `false` in profile and release builds, so the controls are
/// compiled out of them.
const enableLocationOverrideControls = kDebugMode;
