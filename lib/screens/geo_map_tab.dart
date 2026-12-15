import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../theme/app_theme.dart';
import 'geo_scrapbook_widgets.dart';

class GeoMapTab extends StatefulWidget {
  const GeoMapTab({
    super.key,
    required this.memories,
    required this.collections,
    required this.onOpenMemory,
    this.focusLatitude,
    this.focusLongitude,
    this.focusRequest = 0,
  });
  final List<GeoMemory> memories;
  final List<GeoCollection> collections;
  final void Function(GeoMemory) onOpenMemory;
  final double? focusLatitude;
  final double? focusLongitude;
  final int focusRequest;

  @override
  State<GeoMapTab> createState() => _GeoMapTabState();
}

class _GeoMapTabState extends State<GeoMapTab> {
  final MapController _controller = MapController();
  double _zoom = 3;

  List<GeoMemory> get _located =>
      widget.memories.where((memory) => memory.hasLocation).toList();

  LatLng get _initialCenter {
    if (widget.focusLatitude != null && widget.focusLongitude != null) {
      return LatLng(widget.focusLatitude!, widget.focusLongitude!);
    }
    final located = _located;
    if (located.isEmpty) return const LatLng(20, 0);
    final lat =
        located.fold<double>(0, (sum, m) => sum + m.latitude!) / located.length;
    final lng =
        located.fold<double>(0, (sum, m) => sum + m.longitude!) /
        located.length;
    return LatLng(lat, lng);
  }

  @override
  void didUpdateWidget(covariant GeoMapTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRequest != oldWidget.focusRequest &&
        widget.focusLatitude != null &&
        widget.focusLongitude != null) {
      _controller.move(
        LatLng(widget.focusLatitude!, widget.focusLongitude!),
        13,
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  List<_PinCluster> _clusters() {
    final located = _located;
    final tolerance = 360 / pow(2, _zoom) * .14;
    final groups = <String, List<GeoMemory>>{};
    for (final memory in located) {
      final latKey = (memory.latitude! / tolerance).floor();
      final lngKey = (memory.longitude! / tolerance).floor();
      groups.putIfAbsent('$latKey:$lngKey', () => []).add(memory);
    }
    return groups.values
        .map((items) {
          final lat =
              items.fold<double>(0, (sum, m) => sum + m.latitude!) /
              items.length;
          final lng =
              items.fold<double>(0, (sum, m) => sum + m.longitude!) /
              items.length;
          return _PinCluster(LatLng(lat, lng), items);
        })
        .toList(growable: false);
  }

  Future<void> _showCluster(_PinCluster cluster) async {
    final locationLabel = cluster.memories
        .map((memory) => memory.locationName)
        .firstWhere((name) => name.trim().isNotEmpty, orElse: () => '');
    final dated = cluster.memories
        .where((memory) => memory.capturedAt != null)
        .toList(growable: false);
    final dateLabel = dated.isEmpty
        ? 'Date unknown'
        : dated.length == 1
        ? geoDateLabel(dated.first.capturedAt)
        : '${geoDateLabel(dated.last.capturedAt)} – '
              '${geoDateLabel(dated.first.capturedAt)}';
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                locationLabel.isEmpty ? 'Pinned location' : locationLabel,
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${cluster.memories.length} memor'
                '${cluster.memories.length == 1 ? 'y' : 'ies'} · $dateLabel',
                style: const TextStyle(color: AppTheme.muted, fontSize: 10),
              ),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: cluster.memories.length,
                  itemBuilder: (context, index) {
                    final memory = cluster.memories[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: ClipRRect(
                        borderRadius: BorderRadius.circular(10),
                        child: SizedBox(
                          width: 50,
                          height: 50,
                          child: GeoThumb(
                            url: memory.previewUrl,
                            driveFileId: memory.thumbDriveFileId,
                            localPath: memory.localThumbResolved,
                            fileName: memory.thumbDriveName,
                            showVideoIcon: memory.isVideo,
                          ),
                        ),
                      ),
                      title: Text(
                        memory.caption.trim().isEmpty
                            ? memory.fileName
                            : memory.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.ink,
                          fontSize: 12,
                        ),
                      ),
                      subtitle: Text(
                        geoDateLabel(memory.capturedAt),
                        style: const TextStyle(
                          color: AppTheme.muted,
                          fontSize: 10,
                        ),
                      ),
                      onTap: () {
                        Navigator.of(sheetContext).pop();
                        widget.onOpenMemory(memory);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final clusters = _clusters();
    final located = _located;
    return Stack(
      children: [
        FlutterMap(
          mapController: _controller,
          options: MapOptions(
            initialCenter: _initialCenter,
            initialZoom: located.isEmpty ? 2 : (_zoom < 3 ? 4 : _zoom),
            minZoom: 2,
            maxZoom: 19,
            onPositionChanged: (camera, _) {
              if ((camera.zoom - _zoom).abs() > .05 && mounted) {
                setState(() => _zoom = camera.zoom);
              }
            },
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.orbitvault.app',
            ),
            MarkerLayer(
              markers: clusters
                  .map((cluster) {
                    final count = cluster.memories.length;
                    return Marker(
                      point: cluster.point,
                      width: count > 1 ? 50 : 44,
                      height: count > 1 ? 50 : 44,
                      child: GestureDetector(
                        onTap: () => _showCluster(cluster),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.successMuted,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: AppTheme.successSoft,
                              width: 2,
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black38,
                                blurRadius: 8,
                                offset: Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Center(
                            child: count > 1
                                ? Text(
                                    '$count',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  )
                                : const Icon(
                                    Icons.place_rounded,
                                    color: AppTheme.successSoft,
                                    size: 24,
                                  ),
                          ),
                        ),
                      ),
                    );
                  })
                  .toList(growable: false),
            ),
            SimpleAttributionLayer.singleLink(
              text: '© OpenStreetMap',
              textStyle: TextStyle(fontSize: 9, color: AppTheme.muted),
              backgroundColor: AppTheme.surface,
              foregroundColor: AppTheme.muted,
              showFlutterMapPrefix: false,
            ),
          ],
        ),
        if (located.isEmpty)
          Center(
            child: Container(
              margin: const EdgeInsets.all(30),
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: .94),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: AppTheme.line),
              ),
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.map_outlined, color: AppTheme.muted, size: 34),
                  SizedBox(height: 12),
                  Text(
                    'No pins yet',
                    style: TextStyle(
                      color: AppTheme.ink,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Memories with GPS appear here. Add a place from a memory postcard to pin it.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppTheme.muted,
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
          )
        else
          Positioned(
            top: 14,
            left: 14,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: .94),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.line),
              ),
              child: Text(
                '${clusters.length} places · ${located.length} memories',
                style: const TextStyle(
                  color: AppTheme.ink,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _PinCluster {
  const _PinCluster(this.point, this.memories);

  final LatLng point;
  final List<GeoMemory> memories;
}
