import 'dart:io';

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../services/drive_media_service.dart';
import '../services/geo_maps_link.dart';
import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';
import 'geo_location_picker_screen.dart';

class GeoMemoryViewerScreen extends StatefulWidget {
  const GeoMemoryViewerScreen({
    super.key,
    required this.service,
    required this.memory,
    required this.collections,
  });

  final GeoScrapbookService service;
  final GeoMemory memory;
  final List<GeoCollection> collections;

  @override
  State<GeoMemoryViewerScreen> createState() => _GeoMemoryViewerScreenState();
}

class _GeoMemoryViewerScreenState extends State<GeoMemoryViewerScreen> {
  late GeoMemory _memory = widget.memory;
  late final Set<String> _collectionIds = {...widget.memory.collectionIds};
  VideoPlayerController? _video;
  Future<void>? _videoReady;
  String _localImagePath = '';
  String? _mediaError;
  bool _loadingMedia = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _prepareMedia();
  }

  Future<void> _prepareMedia() async {
    final memory = _memory;
    if (memory.localMediaPath.isNotEmpty &&
        File(memory.localMediaPath).existsSync()) {
      if (memory.isVideo) {
        final controller = VideoPlayerController.file(
          File(memory.localMediaPath),
        );
        _video = controller;
        _videoReady = controller.initialize().then((_) {
          if (mounted) setState(() {});
        });
      } else {
        setState(() => _localImagePath = memory.localMediaPath);
      }
      return;
    }
    if (memory.hasDriveMedia) {
      _loadingMedia = true;
      try {
        final path = await DriveMediaService.localPath(
          fileId: memory.driveFileId,
          fileName: memory.driveFileName.isNotEmpty
              ? memory.driveFileName
              : (memory.isVideo ? 'memory.mp4' : 'memory.jpg'),
        );
        if (!mounted) return;
        if (memory.isVideo) {
          final controller = VideoPlayerController.file(File(path));
          _video = controller;
          _videoReady = controller.initialize().then((_) {
            if (mounted) setState(() {});
          });
        } else {
          setState(() => _localImagePath = path);
        }
      } catch (error) {
        if (mounted) {
          setState(
            () => _mediaError =
                'This memory could not be loaded from Google Drive.',
          );
        }
      } finally {
        if (mounted) setState(() => _loadingMedia = false);
      }
      return;
    }
    if (memory.isVideo && memory.downloadUrl.isNotEmpty) {
      final controller = VideoPlayerController.networkUrl(
        Uri.parse(memory.downloadUrl),
      );
      _video = controller;
      _videoReady = controller.initialize().then((_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _video?.dispose();
    super.dispose();
  }

  Future<void> _editPostcard() async {
    final draft = await showDialog<_PostcardDraft>(
      context: context,
      builder: (_) =>
          _PostcardEditorDialog(memory: _memory, service: widget.service),
    );
    if (draft == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final updated = await widget.service.updatePostcard(
        _memory,
        caption: draft.caption,
        story: draft.story,
        mood: draft.mood,
        locationName: draft.locationName,
        latitude: draft.latitude,
        longitude: draft.longitude,
        capturedAt: draft.capturedAt,
        clearLocation: draft.clearLocation,
      );
      if (!mounted) return;
      setState(() => _memory = updated);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(geoFriendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addToCollections() async {
    if (widget.collections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a collection first.')),
      );
      return;
    }
    final changed = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ADD TO COLLECTION',
                  style: TextStyle(
                    color: AppTheme.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.3,
                  ),
                ),
                const SizedBox(height: 10),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: widget.collections.length,
                    itemBuilder: (context, index) {
                      final collection = widget.collections[index];
                      final selected = _collectionIds.contains(collection.id);
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          collection.name,
                          style: const TextStyle(
                            color: AppTheme.ink,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          '${collection.memoryCount} memories',
                          style: const TextStyle(
                            color: AppTheme.muted,
                            fontSize: 10,
                          ),
                        ),
                        trailing: Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.add_circle_outline_rounded,
                          color: selected ? AppTheme.success : AppTheme.muted,
                        ),
                        onTap: () async {
                          try {
                            if (selected) {
                              await widget.service.removeMemoryFromCollection(
                                collection.id,
                                _memory.id,
                              );
                              setState(
                                () => _collectionIds.remove(collection.id),
                              );
                              setSheetState(() {});
                            } else {
                              await widget.service.addMemoryToCollection(
                                collection.id,
                                _memory.id,
                              );
                              setState(() => _collectionIds.add(collection.id));
                              setSheetState(() {});
                            }
                          } catch (error) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(geoFriendlyError(error)),
                                ),
                              );
                            }
                          }
                        },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    child: const Text('DONE'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (changed == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final collectionNames = widget.collections
        .where((collection) => _collectionIds.contains(collection.id))
        .map((collection) => collection.name)
        .toList(growable: false);
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Positioned.fill(child: _media()),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AppBar(
              backgroundColor: Colors.black.withValues(alpha: .28),
              foregroundColor: Colors.white,
              elevation: 0,
              actions: [
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.only(right: 14),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Edit postcard',
                    onPressed: _editPostcard,
                    icon: const Icon(Icons.edit_note_rounded),
                  ),
              ],
            ),
          ),
          DraggableScrollableSheet(
            initialChildSize: .38,
            minChildSize: .16,
            maxChildSize: .88,
            builder: (context, controller) => Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Color(0xF20D0E18), AppTheme.canvas],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                border: Border(top: BorderSide(color: AppTheme.line)),
              ),
              child: ListView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(22, 10, 22, 30),
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppTheme.line,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(13),
                          gradient: const LinearGradient(
                            colors: [Color(0xFF4A7C59), Color(0xFF2C4A3B)],
                          ),
                        ),
                        child: const Icon(
                          Icons.place_rounded,
                          color: AppTheme.successSoft,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _memory.locationName.trim().isEmpty
                                  ? 'Location not set'
                                  : _memory.locationName,
                              style: const TextStyle(
                                color: AppTheme.ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                height: 1.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              geoDateLabel(_memory.capturedAt, withTime: true),
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (_memory.caption.trim().isNotEmpty) ...[
                    const SizedBox(height: 22),
                    Text(
                      _memory.caption.trim(),
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 18,
                        height: 1.35,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (_memory.mood.trim().isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFF2E4A3C),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: AppTheme.success.withValues(alpha: .4),
                        ),
                      ),
                      child: Text(
                        _memory.mood,
                        style: const TextStyle(
                          color: AppTheme.successSoft,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                  if (_memory.story.trim().isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'THE STORY',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _memory.story.trim(),
                      style: const TextStyle(
                        color: AppTheme.ink,
                        fontSize: 13,
                        height: 1.65,
                      ),
                    ),
                  ],
                  if (collectionNames.isNotEmpty) ...[
                    const SizedBox(height: 20),
                    const Text(
                      'COLLECTIONS',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: collectionNames
                          .map(
                            (name) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 11,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.surfaceRaised,
                                borderRadius: BorderRadius.circular(18),
                                border: Border.all(color: AppTheme.line),
                              ),
                              child: Text(
                                name,
                                style: const TextStyle(
                                  color: AppTheme.ink,
                                  fontSize: 10,
                                ),
                              ),
                            ),
                          )
                          .toList(growable: false),
                    ),
                  ],
                  const SizedBox(height: 24),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy ? null : _addToCollections,
                          icon: const Icon(
                            Icons.collections_bookmark_rounded,
                            size: 17,
                          ),
                          label: const Text('COLLECTIONS'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _editPostcard,
                          icon: const Icon(Icons.edit_rounded, size: 17),
                          label: const Text('EDIT POSTCARD'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Original file · ${_memory.fileName}',
                    style: const TextStyle(color: AppTheme.muted, fontSize: 9),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _media() {
    if (_memory.isVideo) {
      final controller = _video;
      if (controller == null) {
        if (_loadingMedia) {
          return const Center(child: CircularProgressIndicator());
        }
        return const Center(
          child: Icon(
            Icons.videocam_off_rounded,
            color: Colors.white54,
            size: 40,
          ),
        );
      }
      return FutureBuilder<void>(
        future: _videoReady,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(30),
                child: Text(
                  'This video could not be played.\n${geoFriendlyError(snapshot.error!)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white70, height: 1.5),
                ),
              ),
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          return GestureDetector(
            onTap: () {
              setState(() {
                controller.value.isPlaying
                    ? controller.pause()
                    : controller.play();
              });
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                AspectRatio(
                  aspectRatio: controller.value.aspectRatio,
                  child: VideoPlayer(controller),
                ),
                if (!controller.value.isPlaying)
                  Container(
                    width: 62,
                    height: 62,
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: .45),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.play_arrow_rounded,
                      color: Colors.white,
                      size: 36,
                    ),
                  ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: VideoProgressIndicator(
                    controller,
                    allowScrubbing: true,
                    padding: const EdgeInsets.symmetric(vertical: 5),
                  ),
                ),
              ],
            ),
          );
        },
      );
    }
    if (_mediaError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(30),
          child: Text(
            _mediaError!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70, height: 1.5),
          ),
        ),
      );
    }
    if (_localImagePath.isNotEmpty) {
      return InteractiveViewer(
        minScale: .8,
        maxScale: 5,
        child: Center(
          child: Image.file(
            File(_localImagePath),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Center(
              child: Padding(
                padding: EdgeInsets.all(30),
                child: Text(
                  'This photo could not be opened from the Google Drive cache.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white70, height: 1.5),
                ),
              ),
            ),
          ),
        ),
      );
    }
    if (_memory.hasDriveMedia) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_memory.downloadUrl.isEmpty) {
      return const Center(
        child: Icon(
          Icons.broken_image_rounded,
          color: Colors.white54,
          size: 44,
        ),
      );
    }
    return InteractiveViewer(
      minScale: .8,
      maxScale: 5,
      child: Center(
        child: Image.network(
          _memory.downloadUrl,
          fit: BoxFit.contain,
          loadingBuilder: (context, child, progress) => progress == null
              ? child
              : const Center(child: CircularProgressIndicator()),
          errorBuilder: (_, _, _) => const Center(
            child: Padding(
              padding: EdgeInsets.all(30),
              child: Text(
                'This legacy photo could not be loaded from Firebase Storage.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, height: 1.5),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PostcardDraft {
  const _PostcardDraft({
    required this.caption,
    required this.story,
    required this.mood,
    required this.locationName,
    required this.latitude,
    required this.longitude,
    required this.capturedAt,
    required this.clearLocation,
  });

  final String caption;
  final String story;
  final String mood;
  final String locationName;
  final double? latitude;
  final double? longitude;
  final DateTime? capturedAt;
  final bool clearLocation;
}

class _PostcardEditorDialog extends StatefulWidget {
  const _PostcardEditorDialog({required this.memory, required this.service});

  final GeoMemory memory;
  final GeoScrapbookService service;

  @override
  State<_PostcardEditorDialog> createState() => _PostcardEditorDialogState();
}

class _PostcardEditorDialogState extends State<_PostcardEditorDialog> {
  late final TextEditingController _caption = TextEditingController(
    text: widget.memory.caption,
  );
  late final TextEditingController _story = TextEditingController(
    text: widget.memory.story,
  );
  late final TextEditingController _place = TextEditingController(
    text: widget.memory.locationName,
  );
  late final TextEditingController _lat = TextEditingController(
    text: widget.memory.latitude?.toStringAsFixed(6) ?? '',
  );
  late final TextEditingController _lng = TextEditingController(
    text: widget.memory.longitude?.toStringAsFixed(6) ?? '',
  );
  late final TextEditingController _mapsLink = TextEditingController();
  bool _resolvingLink = false;
  String? _linkError;
  late String _mood = geoMoods.contains(widget.memory.mood)
      ? widget.memory.mood
      : '';
  late DateTime? _date = widget.memory.capturedAt;

  @override
  void dispose() {
    _caption.dispose();
    _story.dispose();
    _place.dispose();
    _lat.dispose();
    _lng.dispose();
    _mapsLink.dispose();
    super.dispose();
  }

  Future<void> _applyMapsLink() async {
    final raw = _mapsLink.text.trim();
    if (raw.isEmpty) return;
    setState(() {
      _resolvingLink = true;
      _linkError = null;
    });
    final point = await resolveGoogleMapsLink(raw);
    if (!mounted) return;
    setState(() {
      _resolvingLink = false;
      if (point == null) {
        _linkError =
            'No coordinates found. Paste a Google Maps link or type '
            'latitude, longitude.';
        return;
      }
      _lat.text = point.latitude.toStringAsFixed(6);
      _lng.text = point.longitude.toStringAsFixed(6);
      final name = point.placeName?.trim();
      if (_place.text.trim().isEmpty && name != null && name.isNotEmpty) {
        _place.text = name;
      }
    });
  }

  Future<void> _saveDraft() async {
    if (_resolvingLink) return;
    final hasLatitude = _lat.text.trim().isNotEmpty;
    final hasLongitude = _lng.text.trim().isNotEmpty;
    if (_mapsLink.text.trim().isNotEmpty && (!hasLatitude || !hasLongitude)) {
      await _applyMapsLink();
      if (!mounted || _linkError != null) return;
    }
    final latitudeText = _lat.text.trim();
    final longitudeText = _lng.text.trim();
    if (latitudeText.isEmpty != longitudeText.isEmpty) {
      setState(() {
        _linkError = 'Enter both latitude and longitude, or leave both empty.';
      });
      return;
    }
    final latitude = double.tryParse(latitudeText);
    final longitude = double.tryParse(longitudeText);
    final clearLocation = latitudeText.isEmpty && longitudeText.isEmpty;
    if (!clearLocation &&
        (latitude == null ||
            longitude == null ||
            latitude < -90 ||
            latitude > 90 ||
            longitude < -180 ||
            longitude > 180)) {
      setState(() {
        _linkError = 'Those coordinates are not valid. Check and try again.';
      });
      return;
    }
    Navigator.of(context).pop(
      _PostcardDraft(
        caption: _caption.text,
        story: _story.text,
        mood: _mood,
        locationName: clearLocation ? '' : _place.text,
        latitude: clearLocation ? null : latitude,
        longitude: clearLocation ? null : longitude,
        capturedAt: _date,
        clearLocation: clearLocation,
      ),
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date ?? now,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 1),
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _pickLocation() async {
    final result = await pickGeoLocation(
      context,
      widget.service,
      initialLatitude: _lat.value.text.trim().isEmpty
          ? widget.memory.latitude
          : double.tryParse(_lat.text.trim()),
      initialLongitude: _lng.value.text.trim().isEmpty
          ? widget.memory.longitude
          : double.tryParse(_lng.text.trim()),
      initialName: _place.text.trim(),
    );
    if (result == null || !mounted) return;
    setState(() {
      _lat.text = result.latitude.toStringAsFixed(6);
      _lng.text = result.longitude.toStringAsFixed(6);
      _place.text = result.name;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppTheme.surface,
      title: const Text(
        'EDIT POSTCARD',
        style: TextStyle(fontSize: 13, letterSpacing: 1.3),
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _caption,
                decoration: const InputDecoration(
                  labelText: 'Caption',
                  hintText: 'A few words for this moment',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _story,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Personal story',
                  hintText: 'What happened here?',
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: _mood.isEmpty ? null : _mood,
                dropdownColor: AppTheme.surfaceRaised,
                decoration: const InputDecoration(labelText: 'Mood'),
                items: geoMoods
                    .map(
                      (mood) =>
                          DropdownMenuItem(value: mood, child: Text(mood)),
                    )
                    .toList(growable: false),
                onChanged: (value) => setState(() => _mood = value ?? ''),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDate,
                      icon: const Icon(Icons.calendar_month_rounded, size: 17),
                      label: Text(geoDateLabel(_date)),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Clear date',
                    onPressed: () => setState(() => _date = null),
                    icon: const Icon(Icons.close_rounded, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'LOCATION',
                      style: TextStyle(
                        color: AppTheme.muted,
                        fontSize: 9,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 1.3,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _pickLocation,
                    icon: const Icon(Icons.map_outlined, size: 16),
                    label: const Text('PICK ON MAP'),
                  ),
                ],
              ),
              TextField(
                controller: _place,
                decoration: const InputDecoration(
                  labelText: 'Place name',
                  hintText: 'City, neighbourhood or place',
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _mapsLink,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.go,
                onSubmitted: (_) => _applyMapsLink(),
                onChanged: (_) {
                  if (_linkError != null) setState(() => _linkError = null);
                },
                decoration: InputDecoration(
                  labelText: 'Google Maps link',
                  hintText: 'Paste a maps link to fill the coordinates',
                  helperText:
                      'Maps app → Share → Copy link, then paste it here',
                  suffixIcon: _resolvingLink
                      ? const Padding(
                          padding: EdgeInsets.all(14),
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                        )
                      : IconButton(
                          tooltip: 'Use this link',
                          onPressed: _applyMapsLink,
                          icon: const Icon(Icons.arrow_forward_rounded),
                        ),
                ),
              ),
              if (_linkError != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _linkError!,
                    style: const TextStyle(
                      color: AppTheme.danger,
                      fontSize: 10,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _lat,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Latitude'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextField(
                      controller: _lng,
                      keyboardType: const TextInputType.numberWithOptions(
                        signed: true,
                        decimal: true,
                      ),
                      decoration: const InputDecoration(labelText: 'Longitude'),
                    ),
                  ),
                ],
              ),
              if ((_lat.text.trim().isEmpty) != (_lng.text.trim().isEmpty))
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: Text(
                    'Enter both latitude and longitude, or leave both empty.',
                    style: TextStyle(color: AppTheme.danger, fontSize: 10),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('CANCEL'),
        ),
        FilledButton(
          onPressed: _resolvingLink ? null : _saveDraft,
          child: const Text('SAVE POSTCARD'),
        ),
      ],
    );
  }
}
