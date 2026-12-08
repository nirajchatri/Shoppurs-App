import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

class DirectionMapPage extends StatefulWidget {
  final String destinationAddress;
  final double? destinationLat;
  final double? destinationLng;

  const DirectionMapPage({
    Key? key,
    required this.destinationAddress,
    this.destinationLat,
    this.destinationLng,
  }) : super(key: key);

  @override
  State<DirectionMapPage> createState() => _DirectionMapPageState();
}

class _DirectionMapPageState extends State<DirectionMapPage> {
  static const String _mapsApiKey = 'AIzaSyDwGmQUxPyvUDDbojzLfBG8Cqk3yrAG2gg';
  static const Color _brand = Color(0xFF9B1B1B);

  GoogleMapController? _mapController;
  LatLng? _currentLocation;
  LatLng? _destination;
  final Set<Marker> _markers = {};
  final Set<Polyline> _polylines = {};
  bool _isLoading = true;
  String? _error;
  String? _statusMessage;
  String? _distanceText;
  String? _durationText;

  @override
  void initState() {
    super.initState();
    _loadDirections();
  }

  @override
  void dispose() {
    _mapController?.dispose();
    super.dispose();
  }

  Future<void> _loadDirections() async {
    setState(() {
      _isLoading = true;
      _error = null;
      _statusMessage = null;
    });

    try {
      final destination = await _resolveDestination();
      if (destination == null) {
        setState(() {
          _error = 'Could not find the delivery location on the map.';
          _isLoading = false;
        });
        return;
      }

      final current = await _getCurrentLocation();
      if (!mounted) return;

      setState(() {
        _destination = destination;
        _currentLocation = current;
        _markers
          ..clear()
          ..add(
            Marker(
              markerId: const MarkerId('destination'),
              position: destination,
              infoWindow: InfoWindow(
                title: 'Delivery location',
                snippet: widget.destinationAddress,
              ),
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed),
            ),
          );
        if (current != null) {
          _markers.add(
            Marker(
              markerId: const MarkerId('current'),
              position: current,
              infoWindow: const InfoWindow(title: 'Current location'),
              icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueAzure),
            ),
          );
        }
      });

      if (current != null) {
        await _loadRoute(current, destination);
      } else {
        setState(() {
          _statusMessage = 'Current location is unavailable. Showing the delivery location.';
        });
      }

      await _fitCamera();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  Future<LatLng?> _resolveDestination() async {
    if (widget.destinationLat != null &&
        widget.destinationLng != null &&
        widget.destinationLat != 0 &&
        widget.destinationLng != 0) {
      return LatLng(widget.destinationLat!, widget.destinationLng!);
    }

    final query = widget.destinationAddress.trim();
    if (query.isEmpty) return null;

    final locations = await locationFromAddress(query);
    if (locations.isEmpty) return null;
    return LatLng(locations.first.latitude, locations.first.longitude);
  }

