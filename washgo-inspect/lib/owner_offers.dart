import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
  bool sending = false, loadingCustomers = true;
  String? customerLoadError;
  List<Map<String, dynamic>> customers = [];
  String tr(String k) => L.t(widget.lang, k);

  String _txt(String ar, String tr, String fr, String en) {
    if (widget.lang == 'ar') return ar;
    if (widget.lang == 'tr') return tr;
    if (widget.lang == 'fr') return fr;
    return en;
  }

  @override
  void initState() {
    super.initState();
    _loadCustomers();
  }

  @override
  void dispose() {
    titleCtrl.dispose();
    bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadCustomers() async {
    setState(() {
      loadingCustomers = true;
      customerLoadError = null;
    });
    try {
      final rows = await db
          .from('orders')
          .select('users!orders_customer_id_fkey(id, full_name, phone)')
          .eq('car_wash_id', widget.washId);
      final map = <String, Map<String, dynamic>>{};
      for (final row in rows) {
        final user = row['users'];
        if (user is Map && user['id'] != null) {
          map[user['id'].toString()] = Map<String, dynamic>.from(user);
        }
      }
      if (!mounted) return;
      setState(() {
        customers = map.values.toList();
        loadingCustomers = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        customerLoadError = error.toString();
        loadingCustomers = false;
      });
    }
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
          SnackBar(
            content: Text(
              _txt(
                'تم حفظ العرض؛ شاركه يدوياً عبر واتساب مع العملاء.',
                'Teklif kaydedildi; müşterilerle WhatsApp üzerinden paylaşın.',
                'Offre enregistrée ; partagez-la manuellement sur WhatsApp.',
                'Offer saved; share it with customers manually via WhatsApp.',
              ),
            ),
            backgroundColor: Colors.green,
          ),
        );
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
          label: Text(
            _txt(
              'حفظ العرض',
              'Teklifi Kaydet',
              'Enregistrer l’offre',
              'Save Offer',
            ),
          ),
        ),
        const Divider(height: 24),
        if (loadingCustomers)
          const Center(child: CircularProgressIndicator())
        else if (customerLoadError != null)
          ListTile(
            title: Text('Could not load customers: $customerLoadError'),
            trailing: IconButton(
              tooltip: 'Retry',
              onPressed: _loadCustomers,
              icon: const Icon(Icons.refresh),
            ),
          )
        else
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
                  onPressed: () async {
                    final ph = (u['phone'] ?? '').toString().replaceAll(
                      RegExp(r'[^0-9]'),
                      '',
                    );
                    if (ph.isNotEmpty) {
                      try {
                        final message =
                            '${titleCtrl.text.trim()}\n\n${bodyCtrl.text.trim()}';
                        if (titleCtrl.text.trim().isEmpty ||
                            bodyCtrl.text.trim().isEmpty) {
                          return;
                        }
                        await WaHelper.sendRawWhatsApp(
                          phone: ph,
                          text: message,
                          context: context,
                        );
                      } catch (error) {
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('$error'),
                            backgroundColor: Colors.red,
                          ),
                        );
                      }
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
