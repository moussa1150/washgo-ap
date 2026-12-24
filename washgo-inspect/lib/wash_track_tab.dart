import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lang.dart';
import 'order_stage_timeline.dart';
import 'storage_helper.dart';

class WashTrackTab extends StatefulWidget {
  final String lang, washId, savedPhone, savedPlate;
  final String washName;
  const WashTrackTab({
    super.key,
    required this.lang,
    required this.washId,
    this.washName = '',
    this.savedPhone = '',
    this.savedPlate = '',
  });
  @override
  State<WashTrackTab> createState() => _WashTrackTabState();
}

class _WashTrackTabState extends State<WashTrackTab> {
  final db = Supabase.instance.client;
  final searchCtrl = TextEditingController();
  String tr(String k) => L.t(widget.lang, k);

  Widget _photo(Object? storedValue) => FutureBuilder<String?>(
    future: WashgoStorage.signedUrl(db, storedValue),
    builder: (context, snapshot) {
      final url = snapshot.data;
      if (url == null) {
        return const SizedBox(
          height: 110,
          child: Center(child: Icon(Icons.image_not_supported_outlined)),
        );
      }
      return Image.network(url, height: 110, fit: BoxFit.cover);
    },
  );

  @override
  void initState() {
    super.initState();
    searchCtrl.text = widget.savedPlate.isNotEmpty
        ? widget.savedPlate
        : widget.savedPhone;
  }

  void _rateDialog(Map<String, dynamic> o) {
    int stars = 5;
    bool sending = false;
    final noteCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (sCtx, setS) => AlertDialog(
          title: Text(tr('rate_btn')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  5,
                  (i) => IconButton(
                    icon: Icon(
                      i < stars ? Icons.star : Icons.star_border,
                      color: Colors.amber,
                      size: 32,
                    ),
                    onPressed: () => setS(() => stars = i + 1),
                  ),
                ),
              ),
              TextField(
                controller: noteCtrl,
                decoration: InputDecoration(labelText: tr('notes')),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: sending
                  ? null
                  : () async {
                      setS(() => sending = true);
                      try {
                        await db.rpc(
                          'washgo_submit_order_rating',
                          params: {'p_order_id': o['id'], 'p_rating': stars},
                        );
                        if (dCtx.mounted) Navigator.pop(dCtx);
                        if (mounted) {
                          setState(() {});
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(tr('booked')),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        setS(() => sending = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$e'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
              child: const Text('OK'),
            ),
          ],
        ),
      ),
    );
  }

