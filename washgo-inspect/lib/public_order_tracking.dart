import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'order_stage_timeline.dart';
import 'storage_helper.dart';

class PublicOrderTrackingView extends StatefulWidget {
  final String orderId;

  const PublicOrderTrackingView({super.key, required this.orderId});

  @override
  State<PublicOrderTrackingView> createState() =>
      _PublicOrderTrackingViewState();
}

class _PublicOrderTrackingViewState extends State<PublicOrderTrackingView> {
  final db = Supabase.instance.client;
  late Future<Map<String, dynamic>?> _order;
  Timer? _refreshTimer;

  @override
  void initState() {
    super.initState();
    _order = _loadOrder();
    _refreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _order = _loadOrder());
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _loadOrder() async {
    final result = await db.rpc(
      'washgo_public_order_tracking',
      params: {'p_order_id': widget.orderId},
    );
    if (result == null) return null;
    return Map<String, dynamic>.from(result as Map);
  }

  Widget _photo(Object? path, String title) => FutureBuilder<String?>(
    future: WashgoStorage.signedUrl(db, path),
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text('$title: ${snapshot.error}');
      }
      final url = snapshot.data;
      if (url == null) return const SizedBox.shrink();
      return Expanded(
        child: Column(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.network(
                url,
                height: 150,
                width: double.infinity,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) =>
                    const Icon(Icons.image_not_supported_outlined, size: 44),
              ),
            ),
            const SizedBox(height: 6),
            Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        ),
      );
    },
  );

  String _statusLabel(String status) => switch (status) {
    'pending' => 'Onay Bekliyor',
    'confirmed' || 'waiting' => 'Bekliyor',
    'washing' => 'Yıkanıyor',
    'ready' => 'Hazır',
    'completed' => 'Teslim Edildi',
    _ => status,
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Araç Takip')),
      body: Column(
        children: [
          Expanded(
            child: FutureBuilder<Map<String, dynamic>?>(
              future: _order,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'Takip bilgileri yüklenemedi: ${snapshot.error}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  );
                }
                if (!snapshot.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final order = snapshot.data;
                if (order == null) {
                  return const Center(
                    child: Text('Bu sipariş için takip bilgisi bulunamadı.'),
                  );
                }
                final status = (order['status'] ?? '').toString();
                return ListView(
                  padding: const EdgeInsets.all(18),
                  children: [
                    Text(
                      (order['car_wash_name'] ?? '').toString(),
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F2C59),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${order['plate_number'] ?? '—'} • ${order['car_model'] ?? ''}',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 18,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '${order['selected_service'] ?? ''} • ${_statusLabel(status)}',
                              style: const TextStyle(fontSize: 16),
                            ),
                            OrderStageTimeline(order: order, lang: 'tr'),
                            if (order['photo_before_url'] != null ||
                                order['photo_after_url'] != null) ...[
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  if (order['photo_before_url'] != null)
                                    _photo(order['photo_before_url'], 'Öncesi'),
                                  if (order['photo_before_url'] != null &&
                                      order['photo_after_url'] != null)
                                    const SizedBox(width: 12),
                                  if (order['photo_after_url'] != null)
                                    _photo(order['photo_after_url'], 'Sonrası'),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            decoration: const BoxDecoration(
              color: Color(0xFFE6F4FA),
              border: Border(top: BorderSide(color: Color(0xFF00A8E8))),
            ),
            child: Column(
              children: [
                const Text(
                  'Uygulamayı indirin ve oto yıkama kampanyalarından yararlanın!',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Color(0xFF0F2C59),
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 10),
                ElevatedButton.icon(
                  onPressed: () => launchUrl(
                    Uri.parse('https://moussa1150.github.io/washgo-ap/'),
                    mode: LaunchMode.externalApplication,
                  ),
                  icon: const Icon(Icons.download),
                  label: const Text('WashGo uygulamasını açın'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
