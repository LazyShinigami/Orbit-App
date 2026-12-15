import 'dart:async';
import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../auth/auth_user_provider.dart';
import '../data/firestore_notes_repository.dart';
import '../models/orbit_note.dart';
import '../theme/app_theme.dart';

class NotesScreen extends StatelessWidget {
  const NotesScreen({super.key, this.initialNoteId, this.openNew = false});

  final String? initialNoteId;
  final bool openNew;

  @override
  Widget build(BuildContext context) => _NotesListScreen(
    user: context.watch<AuthUserProvider>().user,
    initialNoteId: initialNoteId,
    openNew: openNew,
  );
}

class _NotesListScreen extends StatefulWidget {
  const _NotesListScreen({
    required this.user,
    this.initialNoteId,
    this.openNew = false,
  });

  final User user;
  final String? initialNoteId;
  final bool openNew;

  @override
  State<_NotesListScreen> createState() => _NotesListScreenState();
}

class _NotesListScreenState extends State<_NotesListScreen> {
  late FirestoreNotesRepository _repository;

  @override
  void initState() {
    super.initState();
    _repository = FirestoreNotesRepository(user: widget.user);
    unawaited(_initializeAndOpenRequestedNote());
  }

  Future<void> _initializeAndOpenRequestedNote() async {
    await _repository.initialize();
    if (!mounted) return;
    final noteId = widget.initialNoteId;
    if (noteId != null) {
      final note = await _repository.getNote(noteId);
      if (mounted && note != null) await _openEditor(note);
      return;
    }
    if (widget.openNew && mounted) await _openEditor();
  }

