import 'dart:io';

import 'package:flutter/material.dart';

import '../platform/host_actions.dart';
import '../platform/known_folders.dart';
import '../platform/user_dirs.dart';
import '../theme.dart';
import 'stamp.dart';

class FolderTarget {
  const FolderTarget(this.label, this.path, this.detail);
  final String label;
  final String path;
  final String detail;
}

List<FolderTarget> folderTargets() {
  final targets = <FolderTarget>[];
  final envHome =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  final home = Platform.isWindows
      ? (knownFolderPath(UserFolder.home) ?? envHome)
      : envHome;

  void add(String label, String path, String detail) {
    if (path.isEmpty || !Directory(path).existsSync()) return;
    targets.add(FolderTarget(label, path, detail));
  }

  if (home != null && home.isNotEmpty) {
    final separator = Platform.pathSeparator;
    final dirs = Platform.isLinux
        ? loadUserDirs(home)
        : const <String, String>{};
    String place(UserFolder folder, String xdgKey, String leaf) {
      if (Platform.isLinux) {
        final value = dirs[xdgKey];
        if (value != null && value.isNotEmpty) return value;
      }
      if (Platform.isWindows) {
        final value = knownFolderPath(folder);
        if (value != null && value.isNotEmpty) return value;
      }
      return '$home$separator$leaf';
    }

    add('Home', home, 'Everything under your account');
    add(
      'Desktop',
      place(UserFolder.desktop, 'XDG_DESKTOP_DIR', 'Desktop'),
      'Files on the desktop',
    );
    add(
      'Documents',
      place(UserFolder.documents, 'XDG_DOCUMENTS_DIR', 'Documents'),
      'Documents',
    );
    add(
      'Downloads',
      place(UserFolder.downloads, 'XDG_DOWNLOAD_DIR', 'Downloads'),
      'Downloaded files',
    );
    add(
      'Pictures',
      place(UserFolder.pictures, 'XDG_PICTURES_DIR', 'Pictures'),
      'Photos',
    );
    if (Platform.isWindows || Platform.isLinux) {
      add(
        'Videos',
        place(UserFolder.videos, 'XDG_VIDEOS_DIR', 'Videos'),
        'Video',
      );
    } else {
      add(
        'Movies',
        place(UserFolder.videos, 'XDG_VIDEOS_DIR', 'Movies'),
        'Video',
      );
    }
    add('Music', place(UserFolder.music, 'XDG_MUSIC_DIR', 'Music'), 'Audio');
  }

  if (Platform.isMacOS) {
    add('Applications', '/Applications', 'Installed apps');
    add('Startup disk', '/', 'Every readable file. This can take a while');
  } else if (Platform.isWindows) {
    final drive = home != null && home.length >= 2
        ? home.substring(0, 2)
        : 'C:';
    add('This disk', '$drive\\', 'Every readable file. This can take a while');
  } else {
    add('This disk', '/', 'Every readable file. This can take a while');
  }
  return targets;
}

Color _stampFor(String label) {
  switch (label) {
    case 'Home':
    case 'Applications':
      return UnfoColors.red;
    case 'Desktop':
    case 'Pictures':
      return UnfoColors.sage;
    case 'Documents':
      return UnfoColors.ochre;
    case 'Downloads':
    case 'Movies':
    case 'Videos':
      return UnfoColors.coastal;
    case 'Music':
      return UnfoColors.ocean;
    default:
      return const Color(0xFF405777);
  }
}

class WelcomeView extends StatelessWidget {
  const WelcomeView({
    super.key,
    required this.onScan,
    required this.onChoose,
    this.error,
  });

  final ValueChanged<String> onScan;
  final VoidCallback onChoose;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final targets = folderTargets();
    return ColoredBox(
      color: UnfoColors.paper,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final header = constraints.maxHeight < 720 ? 156.0 : 210.0;
          return SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: constraints.maxWidth),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      SizedBox(
                        height: header,
                        width: double.infinity,
                        child: const StampSheet(),
                      ),
                      const Positioned(
                        left: 0,
                        right: 0,
                        bottom: -44,
                        child: Center(child: _HeroMark()),
                      ),
                    ],
                  ),
                  const SizedBox(height: 60),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(28, 0, 28, 36),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 880),
                        child: Column(
                          children: [
                            const Text(
                              'Unfo',
                              style: TextStyle(
                                fontFamily: 'Fraunces',
                                color: UnfoColors.ink,
                                fontSize: 52,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -1.4,
                                height: 0.95,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 560),
                              child: Text(
                                'Click a folder to open it. Names stay on the blocks, hover tells you what you are pointing at, and ${revealLabel()} opens the item where it lives.',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: UnfoColors.muted,
                                  fontSize: 15,
                                  height: 1.45,
                                ),
                              ),
                            ),
                            if (error != null) ...[
                              const SizedBox(height: 16),
                              Text(
                                error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: UnfoColors.danger,
                                ),
                              ),
                            ],
                            const SizedBox(height: 28),
                            Wrap(
                              alignment: WrapAlignment.center,
                              spacing: 14,
                              runSpacing: 14,
                              children: [
                                for (final target in targets)
                                  _TargetCard(
                                    target: target,
                                    onTap: () => onScan(target.path),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 26),
                            FilledButton.icon(
                              onPressed: onChoose,
                              icon: const Icon(Icons.folder_open, size: 18),
                              label: const Text('Choose a folder'),
                            ),
                            const SizedBox(height: 22),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 640),
                              child: const Text(
                                'Sizes are the space files use on disk, and a hard link is counted once. Symbolic links are not followed. On a Mac, Desktop, Documents, and Downloads ask for access the first time, and protected folders such as Mail stay hidden until you grant Full Disk Access. Local snapshots are not files, so Storage settings can show more than this map. Moving something to the Trash can be undone from the Trash.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: UnfoColors.faint,
                                  fontSize: 12,
                                  height: 1.5,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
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
}

class _HeroMark extends StatelessWidget {
  const _HeroMark();

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        boxShadow: [
          BoxShadow(
            color: UnfoColors.ink.withValues(alpha: 0.05),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
          BoxShadow(
            color: UnfoColors.ink.withValues(alpha: 0.10),
            blurRadius: 22,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: const UnfoMark(size: 88),
    );
  }
}

const _cardHeight = 136.0;

class _TargetCard extends StatefulWidget {
  const _TargetCard({required this.target, required this.onTap});

  final FolderTarget target;
  final VoidCallback onTap;

  @override
  State<_TargetCard> createState() => _TargetCardState();
}

class _TargetCardState extends State<_TargetCard> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final color = _stampFor(widget.target.label);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        width: 236,
        height: _cardHeight,
        decoration: BoxDecoration(
          boxShadow: [
            BoxShadow(
              color: UnfoColors.ink.withValues(alpha: _hover ? 0.16 : 0.08),
              offset: Offset(_hover ? 5 : 3, _hover ? 5 : 3),
              blurRadius: 0,
            ),
          ],
        ),
        child: StampShell(
          color: color,
          emphasized: _hover,
          onTap: widget.onTap,
          child: SizedBox(
            width: double.infinity,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.target.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Fraunces',
                    color: stampInk(color),
                    fontSize: 20,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                    height: 1.1,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  widget.target.detail,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: UnfoColors.muted,
                    fontSize: 12,
                    height: 1.35,
                  ),
                ),
                const Spacer(),
                Text(
                  widget.target.path,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: UnfoColors.faint, fontSize: 11),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
