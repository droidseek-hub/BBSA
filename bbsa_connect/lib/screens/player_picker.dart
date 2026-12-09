import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/l10n.dart';
import '../data/models.dart';
import '../data/repository.dart';

class PlayerPicker extends StatefulWidget {
  const PlayerPicker({super.key, required this.repo});
  final Repository repo;

  @override
  State<PlayerPicker> createState() => _PlayerPickerState();
}

class _PlayerPickerState extends State<PlayerPicker> {
  Timer? _debounce;
  int _request = 0;
  bool _loading = false;
  bool _searched = false;
  String? _error;
  List<PlayerSearchResult> _players = [];

  void _changed(String value) {
    final query = value.trim();
    final request = ++_request;
    _debounce?.cancel();
    setState(() {
      _players = [];
      _error = null;
      _searched = false;
      _loading = query.runes.length >= 2;
    });
    if (_loading) {
      _debounce = Timer(
        const Duration(milliseconds: 300),
        () => _search(query, request),
      );
    }
  }

  Future<void> _search(String query, int request) async {
    try {
      final players = await widget.repo.searchMembers(query);
      if (!mounted || request != _request) return;
      setState(() => _players = players);
    } on AppException catch (e) {
      if (mounted && request == _request) setState(() => _error = e.code == 'not_authorized' ? 'admin_only' : e.code);
    } finally {
      if (mounted && request == _request) {
        setState(() {
          _searched = true;
          _loading = false;
        });
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('search_players')),
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    titlePadding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    content: SizedBox(
      width: 360,
      height: 300,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            autofocus: true,
            decoration: InputDecoration(labelText: context.t('player_query')),
            onChanged: _changed,
          ),
          if (_loading) const LinearProgressIndicator(),
          if (_error case final error?) Text(context.t(error)),
          if (_searched && _error == null && _players.isEmpty)
            Text(context.t('players_empty')),
          if (_players.isNotEmpty)
            Flexible(
              child: ListView.builder(
                itemCount: _players.length,
                itemBuilder: (context, index) {
                  final player = _players[index];
                  return ListTile(
                    title: Text(player.fullName),
                    subtitle: Text(player.memberNo),
                    onTap: () => Navigator.pop(context, player),
                  );
                },
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('cancel')),
      ),
    ],
  );
}
