import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../services/geo_media_permission_service.dart';
import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';
import 'geo_collections_tab.dart';
import 'geo_discovery_tab.dart';
import 'geo_import_screen.dart';
import 'geo_map_tab.dart';
import 'geo_memories_tab.dart';
import 'geo_memory_viewer_screen.dart';
import 'geo_scrapbook_widgets.dart';
import 'geo_trails_tab.dart';

class GeoScrapbookScreen extends StatefulWidget {
  const GeoScrapbookScreen({super.key});

  @override
  State<GeoScrapbookScreen> createState() => _GeoScrapbookScreenState();
}

class _GeoScrapbookScreenState extends State<GeoScrapbookScreen> {
  late final GeoScrapbookService _service;
  late Stream<List<GeoMemory>> _memoriesStream;
  late Stream<List<GeoCollection>> _collectionsStream;
  int _index = 0;
  double? _focusLatitude;
  double? _focusLongitude;
  int _focusRequest = 0;
  bool _importing = false;

  static const _titles = [
    'MEMORIES',
    'MAP',
    'COLLECTIONS',
    'TRAVEL TRAILS',
    'DISCOVERY',
  ];

  @override
  void initState() {
    super.initState();
    _service = GeoScrapbookService(user: context.read<AuthUserProvider>().user);
    _memoriesStream = _service.watchMemories();
    _collectionsStream = _service.watchCollections();
  }

  void _retry() {
    setState(() {
      _memoriesStream = _service.watchMemories();
      _collectionsStream = _service.watchCollections();
    });
  }

