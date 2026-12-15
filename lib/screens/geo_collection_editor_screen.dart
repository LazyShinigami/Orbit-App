import 'package:flutter/material.dart';

import '../core/utils/geo_formatters.dart';
import '../models/geo_scrapbook.dart';
import '../services/geo_scrapbook_service.dart';
import '../theme/app_theme.dart';
import 'geo_scrapbook_widgets.dart';

class GeoCollectionEditorScreen extends StatefulWidget {
  const GeoCollectionEditorScreen({
    super.key,
    required this.service,
    required this.memories,
    this.collection,
  });

  final GeoScrapbookService service;
  final List<GeoMemory> memories;
  final GeoCollection? collection;

  bool get isEditing => collection != null;

  @override
  State<GeoCollectionEditorScreen> createState() =>
      _GeoCollectionEditorScreenState();
}

class _GeoCollectionEditorScreenState extends State<GeoCollectionEditorScreen> {
  late final TextEditingController _name = TextEditingController(
    text: widget.collection?.name ?? '',
  );
  late final TextEditingController _description = TextEditingController(
    text: widget.collection?.description ?? '',
  );
  late DateTime? _startDate = widget.collection?.startDate;
  late DateTime? _endDate = widget.collection?.endDate;
  late String? _coverMemoryId = widget.collection?.coverMemoryId;
  late Set<String> _selectedIds = {
    ...(widget.collection?.memoryIds ?? const <String>[]),
  };
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  GeoMemory? get _cover {
    if (_coverMemoryId == null) return null;
    for (final memory in widget.memories) {
      if (memory.id == _coverMemoryId) return memory;
    }
    return null;
  }

