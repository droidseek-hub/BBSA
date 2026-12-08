import 'package:material_ui/material_ui.dart';

import '../core/format.dart';
import '../core/l10n.dart';

enum TournamentDatePreset { all, month, year, custom }

class TournamentDates {
  const TournamentDates([this.preset = TournamentDatePreset.all, this.range]);

  final TournamentDatePreset preset;
  final DateTimeRange? range;
}

class TournamentDateFilter extends StatelessWidget {
  const TournamentDateFilter({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final TournamentDates value;
  final ValueChanged<TournamentDates> onChanged;

  Future<void> _pick(BuildContext context, TournamentDatePreset preset) async {
    final now = DateTime.now();
    final range = switch (preset) {
      TournamentDatePreset.all => null,
      TournamentDatePreset.month => DateTimeRange(
        start: DateTime(now.year, now.month),
        end: DateTime(now.year, now.month + 1, 0),
      ),
      TournamentDatePreset.year => DateTimeRange(
        start: DateTime(now.year),
        end: DateTime(now.year, 12, 31),
      ),
      TournamentDatePreset.custom => await showDateRangePicker(
        context: context,
        initialDateRange: value.range,
        firstDate: DateTime(1900),
        lastDate: DateTime(now.year + 100, 12, 31),
      ),
    };
    if (!context.mounted ||
        (preset == TournamentDatePreset.custom && range == null)) {
      return;
    }
    onChanged(TournamentDates(preset, range));
  }

  @override
  Widget build(BuildContext context) {
    final range = value.range;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            spacing: 6,
            children: [
              for (final preset in TournamentDatePreset.values)
                ChoiceChip(
                  label: Text(context.t('dates_${preset.name}')),
                  selected: value.preset == preset,
                  onSelected: (_) => _pick(context, preset),
                ),
            ],
          ),
        ),
        if (range != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                Expanded(
                  child: Text(fmtRange(context.lang, range.start, range.end)),
                ),
                IconButton(
                  tooltip: context.t('dates_clear'),
                  icon: const Icon(Icons.clear),
                  onPressed: () => onChanged(const TournamentDates()),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