  Future<void> _import() async {
    if (_importing) return;
    const permissions = GeoMediaPermissionService();
    final granted = await permissions.ensureMediaAccess();
    if (!mounted) return;
    if (!granted) {
      final choice = await _showMediaPermissionDialog();
      if (!mounted || choice != _MediaAccessChoice.picker) return;
    }
    setState(() => _importing = true);
    try {
      final files = await ImagePicker().pickMultipleMedia();
      if (files.isEmpty || !mounted) return;
      final imported = await Navigator.of(context).push<int>(
        MaterialPageRoute(
          builder: (_) => GeoImportScreen(service: _service, files: files),
        ),
      );
      if (!mounted || imported == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            imported == 0
                ? 'No new media was imported.'
                : 'Imported $imported memor${imported == 1 ? 'y' : 'ies'}.',
          ),
        ),
      );
    } on PlatformException catch (error) {
      if (!mounted) return;
      if (geoIsMediaPermissionError(error)) {
        await _showMediaPermissionDialog();
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(geoFriendlyError(error))));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(geoFriendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<_MediaAccessChoice> _showMediaPermissionDialog() async {
    final choice = await showDialog<_MediaAccessChoice>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Allow photo & video access'),
        content: const Text(
          'Orbit needs media access to import your memories. You can allow it '
          'in your phone settings, or keep using the system picker without '
          'broad library access.',
          style: TextStyle(color: AppTheme.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.of(context).pop(_MediaAccessChoice.picker),
            child: const Text('CHOOSE ANYWAY'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(_MediaAccessChoice.settings),
            child: const Text('OPEN SETTINGS'),
          ),
        ],
      ),
    );
    if (choice == _MediaAccessChoice.settings) {
      await const GeoMediaPermissionService().openSettings();
    }
    return choice ?? _MediaAccessChoice.cancel;
  }

  void _openOnMap(GeoMemory memory) {
    if (!memory.hasLocation) return;
    setState(() {
      _focusLatitude = memory.latitude;
      _focusLongitude = memory.longitude;
      _focusRequest++;
      _index = 1;
    });
  }

  Future<void> _openMemory(
    GeoMemory memory,
    List<GeoCollection> collections,
  ) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => GeoMemoryViewerScreen(
          service: _service,
          memory: memory,
          collections: collections,
        ),
      ),
    );
  }

  Future<void> _deleteMemory(GeoMemory memory) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Delete memory?'),
        content: const Text(
          'This removes the photo or video from Storage and from every collection. This cannot be undone.',
          style: TextStyle(color: AppTheme.muted, height: 1.5),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('KEEP IT'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppTheme.dangerStrong,
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('DELETE'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.deleteMemory(memory);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Memory deleted.')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(geoFriendlyError(error))));
      }
    }
  }

  Future<void> _addToCollections(
    GeoMemory memory,
    List<GeoCollection> collections,
  ) async {
    if (collections.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create a collection first.')),
      );
      return;
    }
    final selected = <String>{...memory.collectionIds};
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          return SafeArea(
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
                  const SizedBox(height: 8),
                  Flexible(
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: collections.length,
                      itemBuilder: (context, index) {
                        final collection = collections[index];
                        final isSelected = selected.contains(collection.id);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            collection.name,
                            style: const TextStyle(
                              color: AppTheme.ink,
                              fontSize: 13,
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
                            isSelected
                                ? Icons.check_circle_rounded
                                : Icons.add_circle_outline_rounded,
                            color: isSelected
                                ? AppTheme.success
                                : AppTheme.muted,
                          ),
                          onTap: () async {
                            try {
                              if (isSelected) {
                                await _service.removeMemoryFromCollection(
                                  collection.id,
                                  memory.id,
                                );
                                selected.remove(collection.id);
                              } else {
                                await _service.addMemoryToCollection(
                                  collection.id,
                                  memory.id,
                                );
                                selected.add(collection.id);
                              }
                              setSheetState(() {});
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
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetContext).pop(),
                      child: const Text('DONE'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          Container(
            width: 31,
            height: 31,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(11),
              gradient: const LinearGradient(
                colors: [Color(0xFF4A7C59), Color(0xFF2C4A3B)],
              ),
            ),
            child: const Icon(
              Icons.public_rounded,
              color: AppTheme.successSoft,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Text(
            _titles[_index],
            style: const TextStyle(
              fontSize: 13,
              letterSpacing: 1.4,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
      actions: [
        IconButton(
          tooltip: 'Import memories',
          onPressed: _importing ? null : _import,
          icon: _importing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.add_photo_alternate_outlined),
        ),
      ],
    ),
    body: StreamBuilder<List<GeoMemory>>(
      stream: _memoriesStream,
      builder: (context, memorySnapshot) {
        if (memorySnapshot.hasError) {
          return GeoErrorState(error: memorySnapshot.error!, onRetry: _retry);
        }
        if (!memorySnapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final memories = memorySnapshot.data!;
        return StreamBuilder<List<GeoCollection>>(
          stream: _collectionsStream,
          builder: (context, collectionSnapshot) {
            if (collectionSnapshot.hasError) {
              return GeoErrorState(
                error: collectionSnapshot.error!,
                onRetry: _retry,
              );
            }
            if (!collectionSnapshot.hasData) {
              return const Center(child: CircularProgressIndicator());
            }
            final collections = collectionSnapshot.data!;
            switch (_index) {
              case 0:
                return GeoMemoriesTab(
                  memories: memories,
                  collections: collections,
                  onImport: _import,
                  onOpen: (memory) => _openMemory(memory, collections),
                  onDelete: _deleteMemory,
                  onAddToCollections: (memory) =>
                      _addToCollections(memory, collections),
                );
              case 1:
                return GeoMapTab(
                  memories: memories,
                  collections: collections,
                  focusLatitude: _focusLatitude,
                  focusLongitude: _focusLongitude,
                  focusRequest: _focusRequest,
                  onOpenMemory: (memory) => _openMemory(memory, collections),
                );
              case 2:
                return GeoCollectionsTab(
                  service: _service,
                  memories: memories,
                  collections: collections,
                );
              case 3:
                return GeoTrailsTab(
                  service: _service,
                  memories: memories,
                  collections: collections,
                  onOpenMemory: (memory) => _openMemory(memory, collections),
                );
              default:
                return GeoDiscoveryTab(
                  memories: memories,
                  collections: collections,
                  onOpenMemory: (memory) => _openMemory(memory, collections),
                  onOpenMap: _openOnMap,
                );
            }
          },
        );
      },
    ),
    bottomNavigationBar: NavigationBar(
      selectedIndex: _index,
      onDestinationSelected: (value) => setState(() => _index = value),
      backgroundColor: AppTheme.surface,
      indicatorColor: const Color(0xFF335544),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.photo_library_outlined),
          selectedIcon: Icon(Icons.photo_library_rounded),
          label: 'Memories',
        ),
        NavigationDestination(
          icon: Icon(Icons.map_outlined),
          selectedIcon: Icon(Icons.map_rounded),
          label: 'Map',
        ),
        NavigationDestination(
          icon: Icon(Icons.collections_bookmark_outlined),
          selectedIcon: Icon(Icons.collections_bookmark_rounded),
          label: 'Collections',
        ),
        NavigationDestination(
          icon: Icon(Icons.route_outlined),
          selectedIcon: Icon(Icons.route_rounded),
          label: 'Trails',
        ),
        NavigationDestination(
          icon: Icon(Icons.auto_awesome_outlined),
          selectedIcon: Icon(Icons.auto_awesome_rounded),
          label: 'Discover',
        ),
      ],
    ),
  );
}

// Result of the media-permission explainer shown before or after an import.
enum _MediaAccessChoice { picker, settings, cancel }