  @override
  void didUpdateWidget(covariant _NotesListScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.user.uid != widget.user.uid) {
      unawaited(_repository.dispose());
      _repository = FirestoreNotesRepository(user: widget.user);
      unawaited(_initializeAndOpenRequestedNote());
    }
  }

  @override
  void dispose() {
    unawaited(_repository.dispose());
    super.dispose();
  }

  Future<void> _openEditor([OrbitNote? note]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => NoteEditorScreen(repository: _repository, note: note),
      ),
    );
  }

  Future<void> _deleteNote(OrbitNote note) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete note?'),
        content: Text('“${note.title}” will be removed from your notes.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirm != true) return;
    await _repository.deleteNote(note.id);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Deleted here · cloud removal will sync')),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Scribble')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _openEditor,
      icon: const Icon(Icons.add_rounded),
      label: const Text('New note'),
      backgroundColor: AppTheme.teal,
      foregroundColor: const Color(0xFF111219),
    ),
    body: SafeArea(
      child: Column(
        children: [
          Text(
            'The brain dump.',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.w800,
              color: AppTheme.ink,
              letterSpacing: -.7,
            ),
          ),
          Expanded(
            child: StreamBuilder<List<OrbitNote>>(
              stream: _repository.watchNotes(),
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return const Center(
                    child: Text(
                      'Your notes could not be loaded.',
                      style: TextStyle(color: AppTheme.muted),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(
                    child: CircularProgressIndicator(color: AppTheme.teal),
                  );
                }
                final notes = snapshot.data!;
                if (notes.isEmpty) return _emptyNotes();
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(19, 16, 19, 100),
                  itemCount: notes.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 11),
                  itemBuilder: (context, index) {
                    final note = notes[index];
                    final colors = const [
                      Color(0xFF352A4F),
                      Color(0xFF1E393A),
                      Color(0xFF493331),
                    ];
                    return Material(
                      color: colors[index % colors.length],
                      borderRadius: BorderRadius.circular(20),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _openEditor(note),
                        onLongPress: () => _deleteNote(note),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(16, 15, 11, 15),
                          child: Row(
                            children: [
                              const Icon(
                                Icons.notes_rounded,
                                color: Color(0xFFB7A7FF),
                                size: 23,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      note.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      note.syncPending
                                          ? 'Saved on this device · syncing'
                                          : 'Updated ${_relativeDate(note.updatedAt)}',
                                      style: const TextStyle(
                                        color: AppTheme.muted,
                                        fontSize: 11,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Delete note',
                                onPressed: () => _deleteNote(note),
                                icon: const Icon(
                                  Icons.more_horiz_rounded,
                                  color: AppTheme.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );

  Widget _emptyNotes() => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.auto_stories_outlined,
            size: 48,
            color: AppTheme.teal,
          ),
          const SizedBox(height: 14),
          const Text(
            'A page of your own',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          const Text(
            'Write a thought, add a photograph, and keep it close.',
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTheme.muted, height: 1.4),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: _openEditor,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Create a note'),
          ),
        ],
      ),
    ),
  );

  String _relativeDate(DateTime date) {
    final difference = DateTime.now().difference(date);
    if (difference.inMinutes < 1) return 'just now';
    if (difference.inHours < 1) return '${difference.inMinutes}m ago';
    if (difference.inDays < 1) return '${difference.inHours}h ago';
    if (difference.inDays == 1) return 'yesterday';
    return '${date.day}/${date.month}/${date.year}';
  }
}

class NoteEditorScreen extends StatefulWidget {
  const NoteEditorScreen({super.key, required this.repository, this.note});

  final FirestoreNotesRepository repository;
  final OrbitNote? note;

  @override
  State<NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<NoteEditorScreen>
    with WidgetsBindingObserver {
  static const _maxImageBytes = 640 * 1024;
  static const _maxAudioBytes = 560 * 1024;
  static const _audioChannel = MethodChannel('com.orbitvault.app/audio');
  final _picker = ImagePicker();
  final _title = TextEditingController();
  final _scrollController = ScrollController();
  final List<_NoteDraftBlock> _blocks = [];
  late final String _noteId;
  late final DateTime _createdAt;
  Future<void> _localSaveQueue = Future<void>.value();
  int _draftRevision = 0;
  bool _isDirty = false;
  bool _recordingAudio = false;
  Timer? _recordingTimer;
  DateTime? _recordStarted;
  int _recordingSeconds = 0;
  bool _saving = false;
  bool _handlingBack = false;
  bool _allowPop = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _noteId = widget.note?.id ?? createOrbitNoteId();
    _createdAt = widget.note?.createdAt ?? DateTime.now();
    _title.text = widget.note?.title ?? '';
    _title.addListener(_markChanged);
    _blocks.addAll(
      widget.note?.blocks.map(_NoteDraftBlock.fromBlock) ??
          [_NoteDraftBlock.text()],
    );
    for (final block in _blocks) {
      _attachBlock(block);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      unawaited(_saveOnBackground());
    }
  }

  void _attachBlock(_NoteDraftBlock block) {
    block.controller?.addListener(_markChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _recordingTimer?.cancel();
    _title.removeListener(_markChanged);
    _title.dispose();
    _scrollController.dispose();
    for (final block in _blocks) {
      block.controller?.removeListener(_markChanged);
      block.dispose();
    }
    super.dispose();
  }

  void _addText() {
    setState(() {
      final block = _NoteDraftBlock.text();
      _attachBlock(block);
      _blocks.add(block);
    });
    _markChanged();
    _scrollToEnd();
  }

  Future<void> _addImage() async {
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1400,
        maxHeight: 1400,
        imageQuality: 70,
      );
      if (file == null) return;
      final bytes = await file.readAsBytes();
      if (bytes.length > _maxImageBytes) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'That image is too large for a lightweight note. Choose one under 640 KB.',
              ),
            ),
          );
        }
        return;
      }
      if (!mounted) return;
      setState(() {
        _blocks.add(_NoteDraftBlock.image(base64Encode(bytes)));
      });
      _markChanged();
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not add that image: $error')),
        );
      }
    }
  }

  Future<void> _toggleAudioRecording() async {
    if (_recordingAudio) {
      await _finishAudioRecording();
      return;
    }
    try {
      await _audioChannel.invokeMethod<void>('startRecording');
      if (!mounted) return;
      setState(() {
        _recordingAudio = true;
        _recordStarted = DateTime.now();
        _recordingSeconds = 0;
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {
          _recordingSeconds = DateTime.now()
              .difference(_recordStarted!)
              .inSeconds;
        });
        if (_recordingSeconds >= 45) unawaited(_finishAudioRecording());
      });
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.message ?? 'Microphone access is unavailable.'),
          ),
        );
      }
    } on MissingPluginException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Voice notes are available in the Android app.'),
          ),
        );
      }
    }
  }

  Future<void> _finishAudioRecording() async {
    if (!_recordingAudio) return;
    _recordingTimer?.cancel();
    _recordingTimer = null;
    try {
      final bytes = await _audioChannel.invokeMethod<Uint8List>(
        'stopRecording',
      );
      if (mounted) {
        setState(() {
          _recordingAudio = false;
          _recordStarted = null;
        });
      }
      if (!mounted || bytes == null || bytes.isEmpty) return;
      if (bytes.length > _maxAudioBytes) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Voice clip is too large to sync. Keep it under 45 seconds and record in a quiet place.',
            ),
          ),
        );
        return;
      }
      setState(() => _blocks.add(_NoteDraftBlock.audio(base64Encode(bytes))));
      _markChanged();
      _scrollToEnd();
    } catch (error) {
      if (mounted) {
        setState(() {
          _recordingAudio = false;
          _recordStarted = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save this audio clip: $error')),
        );
      }
    }
  }

  Future<void> _saveOnBackground() async {
    if (_recordingAudio) await _finishAudioRecording();
    await _flushLocalDraft();
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _reorder(int oldIndex, int newIndex) {
    setState(() {
      final block = _blocks.removeAt(oldIndex);
      _blocks.insert(newIndex, block);
    });
    _markChanged();
  }

  void _markChanged() {
    _isDirty = true;
    _draftRevision++;
  }

  Future<void> _queueLocalCommit() {
    if (!_isDirty) return _localSaveQueue;
    _localSaveQueue = _localSaveQueue
        .catchError((Object _) {})
        .then((_) => _persistDraft());
    return _localSaveQueue;
  }

  Future<void> _persistDraft() async {
    if (!_isDirty) return;
    final revision = _draftRevision;
    await widget.repository.saveNote(
      noteId: _noteId,
      title: _title.text,
      createdAt: _createdAt,
      blocks: [
        for (var index = 0; index < _blocks.length; index++)
          OrbitNoteBlock(
            id: _blocks[index].id,
            kind: _blocks[index].kind,
            content: _blocks[index].kind == 'text'
                ? _blocks[index].controller!.text
                : _blocks[index].imageData!,
            position: index,
          ),
      ],
    );
    if (revision == _draftRevision) _isDirty = false;
  }

  Future<void> _flushLocalDraft() async {
    while (_isDirty) {
      await _queueLocalCommit();
    }
  }

  Future<void> _closeAfterSaving() async {
    if (_handlingBack) return;
    _handlingBack = true;
    try {
      final hadChanges = _isDirty;
      await _flushLocalDraft();
      if (!mounted) return;
      if (!_allowPop) {
        _popAfterLocalSave(
          hadChanges
              ? 'Draft saved on this device · cloud sync continues'
              : 'No changes to save',
        );
      }
    } catch (error) {
      _handlingBack = false;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Draft is still open; local save failed: $error'),
          ),
        );
      }
    }
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      if (!_isDirty) {
        if (mounted) _popAfterLocalSave('No changes to save');
        return;
      }
      await _flushLocalDraft();
      unawaited(widget.repository.syncPending());
      if (!mounted) return;
      _popAfterLocalSave(
        'Saved on this device · cloud sync runs in background',
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not save this note: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _popAfterLocalSave(String message) {
    setState(() => _allowPop = true);
    final messenger = ScaffoldMessenger.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Navigator.of(context).pop();
      messenger.showSnackBar(SnackBar(content: Text(message)));
    });
  }

  @override
  Widget build(BuildContext context) => PopScope<void>(
    canPop: _allowPop,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) unawaited(_closeAfterSaving());
    },
    child: Scaffold(
      appBar: AppBar(
        title: Text(widget.note == null ? 'New note' : 'Edit note'),
        actions: [
          TextButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.check_rounded),
            label: const Text('Save'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(19, 8, 19, 12),
              child: TextField(
                controller: _title,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(
                  fontSize: 23,
                  fontWeight: FontWeight.w800,
                ),
                decoration: const InputDecoration(
                  hintText: 'Untitled note',
                  border: InputBorder.none,
                  filled: false,
                ),
              ),
            ),
            Expanded(
              child: ReorderableListView.builder(
                scrollController: _scrollController,
                padding: const EdgeInsets.fromLTRB(17, 0, 17, 14),
                itemCount: _blocks.length,
                onReorderItem: _reorder,
                buildDefaultDragHandles: false,
                itemBuilder: (context, index) {
                  final block = _blocks[index];
                  return _NoteBlockCard(
                    key: ValueKey(block.localKey),
                    block: block,
                    index: index,
                    onDelete: () {
                      setState(() {
                        final removed = _blocks.removeAt(index);
                        removed.controller?.removeListener(_markChanged);
                        removed.dispose();
                      });
                      _markChanged();
                    },
                  );
                },
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Color(0xFF292B3B))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _saving ? null : _addText,
                      icon: const Icon(Icons.text_fields_rounded),
                      label: const Text('Add text'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _saving ? null : _addImage,
                      icon: const Icon(Icons.add_photo_alternate_outlined),
                      label: const Text('Add image'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    tooltip: _recordingAudio
                        ? 'Stop recording'
                        : 'Add voice note',
                    onPressed: _saving ? null : _toggleAudioRecording,
                    style: IconButton.styleFrom(
                      foregroundColor: _recordingAudio
                          ? Colors.white
                          : AppTheme.teal,
                      backgroundColor: _recordingAudio
                          ? const Color(0xFFB63B37)
                          : null,
                    ),
                    icon: Icon(
                      _recordingAudio
                          ? Icons.stop_rounded
                          : Icons.mic_none_rounded,
                    ),
                  ),
                ],
              ),
            ),
            if (_recordingAudio)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'Recording voice note · ${_recordingSeconds}s / 45s',
                  style: const TextStyle(
                    color: Color(0xFFFF9C7A),
                    fontSize: 11,
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

class _NoteDraftBlock {
  _NoteDraftBlock.text({String? id, String text = ''})
    : kind = 'text',
      id = id ?? createOrbitNoteId(),
      imageData = null,
      controller = TextEditingController(text: text),
      localKey = UniqueKey().toString();

  _NoteDraftBlock.image(this.imageData, {String? id})
    : kind = 'image',
      id = id ?? createOrbitNoteId(),
      controller = null,
      localKey = UniqueKey().toString();

  _NoteDraftBlock.audio(this.imageData, {String? id})
    : kind = 'audio',
      id = id ?? createOrbitNoteId(),
      controller = null,
      localKey = UniqueKey().toString();

  factory _NoteDraftBlock.fromBlock(OrbitNoteBlock block) =>
      block.kind == 'image'
      ? _NoteDraftBlock.image(block.content, id: block.id)
      : block.kind == 'audio'
      ? _NoteDraftBlock.audio(block.content, id: block.id)
      : _NoteDraftBlock.text(id: block.id, text: block.content);

  final String id;
  final String kind;
  final String? imageData;
  final TextEditingController? controller;
  final String localKey;

  void dispose() => controller?.dispose();
}

class _NoteBlockCard extends StatelessWidget {
  const _NoteBlockCard({
    super.key,
    required this.block,
    required this.index,
    required this.onDelete,
  });

  final _NoteDraftBlock block;
  final int index;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 11),
    decoration: BoxDecoration(
      color: const Color(0xFF191B21),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFF292B35)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(13, 6, 8, 0),
          child: Row(
            children: [
              Icon(
                block.kind == 'image'
                    ? Icons.image_outlined
                    : block.kind == 'audio'
                    ? Icons.graphic_eq_rounded
                    : Icons.notes_rounded,
                size: 16,
                color: AppTheme.muted,
              ),
              const SizedBox(width: 7),
              Text(
                block.kind == 'image'
                    ? 'IMAGE'
                    : block.kind == 'audio'
                    ? 'AUDIO'
                    : 'TEXT',
                style: const TextStyle(
                  color: AppTheme.muted,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                  letterSpacing: .9,
                ),
              ),
              const Spacer(),
              ReorderableDragStartListener(
                index: index,
                child: const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(
                    Icons.drag_handle_rounded,
                    size: 18,
                    color: AppTheme.muted,
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'Remove block',
                onPressed: onDelete,
                icon: const Icon(Icons.close_rounded, size: 17),
              ),
            ],
          ),
        ),
        if (block.kind == 'text')
          Padding(
            padding: const EdgeInsets.fromLTRB(13, 2, 13, 11),
            child: TextField(
              controller: block.controller,
              minLines: 2,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Write something…',
                border: InputBorder.none,
                filled: false,
                isDense: true,
              ),
            ),
          )
        else if (block.kind == 'image')
          _imagePreview(),
        if (block.kind == 'audio')
          _AudioLogPreview(base64Data: block.imageData!),
      ],
    ),
  );

  Widget _imagePreview() {
    try {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            base64Decode(block.imageData!),
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox(
              height: 120,
              child: Center(child: Icon(Icons.broken_image_outlined)),
            ),
          ),
        ),
      );
    } catch (_) {
      return const Padding(
        padding: EdgeInsets.all(14),
        child: Icon(Icons.broken_image_outlined),
      );
    }
  }
}

class _AudioLogPreview extends StatefulWidget {
  const _AudioLogPreview({required this.base64Data});

  final String base64Data;

  @override
  State<_AudioLogPreview> createState() => _AudioLogPreviewState();
}

class _AudioLogPreviewState extends State<_AudioLogPreview> {
  static const _channel = MethodChannel('com.orbitvault.app/audio');
  bool _playing = false;

  Future<void> _togglePlayback() async {
    try {
      if (_playing) {
        await _channel.invokeMethod<void>('stopPlayback');
      } else {
        await _channel.invokeMethod<void>(
          'playAudio',
          base64Decode(widget.base64Data),
        );
      }
      if (mounted) setState(() => _playing = !_playing);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not play this voice note: $error')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    child: Row(
      children: [
        IconButton.filledTonal(
          onPressed: _togglePlayback,
          icon: Icon(_playing ? Icons.stop_rounded : Icons.play_arrow_rounded),
        ),
        const SizedBox(width: 8),
        const Expanded(
          child: Text('Voice note', style: TextStyle(color: AppTheme.ink)),
        ),
        const Icon(Icons.graphic_eq_rounded, color: AppTheme.teal),
      ],
    ),
  );
}
