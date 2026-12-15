import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../core/utils/geo_formatters.dart';
import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';
import 'geo_location_picker_screen.dart';
import 'geo_scrapbook_widgets.dart';

class GeoImportScreen extends StatefulWidget {
  const GeoImportScreen({
    super.key,
    required this.service,
    required this.files,
  });

  final GeoScrapbookService service;
  final List<XFile> files;

  @override
  State<GeoImportScreen> createState() => _GeoImportScreenState();
}

class _DraftRow {
  _DraftRow(this.draft)
    : latitude = draft.latitude,
      longitude = draft.longitude,
      locationName = draft.locationName,
      selected = true;

  final GeoImportDraft draft;
  double? latitude;
  double? longitude;
  String locationName;
  bool selected;
  double progress = 0;
  String? error;
  bool imported = false;
}

class _GeoImportScreenState extends State<GeoImportScreen> {
  final List<_DraftRow> _rows = [];
  final List<String> _failedPreparation = [];
  bool _preparing = true;
  bool _importing = false;
  int _prepared = 0;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    for (final file in widget.files) {
      if (!mounted) return;
      try {
        final draft = await widget.service.prepareImport(file);
        if (!mounted) return;
        setState(() {
          _rows.add(_DraftRow(draft));
          _prepared++;
        });
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _prepared++;
          _failedPreparation.add(
            '${_shortName(file.path)} · ${geoFriendlyError(error)}',
          );
        });
      }
    }
    if (mounted) setState(() => _preparing = false);
  }

  Future<void> _setLocation(_DraftRow row) async {
    final result = await pickGeoLocation(
      context,
      widget.service,
      initialLatitude: row.latitude,
      initialLongitude: row.longitude,
      initialName: row.locationName,
    );
    if (result == null || !mounted) return;
    setState(() {
      row.latitude = result.latitude;
      row.longitude = result.longitude;
      row.locationName = result.name;
    });
  }

  Future<void> _import() async {
    final chosen = _rows
        .where((row) => row.selected && !row.imported && row.error == null)
        .toList();
    if (chosen.isEmpty) return;
    final missing = chosen.where((row) => row.latitude == null).length;
    if (missing > 0) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text('Some memories have no place'),
          content: Text(
            '$missing of ${chosen.length} memories could not find GPS data. '
            'You can import them anyway and add a location later from the postcard editor.',
            style: const TextStyle(color: AppTheme.muted, height: 1.5),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('REVIEW'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('IMPORT ANYWAY'),
            ),
          ],
        ),
      );
      if (proceed != true) return;
    }

    setState(() {
      _importing = true;
      for (final row in chosen) {
        row.progress = 0;
        row.error = null;
      }
    });

    var imported = 0;
    for (final row in chosen) {
      try {
        await widget.service.importDraft(
          row.draft,
          latitude: row.latitude,
          longitude: row.longitude,
          locationName: row.locationName,
          onProgress: (progress) {
            if (mounted) setState(() => row.progress = progress);
          },
        );
        imported++;
        if (mounted) {
          setState(() {
            row.imported = true;
            row.progress = 1;
          });
        }
      } catch (error) {
        if (mounted) {
          setState(() {
            row.error = geoFriendlyError(error);
            row.progress = 0;
          });
        }
      }
    }

    if (!mounted) return;
    setState(() => _importing = false);
    final failures = chosen.where((row) => row.error != null).length;
    if (failures == 0) {
      Navigator.of(context).pop(imported);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '$imported imported · $failures failed. Failed items stay here so you can retry.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_importing,
    child: Scaffold(
      appBar: AppBar(
        title: const Text(
          'IMPORT MEMORIES',
          style: TextStyle(
            fontSize: 13,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w800,
          ),
        ),
      ),
      body: _preparing
          ? _preparingBody()
          : Column(
              children: [
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 120),
                    children: [
                      _summary(),
                      if (_failedPreparation.isNotEmpty) ...[
                        const SizedBox(height: 14),
                        _failedCard(),
                      ],
                      const SizedBox(height: 16),
                      const GeoSectionTitle('REVIEW'),
                      ..._rows.map(_rowCard),
                      if (_rows.isEmpty && _failedPreparation.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 18),
                          child: Text(
                            'No files could be prepared. Go back and try another selection.',
                            style: TextStyle(
                              color: AppTheme.muted,
                              height: 1.5,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                _importBar(),
              ],
            ),
    ),
  );

  Widget _preparingBody() {
    final total = widget.files.length;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 20),
            Text(
              'Reading metadata · $_prepared / $total',
              style: const TextStyle(color: AppTheme.ink, fontSize: 13),
            ),
            const SizedBox(height: 8),
            const Text(
              'GPS, capture dates and thumbnails are being extracted on this device.',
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
    );
  }

  Widget _summary() {
    final withGps = _rows.where((row) => row.latitude != null).length;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF233B31), Color(0xFF18231F)],
        ),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF335544)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.travel_explore_rounded,
            color: AppTheme.success,
            size: 27,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${_rows.length} media ready',
                  style: const TextStyle(
                    color: AppTheme.ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '$withGps with GPS · ${_rows.length - withGps} need a place',
                  style: const TextStyle(color: AppTheme.muted, fontSize: 10),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _failedCard() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFF3A2528),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFF6B3C41)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'COULD NOT BE READ',
          style: TextStyle(
            color: AppTheme.danger,
            fontSize: 9,
            fontWeight: FontWeight.w900,
            letterSpacing: 1.3,
          ),
        ),
        const SizedBox(height: 7),
        ..._failedPreparation.map(
          (failure) => Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              failure,
              style: const TextStyle(
                color: Color(0xFFE9C5BF),
                fontSize: 10,
                height: 1.4,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _rowCard(_DraftRow row) {
    final draft = row.draft;
    final hasPlace = row.latitude != null && row.longitude != null;
    return Opacity(
      opacity: row.selected ? 1 : .48,
      child: Container(
        margin: const EdgeInsets.only(bottom: 12),
        decoration: BoxDecoration(
          color: AppTheme.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(
            color: row.error != null ? const Color(0xFF6B3C41) : AppTheme.line,
          ),
        ),
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Checkbox(
                    value: row.selected,
                    onChanged: row.imported || _importing
                        ? null
                        : (value) => setState(() {
                            row.selected = value ?? false;
                          }),
                  ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox(
                      width: 66,
                      height: 66,
                      child: _draftThumb(row),
                    ),
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          draft.fileName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppTheme.ink,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          geoDateLabel(draft.capturedAt),
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 10,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Row(
                          children: [
                            Icon(
                              hasPlace
                                  ? Icons.place_rounded
                                  : Icons.location_off_rounded,
                              size: 12,
                              color: hasPlace
                                  ? AppTheme.success
                                  : AppTheme.danger,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                hasPlace
                                    ? (row.locationName.isEmpty
                                          ? '${row.latitude!.toStringAsFixed(4)}, '
                                                '${row.longitude!.toStringAsFixed(4)}'
                                          : row.locationName)
                                    : 'No GPS · assign a place',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: hasPlace
                                      ? AppTheme.muted
                                      : AppTheme.danger,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Set location',
                    onPressed: _importing ? null : () => _setLocation(row),
                    icon: const Icon(Icons.edit_location_alt_rounded, size: 20),
                  ),
                ],
              ),
            ),
            if (draft.isVideo)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'VIDEO · a thumbnail is generated for the map and lists',
                    style: TextStyle(color: AppTheme.muted, fontSize: 9),
                  ),
                ),
              ),
            if (_importing && row.selected)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: row.progress == 0 ? null : row.progress,
                    minHeight: 4,
                    backgroundColor: AppTheme.surfaceRaised,
                  ),
                ),
              ),
            if (row.error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    row.error!,
                    style: const TextStyle(
                      color: AppTheme.danger,
                      fontSize: 10,
                      height: 1.4,
                    ),
                  ),
                ),
              ),
            if (row.imported)
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle_rounded,
                        color: AppTheme.success,
                        size: 15,
                      ),
                      SizedBox(width: 5),
                      Text(
                        'Saved to the scrapbook',
                        style: TextStyle(color: AppTheme.success, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _draftThumb(_DraftRow row) {
    final thumb = row.draft.thumbnail;
    if (thumb == null || thumb.isEmpty) {
      return ColoredBox(
        color: AppTheme.surfaceRaised,
        child: Icon(
          row.draft.isVideo
              ? Icons.videocam_rounded
              : Icons.broken_image_rounded,
          color: AppTheme.muted,
          size: 24,
        ),
      );
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(thumb, fit: BoxFit.cover),
        if (row.draft.isVideo)
          const Align(
            alignment: Alignment.bottomRight,
            child: Padding(
              padding: EdgeInsets.all(4),
              child: Icon(
                Icons.play_circle_fill_rounded,
                color: Colors.white,
                size: 17,
                shadows: [Shadow(color: Colors.black54, blurRadius: 5)],
              ),
            ),
          ),
      ],
    );
  }

  Widget _importBar() {
    final selected = _rows.where((row) => row.selected && !row.imported).length;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      decoration: const BoxDecoration(
        color: AppTheme.surface,
        border: Border(top: BorderSide(color: AppTheme.line)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _importing || selected == 0 ? null : _import,
            icon: _importing
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.cloud_upload_rounded, size: 18),
            label: Text(
              _importing
                  ? 'IMPORTING…'
                  : 'IMPORT $selected MEMOR${selected == 1 ? 'Y' : 'IES'}',
            ),
          ),
        ),
      ),
    );
  }

  static String _shortName(String path) {
    final normalized = path.replaceAll('\\', '/');
    final slash = normalized.lastIndexOf('/');
    return slash >= 0 ? normalized.substring(slash + 1) : normalized;
  }
}