  void _complaintDialog(Map<String, dynamic> o) {
    String qType = 'q_wash';
    bool sending = false;
    final msgCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (sCtx, setS) => AlertDialog(
          title: Text(tr('complaint_btn')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: qType,
                items: ['q_wash', 'q_delay', 'q_staff', 'q_other']
                    .map((k) => DropdownMenuItem(value: k, child: Text(tr(k))))
                    .toList(),
                onChanged: (v) => setS(() => qType = v ?? 'q_wash'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: msgCtrl,
                maxLines: 3,
                decoration: InputDecoration(labelText: tr('notes')),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
              onPressed: sending
                  ? null
                  : () async {
                      final txt = msgCtrl.text.trim();
                      if (txt.isEmpty) return;
                      setS(() => sending = true);
                      try {
                        await db.from('complaints').insert({
                          'car_wash_id': widget.washId,
                          'customer_id': o['customer_id'],
                          'order_id': o['id'],
                          'complaint_type': tr(qType),
                          'description': txt,
                        });
                        if (dCtx.mounted) Navigator.pop(dCtx);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(tr('booked')),
                              backgroundColor: Colors.green,
                            ),
                          );
                        }
                      } catch (e) {
                        setS(() => sending = false);
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$e'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
              child: Text(tr('complaint_btn')),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = searchCtrl.text.trim().toUpperCase();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: TextField(
            controller: searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: tr('search_car'),
              prefixIcon: const Icon(Icons.search, color: Color(0xFF00A8E8)),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: q.isEmpty
              ? Center(
                  child: Text(
                    tr('search_car'),
                    style: const TextStyle(color: Colors.blueGrey),
                  ),
                )
              : FutureBuilder(
                  future: db
                      .from('orders')
                      .select(
                        '*, vehicles(plate_number, car_model), users!orders_customer_id_fkey(full_name, phone), car_washes(name)',
                      )
                      .eq('car_wash_id', widget.washId)
                      .order('created_at', ascending: false),
                  builder: (c, s) {
                    if (s.hasError) {
                      return Center(
                        child: Text('Could not load tracking data: ${s.error}'),
                      );
                    }
                    if (!s.hasData) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    final all = s.data as List;
                    final list = all
                        .where(
                          (o) =>
                              (o['vehicles']?['plate_number'] ??
                                      o['plate_number'] ??
                                      '')
                                  .toString()
                                  .toUpperCase()
                                  .contains(q) ||
                              (o['users']?['phone'] ??
                                      o['customer_phone'] ??
                                      '')
                                  .toString()
                                  .contains(q),
                        )
                        .toList();
                    if (list.isEmpty) {
                      return Center(
                        child: Text(
                          tr('no_orders'),
                          style: const TextStyle(color: Colors.blueGrey),
                        ),
                      );
                    }
                    return ListView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      itemCount: list.length,
                      itemBuilder: (ctx, i) {
                        final o = list[i], v = o['vehicles'] ?? {};
                        final plate =
                            (v['plate_number'] ?? o['plate_number'] ?? '')
                                .toString();
                        final st = (o['status'] ?? 'pending').toString();
                        final stLabel = st == 'confirmed'
                            ? tr('st_confirmed')
                            : st == 'waiting'
                            ? tr('st_waiting')
                            : st == 'washing'
                            ? tr('st_washing')
                            : st == 'ready'
                            ? tr('st_ready')
                            : st == 'completed'
                            ? tr('st_done')
                            : st == 'rejected'
                            ? tr('st_rejected')
                            : st == 'pending'
                            ? (widget.lang == 'tr'
                                  ? 'Onay Bekliyor'
                                  : widget.lang == 'ar'
                                  ? 'بانتظار الموافقة'
                                  : widget.lang == 'fr'
                                  ? 'En attente de confirmation'
                                  : 'Awaiting confirmation')
                            : st;
                        return Card(
                          margin: const EdgeInsets.only(bottom: 12),
                          child: Padding(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${plate.isEmpty ? '—' : plate} • ${o['selected_service'] ?? ''}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              color: Color(0xFF0F2C59),
                                            ),
                                          ),
                                          if (widget.washName.isNotEmpty)
                                            Text(
                                              '🏪 ${widget.washName}',
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                color: Colors.blueGrey,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      stLabel,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFF0077B6),
                                      ),
                                    ),
                                  ],
                                ),
                                if (o['rating'] is num)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      '${List.filled((o['rating'] as num).toInt(), '⭐').join()} ${(o['rating'] as num).toInt()}/5',
                                      style: const TextStyle(
                                        color: Colors.amber,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                OrderStageTimeline(order: o, lang: widget.lang),
                                if (o['photo_before_url'] != null ||
                                    o['photo_after_url'] != null)
                                  Padding(
                                    padding: const EdgeInsets.only(top: 10),
                                    child: Row(
                                      children: [
                                        if (o['photo_before_url'] != null)
                                          Expanded(
                                            child: Column(
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                  child: _photo(
                                                    o['photo_before_url'],
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  tr('pic_before'),
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        if (o['photo_before_url'] != null &&
                                            o['photo_after_url'] != null)
                                          const SizedBox(width: 10),
                                        if (o['photo_after_url'] != null)
                                          Expanded(
                                            child: Column(
                                              children: [
                                                ClipRRect(
                                                  borderRadius:
                                                      BorderRadius.circular(10),
                                                  child: _photo(
                                                    o['photo_after_url'],
                                                  ),
                                                ),
                                                const SizedBox(height: 4),
                                                Text(
                                                  tr('pic_after'),
                                                  style: const TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    if (o['is_rated'] != true &&
                                        st == 'completed')
                                      ElevatedButton.icon(
                                        icon: const Icon(Icons.star, size: 17),
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor:
                                              Colors.amber.shade700,
                                        ),
                                        onPressed: () => _rateDialog(o),
                                        label: Text(tr('rate_btn')),
                                      ),
                                    const SizedBox(width: 8),
                                    OutlinedButton.icon(
                                      icon: const Icon(
                                        Icons.report_problem_outlined,
                                        color: Colors.red,
                                        size: 17,
                                      ),
                                      style: OutlinedButton.styleFrom(
                                        side: const BorderSide(
                                          color: Colors.red,
                                        ),
                                      ),
                                      onPressed: () => _complaintDialog(o),
                                      label: Text(
                                        tr('complaint_btn'),
                                        style: const TextStyle(
                                          color: Colors.red,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
        ),
      ],
    );
  }
}
