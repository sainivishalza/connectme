import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/realtime/live_refresh.dart';
import '../../../core/theme/spacing.dart';
import '../games_repository.dart';

/// A strip above a chat's messages while truth or dare is on, so the person who
/// did not start it knows and can join. Nothing shows when there is no game.
class GameJoinLine extends ConsumerStatefulWidget {
  const GameJoinLine({super.key, required this.matchId, this.pollInterval = const Duration(seconds: 15)});
  final String matchId;

  /// How often to ask while the relay is not telling us about changes.
  final Duration pollInterval;

  @override
  ConsumerState<GameJoinLine> createState() => _GameJoinLineState();
}

class _GameJoinLineState extends ConsumerState<GameJoinLine> {
  late final GamesRepository _repo;
  LiveRefresh? _live;
  TdState? _state;

  @override
  void initState() {
    super.initState();
    _repo = ref.read(gamesRepositoryProvider);
    _live = LiveRefresh.of(ref, kind: 'game', id: widget.matchId, interval: widget.pollInterval, onTick: _load).start();
    unawaited(_load());
  }

  /// A failed look keeps what was there: games may be switched off, or the
  /// network gone, and neither is worth an error in the middle of a chat.
  Future<void> _load() async {
    try {
      final s = await _repo.tdState(widget.matchId);
      if (mounted) setState(() => _state = s);
    } catch (_) {}
  }

  @override
  void dispose() {
    _live?.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    await context.push('/td/${widget.matchId}');
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = _state;
    if (s == null || !s.active) return const SizedBox.shrink();
    final t = Theme.of(context);
    return Material(
      key: const Key('game_join_line'),
      color: t.colorScheme.surfaceContainerLow,
      shape: Border(bottom: BorderSide(color: t.colorScheme.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Space.x4, Space.x1, Space.x2, Space.x1),
        child: Row(children: [
          Icon(Icons.theater_comedy_outlined, size: 18, color: t.colorScheme.onSurfaceVariant),
          const SizedBox(width: Space.x3),
          Expanded(child: Text(s.yourTurn ? 'Truth or dare: your turn' : 'Truth or dare is on')),
          TextButton(key: const Key('game_join'), onPressed: _join, child: const Text('Join')),
        ]),
      ),
    );
  }
}
