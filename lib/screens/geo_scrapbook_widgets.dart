import 'dart:io';

import 'package:flutter/material.dart';

import '../core/utils/geo_formatters.dart';
import '../services/drive_media_service.dart';
import '../theme/app_theme.dart';

class GeoThumb extends StatelessWidget {
  const GeoThumb({
    super.key,
    this.url = '',
    this.driveFileId = '',
    this.localPath = '',
    this.fileName = 'memory.jpg',
    this.fit = BoxFit.cover,
    this.iconSize = 28,
    this.showVideoIcon = false,
  });

  final String url;
  final String driveFileId;
  final String localPath;
  final String fileName;
  final BoxFit fit;
  final double iconSize;
  final bool showVideoIcon;

  @override
  Widget build(BuildContext context) {
    final fallback = _ThumbFallback(
      icon: showVideoIcon ? Icons.movie_outlined : Icons.photo_rounded,
    );
    final image = localPath.isNotEmpty
        ? Image.file(
            File(localPath),
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            cacheWidth: 720,
            errorBuilder: (_, _, _) =>
                const _ThumbFallback(icon: Icons.broken_image_rounded),
          )
        : driveFileId.isNotEmpty
        ? FutureBuilder<String>(
            future: DriveMediaService.localPath(
              fileId: driveFileId,
              fileName: fileName,
            ),
            builder: (context, snapshot) {
              final path = snapshot.data;
              if (path == null || path.isEmpty) {
                if (snapshot.hasError) {
                  return const _ThumbFallback(icon: Icons.broken_image_rounded);
                }
                return const Center(
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                );
              }
              return Image.file(
                File(path),
                fit: fit,
                width: double.infinity,
                height: double.infinity,
                cacheWidth: 720,
                errorBuilder: (_, _, _) =>
                    const _ThumbFallback(icon: Icons.broken_image_rounded),
              );
            },
          )
        : url.isEmpty
        ? fallback
        : Image.network(
            url,
            fit: fit,
            width: double.infinity,
            height: double.infinity,
            cacheWidth: 720,
            loadingBuilder: (context, child, progress) {
              if (progress == null) return child;
              return const Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            },
            errorBuilder: (_, _, _) =>
                const _ThumbFallback(icon: Icons.broken_image_rounded),
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        image,
        if (showVideoIcon)
          Align(
            alignment: Alignment.bottomRight,
            child: Container(
              margin: const EdgeInsets.all(6),
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: .62),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.play_arrow_rounded,
                size: iconSize * .58,
                color: Colors.white,
              ),
            ),
          ),
      ],
    );
  }
}

class _ThumbFallback extends StatelessWidget {
  const _ThumbFallback({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: AppTheme.surfaceRaised,
    child: Center(child: Icon(icon, color: AppTheme.muted, size: 26)),
  );
}

class GeoEmptyState extends StatelessWidget {
  const GeoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(30),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 76,
            height: 76,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: AppTheme.surfaceRaised,
              border: Border.all(color: AppTheme.line),
            ),
            child: Icon(icon, size: 34, color: AppTheme.muted),
          ),
          const SizedBox(height: 18),
          Text(
            title,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.ink,
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 18), action!],
        ],
      ),
    ),
  );
}

class GeoErrorState extends StatelessWidget {
  const GeoErrorState({super.key, required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => GeoEmptyState(
    icon: Icons.cloud_off_rounded,
    title: 'The scrapbook could not open',
    message: geoFriendlyError(error),
    action: FilledButton.icon(
      onPressed: onRetry,
      icon: const Icon(Icons.refresh_rounded, size: 18),
      label: const Text('TRY AGAIN'),
    ),
  );
}

class GeoSectionTitle extends StatelessWidget {
  const GeoSectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              color: AppTheme.muted,
              fontSize: 9,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.6,
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
