import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'wa_helper.dart';

class AdminView extends StatefulWidget {
  final String lang;
  const AdminView({super.key, required this.lang});
  @override
  State<AdminView> createState() => _AdminViewState();
}

class _AdminViewState extends State<AdminView> {
  final db = Supabase.instance.client;
  String searchQ = '';
  late Future<Map<String, dynamic>> _overviewFuture;

  @override
  void initState() {
    super.initState();
    _overviewFuture = _loadAll();
  }

  void _refreshOverview() {
    setState(() => _overviewFuture = _loadAll());
  }

  String _txt(String ar, String tr, String fr, String en) {
    if (widget.lang == 'ar') return ar;
    if (widget.lang == 'tr') return tr;
    if (widget.lang == 'fr') return fr;
    return en;
  }

  Future<Map<String, dynamic>> _loadAll() async {
    final response = await db.functions.invoke(
      'admin-console',
      body: {'action': 'list'},
    );
    final data = Map<String, dynamic>.from(response.data as Map);
    for (final key in ['washes', 'orders', 'complaints']) {
      data[key] = _readRows(data, key);
    }
    final usersCount = int.tryParse((data['users_cnt'] ?? '').toString());
    if (usersCount == null) {
      throw const FormatException(
        'Admin response field "users_cnt" is not an integer.',
      );
    }
    data['users_cnt'] = usersCount;
    return data;
  }

  List<Map<String, dynamic>> _readRows(Map<String, dynamic> data, String key) {
    final value = data[key];
    if (value is! List) {
      throw FormatException('Admin response field "$key" is not a list.');
    }
    if (value.any((row) => row is! Map)) {
      throw FormatException(
        'Admin response field "$key" contains an invalid row.',
      );
    }
    return value.map((row) => Map<String, dynamic>.from(row as Map)).toList();
  }

  Future<void> _extendSub(String id, int days) async {
    await _runAdminAction({'action': 'extend', 'washId': id, 'days': days});
  }

