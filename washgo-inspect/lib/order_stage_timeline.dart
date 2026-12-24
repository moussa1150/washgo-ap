import 'package:material_ui/material_ui.dart';

String? formatOrderTime(dynamic value) {
  if (value == null) return null;
  final time = DateTime.tryParse(value.toString())?.toLocal();
  if (time == null) return null;
  return '${time.hour.toString().padLeft(2, '0')}:'
      '${time.minute.toString().padLeft(2, '0')}';
}

class OrderStageTimeline extends StatelessWidget {
  final Map<String, dynamic> order;
  final String lang;

  const OrderStageTimeline({
    super.key,
    required this.order,
    required this.lang,
  });

  String _label(String stage) {
    final labels = {
      'ar': {
        'waiting': 'انتظار',
        'washing': 'بدء الغسيل',
        'ready': 'جاهز',
        'completed': 'التسليم',
      },
      'tr': {
        'waiting': 'Bekliyor',
        'washing': 'Yıkama başladı',
        'ready': 'Hazır',
        'completed': 'Teslim edildi',
      },
      'fr': {
        'waiting': 'Attente',
        'washing': 'Lavage commencé',
        'ready': 'Prêt',
        'completed': 'Remis',
      },
      'en': {
        'waiting': 'Waiting',
        'washing': 'Washing started',
        'ready': 'Ready',
        'completed': 'Handed over',
      },
    };
    return labels[lang]?[stage] ?? labels['en']![stage]!;
  }

  @override
  Widget build(BuildContext context) {
    final status = (order['status'] ?? '').toString();
    final stages = <(String, String?)>[
      ('waiting', formatOrderTime(order['waiting_at'] ?? order['created_at'])),
      if (['washing', 'ready', 'completed'].contains(status))
        (
          'washing',
          formatOrderTime(
            order['started_at'] ??
                order['washing_started_at'] ??
                order['washing_at'],
          ),
        ),
      if (['ready', 'completed'].contains(status))
        ('ready', formatOrderTime(order['ready_at'])),
      if (status == 'completed')
        ('completed', formatOrderTime(order['completed_at'])),
    ];

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        children: stages.map((stage) {
          return Text(
            '${_label(stage.$1)} ${stage.$2 ?? '—'}',
            style: const TextStyle(
              color: Color(0xFF526579),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          );
        }).toList(),
      ),
    );
  }
}
