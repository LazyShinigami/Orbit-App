import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';

class GeoLocationResult {
  const GeoLocationResult({
    required this.latitude,
    required this.longitude,
    required this.name,
  });

  final double latitude;
  final double longitude;
  final String name;
}

Future<GeoLocationResult?> pickGeoLocation(
  BuildContext context,
  GeoScrapbookService service, {
  double? initialLatitude,
  double? initialLongitude,
  String initialName = '',
}) => Navigator.of(context).push<GeoLocationResult>(
  MaterialPageRoute(
    builder: (_) => GeoLocationPickerScreen(
      service: service,
      initialLatitude: initialLatitude,
      initialLongitude: initialLongitude,
      initialName: initialName,
    ),
  ),
);

class GeoLocationPickerScreen extends StatefulWidget {
  const GeoLocationPickerScreen({
    super.key,
    required this.service,
    this.initialLatitude,
    this.initialLongitude,
    this.initialName = '',
  });

  final GeoScrapbookService service;
  final double? initialLatitude;
  final double? initialLongitude;
  final String initialName;

  @override
  State<GeoLocationPickerScreen> createState() =>
      _GeoLocationPickerScreenState();
}

class _GeoLocationPickerScreenState extends State<GeoLocationPickerScreen> {
  final MapController _map = MapController();
  late LatLng _point;
  late final TextEditingController _name;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _point = LatLng(widget.initialLatitude ?? 20, widget.initialLongitude ?? 0);
    _name = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    var name = _name.text.trim();
    if (name.isEmpty) {
      name = await widget.service.reverseGeocode(
        _point.latitude,
        _point.longitude,
      );
    }
    if (!mounted) return;
    Navigator.of(context).pop(
      GeoLocationResult(
        latitude: _point.latitude,
        longitude: _point.longitude,
        name: name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text(
        'PICK A PLACE',
        style: TextStyle(
          fontSize: 13,
          letterSpacing: 1.4,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    body: Column(
      children: [
        Expanded(
          child: FlutterMap(
            mapController: _map,
            options: MapOptions(
              initialCenter: _point,
              initialZoom: widget.initialLatitude == null ? 2 : 13,
              minZoom: 2,
              maxZoom: 19,
              onTap: (_, point) => setState(() => _point = point),
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.orbitvault.app',
              ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: _point,
                    width: 46,
                    height: 46,
                    child: const Icon(
                      Icons.location_on_rounded,
                      color: AppTheme.success,
                      size: 46,
                      shadows: [Shadow(color: Colors.black54, blurRadius: 8)],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
          color: AppTheme.surface,
          child: SafeArea(
            top: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_point.latitude.toStringAsFixed(5)}, '
                  '${_point.longitude.toStringAsFixed(5)}',
                  style: const TextStyle(
                    color: AppTheme.muted,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _name,
                  textInputAction: TextInputAction.done,
                  decoration: const InputDecoration(
                    hintText: 'Place name (optional)',
                    prefixIcon: Icon(Icons.place_outlined, size: 19),
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _saving ? null : _confirm,
                    icon: _saving
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_rounded, size: 18),
                    label: const Text('USE THIS LOCATION'),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Tap the map to move the pin.',
                  style: TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