  Future<void> _pickDate({required bool start}) async {
    final now = DateTime.now();
    final initial = (start ? _startDate : _endDate) ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(now.year + 2),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _startDate = picked;
        if (_endDate != null && _endDate!.isBefore(picked)) _endDate = picked;
      } else {
        _endDate = picked;
        if (_startDate != null && _startDate!.isAfter(picked)) {
          _startDate = picked;
        }
      }
    });
  }

  Future<void> _pickCover() async {
    if (widget.memories.isEmpty) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'CHOOSE A COVER',
                      style: TextStyle(
                        color: AppTheme.ink,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.3,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(''),
                    child: const Text('NO COVER'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Flexible(
                child: GridView.builder(
                  shrinkWrap: true,
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    mainAxisSpacing: 8,
                    crossAxisSpacing: 8,
                    childAspectRatio: 1,
                  ),
                  itemCount: widget.memories.length,
                  itemBuilder: (context, index) {
                    final memory = widget.memories[index];
                    final selected = memory.id == _coverMemoryId;
                    return GestureDetector(
                      onTap: () => Navigator.of(context).pop(memory.id),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: selected ? AppTheme.success : AppTheme.line,
                            width: selected ? 2 : 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: GeoThumb(
                            url: memory.previewUrl,
                            driveFileId: memory.thumbDriveFileId,
                            localPath: memory.localThumbResolved,
                            fileName: memory.thumbDriveName,
                            showVideoIcon: memory.isVideo,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() => _coverMemoryId = picked.isEmpty ? null : picked);
  }

  Future<void> _chooseMemories() async {
    if (widget.memories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Import some memories first.')),
      );
      return;
    }
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      backgroundColor: AppTheme.surface,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) =>
          _MemoryPicker(memories: widget.memories, selectedIds: _selectedIds),
    );
    if (result == null || !mounted) return;
    setState(() => _selectedIds = result);
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Give this collection a name.')),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      if (widget.collection == null) {
        await widget.service.createCollection(
          name: name,
          description: _description.text,
          coverMemoryId: _coverMemoryId,
          startDate: _startDate,
          endDate: _endDate,
          memoryIds: _selectedIds.toList(),
        );
      } else {
        await widget.service.updateCollection(
          widget.collection!,
          name: name,
          description: _description.text,
          coverMemoryId: _coverMemoryId,
          startDate: _startDate,
          endDate: _endDate,
          memoryIds: _selectedIds.toList(),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(geoFriendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final collection = widget.collection;
    if (collection == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppTheme.surface,
        title: const Text('Delete collection?'),
        content: const Text(
          'The collection is removed. Its photos and videos stay in your memories.',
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
    setState(() => _saving = true);
    try {
      await widget.service.deleteCollection(collection);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(geoFriendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cover = _cover;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.isEditing ? 'EDIT COLLECTION' : 'NEW COLLECTION',
          style: const TextStyle(
            fontSize: 13,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w800,
          ),
        ),
        actions: [
          if (widget.isEditing)
            IconButton(
              tooltip: 'Delete collection',
              onPressed: _saving ? null : _delete,
              icon: const Icon(
                Icons.delete_outline_rounded,
                color: AppTheme.danger,
              ),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
        children: [
          GestureDetector(
            onTap: _pickCover,
            child: Container(
              height: 180,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: cover == null
                  ? ColoredBox(
                      color: AppTheme.surface,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: const [
                          Icon(
                            Icons.add_photo_alternate_outlined,
                            color: AppTheme.muted,
                            size: 34,
                          ),
                          SizedBox(height: 8),
                          Text(
                            'CHOOSE A COVER',
                            style: TextStyle(
                              color: AppTheme.muted,
                              fontSize: 9,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 1.4,
                            ),
                          ),
                        ],
                      ),
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        GeoThumb(
                          url: cover.previewUrl,
                          driveFileId: cover.thumbDriveFileId,
                          localPath: cover.localThumbResolved,
                          fileName: cover.thumbDriveName,
                          showVideoIcon: cover.isVideo,
                        ),
                        Positioned(
                          right: 12,
                          bottom: 12,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: .62),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Text(
                              'CHANGE COVER',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 8,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 22),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'Trip, city, neighbourhood or place',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Description',
              hintText: 'What makes this collection worth keeping?',
            ),
          ),
          const SizedBox(height: 20),
          const GeoSectionTitle('DATE RANGE'),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickDate(start: true),
                  icon: const Icon(Icons.first_page_rounded, size: 17),
                  label: Text(geoDateLabel(_startDate)),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => _pickDate(start: false),
                  icon: const Icon(Icons.last_page_rounded, size: 17),
                  label: Text(geoDateLabel(_endDate)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          GeoSectionTitle(
            'MEMORIES',
            trailing: TextButton(
              onPressed: _chooseMemories,
              child: Text('${_selectedIds.length} SELECTED'),
            ),
          ),
          if (_selectedIds.isEmpty)
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppTheme.line),
              ),
              child: const Text(
                'No memories yet. Add existing photos and videos to this collection; their original files are referenced, never copied.',
                style: TextStyle(
                  color: AppTheme.muted,
                  fontSize: 11,
                  height: 1.55,
                ),
              ),
            )
          else
            SizedBox(
              height: 84,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _selectedIds.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  GeoMemory? memory;
                  for (final item in widget.memories) {
                    if (item.id == _selectedIds.elementAt(index)) {
                      memory = item;
                      break;
                    }
                  }
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: SizedBox(
                      width: 84,
                      child: GeoThumb(
                        url: memory?.previewUrl ?? '',
                        driveFileId: memory?.thumbDriveFileId ?? '',
                        fileName: memory?.thumbDriveName ?? 'memory.jpg',
                        showVideoIcon: memory?.isVideo ?? false,
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _chooseMemories,
              icon: const Icon(Icons.playlist_add_rounded, size: 18),
              label: Text(
                _selectedIds.isEmpty ? 'ADD MEMORIES' : 'EDIT MEMORIES',
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 14),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded, size: 18),
            label: Text(
              widget.isEditing ? 'SAVE COLLECTION' : 'CREATE COLLECTION',
            ),
          ),
        ),
      ),
    );
  }
}

class _MemoryPicker extends StatefulWidget {
  const _MemoryPicker({required this.memories, required this.selectedIds});

  final List<GeoMemory> memories;
  final Set<String> selectedIds;

  @override
  State<_MemoryPicker> createState() => _MemoryPickerState();
}

class _MemoryPickerState extends State<_MemoryPicker> {
  late final Set<String> _selected = {...widget.selectedIds};
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final visible = widget.memories
        .where((memory) {
          if (query.isEmpty) return true;
          return memory.fileName.toLowerCase().contains(query) ||
              memory.locationName.toLowerCase().contains(query) ||
              memory.caption.toLowerCase().contains(query);
        })
        .toList(growable: false);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${_selected.length} SELECTED',
                    style: const TextStyle(
                      color: AppTheme.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(context).pop(_selected),
                  child: const Text('DONE'),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search by place or file name',
                prefixIcon: Icon(Icons.search_rounded, size: 19),
              ),
            ),
            const SizedBox(height: 10),
            Flexible(
              child: visible.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(30),
                      child: Text(
                        'No memories match that search.',
                        style: TextStyle(color: AppTheme.muted),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: visible.length,
                      itemBuilder: (context, index) {
                        final memory = visible[index];
                        final selected = _selected.contains(memory.id);
                        return ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: SizedBox(
                              width: 46,
                              height: 46,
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
                            '${geoDateLabel(memory.capturedAt)} · '
                            '${memory.locationName.isEmpty ? 'No place' : memory.locationName}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppTheme.muted,
                              fontSize: 10,
                            ),
                          ),
                          trailing: Icon(
                            selected
                                ? Icons.check_circle_rounded
                                : Icons.radio_button_unchecked_rounded,
                            color: selected ? AppTheme.success : AppTheme.muted,
                          ),
                          onTap: () => setState(() {
                            selected
                                ? _selected.remove(memory.id)
                                : _selected.add(memory.id);
                          }),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
