import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:latlong2/latlong.dart';
import 'package:wwu_maps_app/features/location/domain/coordinate_parser.dart';
import 'package:wwu_maps_app/features/location/domain/location_repository.dart';
import 'package:wwu_maps_app/features/location/domain/models/location_exception.dart';
import 'package:wwu_maps_app/features/location/domain/models/user_location.dart';
import 'package:wwu_maps_app/features/location/presentation/cubit/location_state.dart';

/// Tracks the user's location for any screen that needs it.
///
/// In debug builds the location can be overridden by hand with
/// [overrideLocation]. The real location stream keeps running underneath so
/// [clearOverride] can go straight back to the latest GPS state.
class LocationCubit extends Cubit<LocationState> {
  LocationCubit(this._repository) : super(const LocationLoading());

  final LocationRepository _repository;
  StreamSubscription<UserLocation>? _subscription;

  /// The latest state reported by the real location stream.
  LocationState _realState = const LocationLoading();
  UserLocation? _override;

  bool get canOpenSettings => _repository.canOpenSettings;

  /// Whether a hand-picked location is currently replacing the GPS one.
  bool get isOverridden => _override != null;

  /// Starts listening to location updates.
  void start() {
    unawaited(_subscription?.cancel());
    _subscription = _repository.watchLocation().listen(
      (location) => _emitReal(LocationTracking(location)),
      onError: (Object error, StackTrace stackTrace) {
        if (error is LocationException) {
          _emitReal(LocationUnavailable(error.failure));
        } else {
          addError(error, stackTrace);
        }
      },
    );
  }

  /// Starts over after a failure, e.g. once the user has granted permission.
  void retry() {
    _emitReal(const LocationLoading());
    start();
  }

  /// Replaces the GPS location with [point] until [clearOverride] is called.
  ///
  /// Throws an [ArgumentError] if [point] is not a valid coordinate.
  void overrideLocation(LatLng point) {
    if (!isValidCoordinate(point.latitude, point.longitude)) {
      throw ArgumentError.value(point, 'point', 'Not a valid coordinate');
    }
    _override = UserLocation.override(point);
    emit(LocationTracking(_override!));
  }

  /// Goes back to the real location stream.
  void clearOverride() {
    if (_override == null) {
      return;
    }
    _override = null;
    emit(_realState);
  }

  void _emitReal(LocationState state) {
    _realState = state;
    if (_override == null) {
      emit(state);
    }
  }

  Future<void> openLocationSettings() => _repository.openLocationSettings();

  Future<void> openAppSettings() => _repository.openAppSettings();

  @override
  Future<void> close() async {
    await _subscription?.cancel();
    return super.close();
  }
}