  void _editPinDialog(Map<String, dynamic> w) {
    final pCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(
          '${_txt('تعديل رمز المدير', 'Yönetici PIN Düzenle', 'Modifier PIN', 'Edit Owner PIN')}: ${w['name']}',
        ),
        content: TextField(
          controller: pCtrl,
          obscureText: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _txt(
              'رمز جديد (4-12 أرقام)',
              'Yeni PIN (4-12 rakam)',
              'Nouveau code (4-12 chiffres)',
              'New PIN (4-12 digits)',
            ),
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () async {
              if (!RegExp(r'^\d{4,12}$').hasMatch(pCtrl.text.trim())) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _txt(
                        'أدخل 4 إلى 12 رقماً',
                        '4-12 rakam girin',
                        'Saisissez 4 à 12 chiffres',
                        'Enter 4-12 digits',
                      ),
                    ),
                    backgroundColor: Colors.red,
                  ),
                );
                return;
              }
              await _runAdminAction({
                'action': 'set-owner-pin',
                'washId': w['id'].toString(),
                'pin': pCtrl.text.trim(),
              });
              if (dCtx.mounted) Navigator.pop(dCtx);
            },
            child: const Text('OK'),
          ),
        ],
      ),
    ).whenComplete(pCtrl.dispose);
  }

  Future<void> _runAdminAction(Map<String, dynamic> payload) async {
    try {
      await db.functions.invoke('admin-console', body: payload);
      if (mounted) {
        _refreshOverview();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _txt('تم الحفظ', 'Kaydedildi', 'Enregistré', 'Saved'),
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
  }

  Widget _statBox(String label, String val, Color c, double width) {
    return SizedBox(
      width: width,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: c,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          children: [
            Text(
              val,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _txt(
            'لوحة تحكم الإدارة',
            'Yönetim Paneli (Admin)',
            'Administration',
            'Admin Dashboard',
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _refreshOverview,
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async {
              await db.auth.signOut();
              if (!context.mounted) return;
              Navigator.pop(context);
            },
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _overviewFuture,
        builder: (c, s) {
          if (s.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  '${_txt('تعذر تحميل بيانات الإدارة', 'Yönetim verileri yüklenemedi', 'Impossible de charger les données', 'Could not load admin data')}\n${s.error}',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!s.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final data = s.data!;
          final washes = _readRows(data, 'washes');
          final orders = _readRows(data, 'orders');
          final complaints = _readRows(data, 'complaints');
          final usersCnt = data['users_cnt'] as int;
          final washNames = {
            for (final wash in washes)
              wash['id'].toString(): (wash['name'] ?? '').toString(),
          };

          final activeCount = washes
              .where(
                (w) =>
                    w['is_approved'] == true &&
                    w['subscription_status'] == 'active',
              )
              .length;
          final pendingCount = washes
              .where((w) => w['is_approved'] != true)
              .length;
          final completedOrders = orders
              .where((o) => o['status'] == 'completed')
              .toList();

          final filtered = searchQ.isEmpty
              ? washes
              : washes
                    .where(
                      (w) =>
                          (w['name'] ?? '').toString().toLowerCase().contains(
                            searchQ,
                          ) ||
                          (w['owner_phone'] ?? '').toString().contains(searchQ),
                    )
                    .toList();

          return ListView(
            padding: const EdgeInsets.all(14),
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final statWidth = (constraints.maxWidth - 8) / 2;
                  return Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _statBox(
                        _txt(
                          'مغاسل نشطة',
                          'Aktif Dükkan',
                          'Actifs',
                          'Active Shops',
                        ),
                        '$activeCount',
                        const Color(0xFF0F2C59),
                        statWidth,
                      ),
                      _statBox(
                        _txt(
                          'بانتظار التفعيل',
                          'Onay Bekleyen',
                          'En attente',
                          'Pending',
                        ),
                        '$pendingCount',
                        Colors.orange.shade800,
                        statWidth,
                      ),
                      _statBox(
                        _txt('الطلبات', 'Siparişler', 'Commandes', 'Orders'),
                        '${completedOrders.length}',
                        const Color(0xFF00A8E8),
                        statWidth,
                      ),
                      _statBox(
                        _txt('الزبائن', 'Müşteriler', 'Clients', 'Users'),
                        '$usersCnt',
                        Colors.teal.shade700,
                        statWidth,
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              TextField(
                onChanged: (v) =>
                    setState(() => searchQ = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: _txt(
                    'ابحث باسم المغسلة أو الهاتف...',
                    'Dükkan adı veya telefon ara...',
                    'Rechercher...',
                    'Search shop or phone...',
                  ),
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              ...filtered.map((w) {
                final wid = w['id'].toString();
                final wOrders = completedOrders
                    .where((o) => o['car_wash_id'].toString() == wid)
                    .toList();
                double wRev = 0;
                for (final o in wOrders) {
                  wRev +=
                      double.tryParse((o['total_price'] ?? 0).toString()) ?? 0;
                }
                final isAct =
                    w['is_approved'] == true &&
                    w['subscription_status'] == 'active';
                final endRaw = w['subscription_end_date']?.toString();
                final endDt = endRaw != null
                    ? DateTime.tryParse(endRaw)?.toLocal()
                    : null;
                final daysLeft = endDt?.difference(DateTime.now()).inDays;
                final nearExpiry = daysLeft != null && daysLeft <= 3;

                final ph = (w['owner_phone'] ?? '').toString().replaceAll(
                  RegExp(r'[^0-9]'),
                  '',
                );
                final wLat = w['lat'] ?? 37.0662, wLng = w['lng'] ?? 37.3833;

                return Card(
                  margin: const EdgeInsets.only(bottom: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(
                      color: nearExpiry
                          ? Colors.orange
                          : (isAct
                                ? Colors.green.shade200
                                : Colors.red.shade200),
                      width: 1.5,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${w['name'] ?? ''}  ⭐ ${w['rating'] ?? 5.0} (${w['rating_count'] ?? 0})',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                  color: Color(0xFF0F2C59),
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: isAct
                                    ? Colors.green.shade50
                                    : Colors.red.shade50,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Text(
                                isAct
                                    ? _txt('نشط', 'Aktif', 'Actif', 'Active')
                                    : _txt(
                                        'متوقف',
                                        'Pasif',
                                        'Inactif',
                                        'Inactive',
                                      ),
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 12,
                                  color: isAct
                                      ? Colors.green.shade800
                                      : Colors.red.shade800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '📍 ${w['address'] ?? ''}  |  📞 ${w['owner_phone'] ?? ''}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Colors.blueGrey,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '📞 ${w['owner_phone'] ?? ''}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '🧼 ${_txt('السيارات', 'Araç', 'Véhicules', 'Cars')}: ${wOrders.length}  •  💰 ${_txt('الغلة', 'Ciro', 'Recette', 'Rev')}: ${wRev.toStringAsFixed(0)}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0077B6),
                          ),
                        ),
                        if (daysLeft != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              daysLeft >= 0
                                  ? '⏳ ${_txt('متبقي للاشتراك', 'Kalan Süre', 'Jours restants', 'Days left')}: $daysLeft ${_txt('يوم', 'Gün', 'Jours', 'Days')}'
                                  : '⚠️ ${_txt('الاشتراك منتهي!', 'Abonelik Süresi Doldu!', 'Abonnement expiré !', 'Subscription Expired!')}',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12.5,
                                color: daysLeft <= 3
                                    ? Colors.red
                                    : Colors.green.shade800,
                              ),
                            ),
                          ),
                        const Divider(height: 18),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.green,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: () => _extendSub(wid, 30),
                              child: Text(
                                _txt(
                                  '+30 يوم',
                                  '+30 Gün',
                                  '+30 Jours',
                                  '+30 Days',
                                ),
                              ),
                            ),
                            ElevatedButton(
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF0F2C59),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: () => _extendSub(wid, 365),
                              child: Text(
                                _txt('+1 سنة', '+1 Yıl', '+1 An', '+1 Year'),
                              ),
                            ),
                            OutlinedButton(
                              onPressed: () => _runAdminAction({
                                'action': 'set-active',
                                'washId': wid,
                                'active': !isAct,
                              }),
                              child: Text(
                                isAct
                                    ? _txt(
                                        'إيقاف',
                                        'Durdur',
                                        'Suspendre',
                                        'Suspend',
                                      )
                                    : _txt(
                                        'تفعيل',
                                        'Aktifleştir',
                                        'Activer',
                                        'Activate',
                                      ),
                                style: TextStyle(
                                  color: isAct ? Colors.red : Colors.green,
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.key,
                                color: Color(0xFF0F2C59),
                              ),
                              onPressed: () => _editPinDialog(w),
                            ),
                            IconButton(
                              icon: const Icon(Icons.chat, color: Colors.green),
                              onPressed: () {
                                if (ph.isNotEmpty) {
                                  launchUrl(
                                    WaHelper.whatsappUri(phone: ph),
                                    mode: LaunchMode.externalApplication,
                                  );
                                }
                              },
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.map,
                                color: Color(0xFF00A8E8),
                              ),
                              onPressed: () => launchUrl(
                                WaHelper.mapsUri(
                                  (wLat as num).toDouble(),
                                  (wLng as num).toDouble(),
                                ),
                                mode: LaunchMode.externalApplication,
                              ),
                            ),
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline,
                                color: Colors.red,
                              ),
                              onPressed: () async {
                                final confirmed = await showDialog<bool>(
                                  context: context,
                                  builder: (dialogContext) => AlertDialog(
                                    title: Text(
                                      _txt(
                                        'حذف المغسلة؟',
                                        'Dükkan silinsin mi?',
                                        'Supprimer la station ?',
                                        'Delete this car wash?',
                                      ),
                                    ),
                                    content: Text(
                                      _txt(
                                        'لا يمكن التراجع عن هذا الإجراء.',
                                        'Bu işlem geri alınamaz.',
                                        'Cette action est irréversible.',
                                        'This action cannot be undone.',
                                      ),
                                    ),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, false),
                                        child: Text(
                                          _txt(
                                            'إلغاء',
                                            'İptal',
                                            'Annuler',
                                            'Cancel',
                                          ),
                                        ),
                                      ),
                                      ElevatedButton(
                                        onPressed: () =>
                                            Navigator.pop(dialogContext, true),
                                        child: Text(
                                          _txt(
                                            'حذف',
                                            'Sil',
                                            'Supprimer',
                                            'Delete',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                                if (confirmed == true) {
                                  await _runAdminAction({
                                    'action': 'delete',
                                    'washId': wid,
                                  });
                                }
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 8),
              Text(
                _txt('الشكاوى', 'Şikayetler', 'Réclamations', 'Complaints'),
                style: const TextStyle(
                  color: Color(0xFF0F2C59),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (complaints.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    _txt(
                      'لا توجد شكاوى',
                      'Şikayet bulunmuyor',
                      'Aucune réclamation',
                      'No complaints',
                    ),
                  ),
                )
              else
                ...complaints.map((complaint) {
                  final created = DateTime.tryParse(
                    (complaint['created_at'] ?? '').toString(),
                  )?.toLocal();
                  final createdText = created == null
                      ? ''
                      : '${created.day.toString().padLeft(2, '0')}.'
                            '${created.month.toString().padLeft(2, '0')}.'
                            '${created.year} '
                            '${created.hour.toString().padLeft(2, '0')}:'
                            '${created.minute.toString().padLeft(2, '0')}';
                  return Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.report_problem_outlined,
                        color: Colors.orange,
                      ),
                      title: Text(
                        '${washNames[complaint['car_wash_id']?.toString()] ?? ''} • ${complaint['complaint_type'] ?? ''}',
                      ),
                      subtitle: Text(
                        [
                          (complaint['description'] ?? '').toString(),
                          createdText,
                        ].where((part) => part.isNotEmpty).join('\n'),
                      ),
                      isThreeLine: true,
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}
