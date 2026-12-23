import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lang.dart';

class OwnerComplaintsTab extends StatefulWidget {
  final String lang, washId;
  const OwnerComplaintsTab({
    super.key,
    required this.lang,
    required this.washId,
  });
  @override
  State<OwnerComplaintsTab> createState() => _OwnerComplaintsTabState();
}

class _OwnerComplaintsTabState extends State<OwnerComplaintsTab> {
  final db = Supabase.instance.client;
  String tr(String k) => L.t(widget.lang, k);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder(
      future: db
          .from('complaints')
          .select('*, users(full_name, phone)')
          .eq('car_wash_id', widget.washId)
          .order('created_at', ascending: false),
      builder: (c, s) {
        if (s.hasError) {
          return Center(child: Text('Could not load complaints: ${s.error}'));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final list = s.data as List;
        if (list.isEmpty) {
          return Center(
            child: Text(
              tr('no_orders'),
              style: const TextStyle(color: Colors.blueGrey),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: list.length,
          itemBuilder: (ctx, i) {
            final item = list[i], u = item['users'] ?? {};
            final cType = (item['complaint_type'] ?? '').toString();
            final desc = (item['description'] ?? item['message'] ?? '')
                .toString();
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: ListTile(
                leading: const CircleAvatar(
                  backgroundColor: Color(0xFFFFEBEE),
                  child: Icon(Icons.report_problem, color: Colors.red),
                ),
                title: Text(
                  cType.isNotEmpty ? '$cType: $desc' : desc,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '👤 ${u['full_name'] ?? ''}  |  📞 ${u['phone'] ?? ''}',
                ),
              ),
            );
          },
        );
      },
    );
  }
}
