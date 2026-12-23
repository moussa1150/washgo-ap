import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lang.dart';
import 'wa_helper.dart';

class OwnerOffersTab extends StatefulWidget {
  final String lang, washId;
  const OwnerOffersTab({super.key, required this.lang, required this.washId});
  @override
  State<OwnerOffersTab> createState() => _OwnerOffersTabState();
}

class _OwnerOffersTabState extends State<OwnerOffersTab> {
  final db = Supabase.instance.client;
  final titleCtrl = TextEditingController(), bodyCtrl = TextEditingController();
  bool sending = false;
  List<Map<String, dynamic>> customers = [];
  String tr(String k) => L.t(widget.lang, k);

  @override
  void initState() {
    super.initState();
    db
        .from('orders')
        .select('users!orders_customer_id_fkey(id, full_name, phone)')
        .eq('car_wash_id', widget.washId)
        .then((res) {
          final map = <String, Map<String, dynamic>>{};
          for (final r in (res as List)) {
            final u = r['users'];
            if (u != null && u['id'] != null) {
              map[u['id'].toString()] = Map<String, dynamic>.from(u);
            }
          }
          if (mounted) setState(() => customers = map.values.toList());
        });
  }

  Future<void> _sendOffer() async {
    if (titleCtrl.text.trim().isEmpty || bodyCtrl.text.trim().isEmpty) return;
    setState(() => sending = true);
    try {
      await db.from('wash_offers').insert({
        'car_wash_id': widget.washId,
        'title': titleCtrl.text.trim(),
        'body': bodyCtrl.text.trim(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr('booked')), backgroundColor: Colors.green),
        );
        titleCtrl.clear();
        bodyCtrl.clear();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => sending = false);
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        TextField(
          controller: titleCtrl,
          decoration: InputDecoration(
            labelText: tr('off_title'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: bodyCtrl,
          maxLines: 3,
          decoration: InputDecoration(
            labelText: tr('off_body'),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          icon: const Icon(Icons.campaign),
          onPressed: sending ? null : _sendOffer,
          label: Text(tr('send_off')),
        ),
        const Divider(height: 24),
        ...customers.map(
          (u) => Card(
            child: ListTile(
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFE6F4FA),
                child: Icon(Icons.person, color: Color(0xFF0F2C59)),
              ),
              title: Text(
                u['full_name'] ?? '',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(u['phone'] ?? ''),
              trailing: IconButton(
                icon: const Icon(Icons.send, color: Colors.green),
                onPressed: () {
                  final ph = (u['phone'] ?? '').toString().replaceAll(
                    RegExp(r'[^0-9]'),
                    '',
                  );
                  if (ph.isNotEmpty) {
                    launchUrl(
                      WaHelper.whatsappUri(phone: ph),
                      mode: LaunchMode.externalApplication,
                    );
                  }
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}