  Future<LatLng?> _getCurrentLocation() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _statusMessage = 'Turn on location services to show directions from your current location.';
      return null;
    }

    var status = await Permission.location.status;
    if (status.isDenied) {
      status = await Permission.location.request();
    }
    if (!status.isGranted) {
      _statusMessage = 'Location permission is required to show directions from your current location.';
      return null;
    }

    final position = await Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
      timeLimit: const Duration(seconds: 12),
    );
    return LatLng(position.latitude, position.longitude);
  }

  Future<void> _loadRoute(LatLng origin, LatLng destination) async {
    final uri = Uri.https('maps.googleapis.com', '/maps/api/directions/json', {
      'origin': '${origin.latitude},${origin.longitude}',
      'destination': '${destination.latitude},${destination.longitude}',
      'mode': 'driving',
      'key': _mapsApiKey,
    });

    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List? ?? [];
      if (data['status'] == 'OK' && routes.isNotEmpty) {
        final route = routes.first as Map<String, dynamic>;
        final overview = route['overview_polyline'] as Map<String, dynamic>?;
        final encoded = overview?['points']?.toString() ?? '';
        final points = encoded.isNotEmpty ? _decodePolyline(encoded) : <LatLng>[origin, destination];
        final legs = route['legs'] as List? ?? [];
        String? distance;
        String? duration;
        if (legs.isNotEmpty) {
          final leg = legs.first as Map<String, dynamic>;
          distance = (leg['distance'] as Map?)?['text']?.toString();
          duration = (leg['duration'] as Map?)?['text']?.toString();
        }
        _applyRoute(points.isNotEmpty ? points : [origin, destination], distance, duration);
        return;
      }
    } catch (_) {
      // Google Directions may be unavailable; use a driving route fallback.
    }

    final fallbackApplied = await _loadOsrmRoute(origin, destination);
    if (fallbackApplied) return;

    if (!mounted) return;
    setState(() {
      _polylines
        ..clear()
        ..add(
          Polyline(
            polylineId: const PolylineId('route'),
            points: [origin, destination],
            color: _brand,
            width: 5,
          ),
        );
      _distanceText = _formatStraightDistance(origin, destination);
      _statusMessage = 'Showing the direct path from current location to delivery location.';
    });
  }

  Future<bool> _loadOsrmRoute(LatLng origin, LatLng destination) async {
    final uri = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${origin.longitude},${origin.latitude};${destination.longitude},${destination.latitude}'
      '?overview=full&geometries=geojson',
    );
    try {
      final response = await http.get(uri).timeout(const Duration(seconds: 15));
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final routes = data['routes'] as List? ?? [];
      if (data['code'] != 'Ok' || routes.isEmpty) return false;
      final route = routes.first as Map<String, dynamic>;
      final coordinates = ((route['geometry'] as Map?)?['coordinates'] as List?) ?? [];
      final points = <LatLng>[];
      for (final coordinate in coordinates) {
        if (coordinate is List && coordinate.length >= 2) {
          final lng = (coordinate[0] as num).toDouble();
          final lat = (coordinate[1] as num).toDouble();
          points.add(LatLng(lat, lng));
        }
      }
      if (points.length < 2) return false;
      final meters = (route['distance'] as num?)?.toDouble();
      final seconds = (route['duration'] as num?)?.toDouble();
      _applyRoute(
        points,
        meters == null ? null : _formatMeters(meters),
        seconds == null ? null : _formatDuration(seconds),
      );
      return true;
    } catch (_) {
      return false;
    }
  }

  void _applyRoute(List<LatLng> points, String? distance, String? duration) {
    if (!mounted) return;
    setState(() {
      _polylines
        ..clear()
        ..add(
          Polyline(
            polylineId: const PolylineId('route'),
            points: points,
            color: _brand,
            width: 5,
          ),
        );
      _distanceText = distance;
      _durationText = duration;
      _statusMessage = null;
    });
  }

  String _formatMeters(double meters) {
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km';
    }
    return '${meters.round()} m';
  }

  String _formatDuration(double seconds) {
    final minutes = (seconds / 60).round();
    if (minutes < 60) return '$minutes min';
    final hours = minutes ~/ 60;
    final remain = minutes % 60;
    return remain == 0 ? '$hours hr' : '$hours hr $remain min';
  }

  String _formatStraightDistance(LatLng origin, LatLng destination) {
    final meters = Geolocator.distanceBetween(
      origin.latitude,
      origin.longitude,
      destination.latitude,
      destination.longitude,
    );
    if (meters >= 1000) {
      return '${(meters / 1000).toStringAsFixed(1)} km';
    }
    return '${meters.round()} m';
  }

  List<LatLng> _decodePolyline(String encoded) {
    final points = <LatLng>[];
    var index = 0;
    var lat = 0;
    var lng = 0;

    while (index < encoded.length) {
      var shift = 0;
      var result = 0;
      int byte;
      do {
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      lat += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      shift = 0;
      result = 0;
      do {
        byte = encoded.codeUnitAt(index++) - 63;
        result |= (byte & 0x1f) << shift;
        shift += 5;
      } while (byte >= 0x20);
      lng += (result & 1) != 0 ? ~(result >> 1) : (result >> 1);

      points.add(LatLng(lat / 1e5, lng / 1e5));
    }
    return points;
  }

  Future<void> _fitCamera() async {
    final controller = _mapController;
    if (controller == null) return;

    final points = <LatLng>[
      if (_currentLocation != null) _currentLocation!,
      if (_destination != null) _destination!,
      ..._polylines.expand((polyline) => polyline.points),
    ];
    if (points.isEmpty) return;

    if (points.length == 1) {
      await controller.animateCamera(CameraUpdate.newLatLngZoom(points.first, 15));
      return;
    }

    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points) {
      minLat = minLat < point.latitude ? minLat : point.latitude;
      maxLat = maxLat > point.latitude ? maxLat : point.latitude;
      minLng = minLng < point.longitude ? minLng : point.longitude;
      maxLng = maxLng > point.longitude ? maxLng : point.longitude;
    }

    await controller.animateCamera(
      CameraUpdate.newLatLngBounds(
        LatLngBounds(
          southwest: LatLng(minLat, minLng),
          northeast: LatLng(maxLat, maxLng),
        ),
        72,
      ),
    );
  }

  Future<void> _openExternalDirections() async {
    if (_destination == null) return;
    final origin = _currentLocation;
    final uri = Uri.parse(
      origin == null
          ? 'https://www.google.com/maps/dir/?api=1&destination=${_destination!.latitude},${_destination!.longitude}&travelmode=driving'
          : 'https://www.google.com/maps/dir/?api=1&origin=${origin.latitude},${origin.longitude}&destination=${_destination!.latitude},${_destination!.longitude}&travelmode=driving',
    );
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final initialTarget = _destination ?? _currentLocation ?? const LatLng(19.0760, 72.8777);

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      appBar: AppBar(
        title: const Text(
          'Directions',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        backgroundColor: _brand,
        elevation: 0,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: _error != null && _destination == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.red, fontSize: 16),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      onPressed: _loadDirections,
                      style: ElevatedButton.styleFrom(backgroundColor: _brand),
                      child: const Text('Retry', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ),
            )
          : Stack(
              children: [
                GoogleMap(
                  initialCameraPosition: CameraPosition(target: initialTarget, zoom: 13),
                  myLocationEnabled: _currentLocation != null,
                  myLocationButtonEnabled: true,
                  markers: _markers,
                  polylines: _polylines,
                  onMapCreated: (controller) async {
                    _mapController = controller;
                    await _fitCamera();
                  },
                ),
                if (_isLoading)
                  const ColoredBox(
                    color: Color(0x66FFFFFF),
                    child: Center(
                      child: CircularProgressIndicator(
                        valueColor: AlwaysStoppedAnimation<Color>(_brand),
                      ),
                    ),
                  ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 16,
                  child: Card(
                    elevation: 4,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'Delivery location',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: _brand,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(widget.destinationAddress),
                          if (_distanceText != null) ...[
                            const SizedBox(height: 10),
                            Text(
                              _durationText == null
                                  ? 'Distance: $_distanceText'
                                  : '$_distanceText  •  $_durationText',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ],
                          if (_statusMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _statusMessage!,
                              style: TextStyle(color: Colors.grey.shade700, fontSize: 12),
                            ),
                          ],
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _destination == null ? null : _openExternalDirections,
                              icon: const Icon(Icons.directions, color: Colors.white),
                              label: const Text(
                                'Open in Google Maps',
                                style: TextStyle(color: Colors.white),
                              ),
                              style: ElevatedButton.styleFrom(backgroundColor: _brand),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
