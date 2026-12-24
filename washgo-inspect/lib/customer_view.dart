import 'package:material_ui/material_ui.dart';

import 'car_catalog.dart';

import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lang.dart';
import 'screens.dart';
import 'wash_detail_view.dart';
import 'wa_helper.dart';
import 'offline_sync_service.dart';
import 'session_helper.dart';
import 'storage_helper.dart';
import 'washgo_alerts.dart';

import 'dart:async';

class CustomerView extends StatefulWidget {
  final String lang;
  const CustomerView({super.key, required this.lang});
  @override
  State<CustomerView> createState() => _CustomerViewState();
}

class _CustomerViewState extends State<CustomerView> {
  final db = Supabase.instance.client;
  final searchCtrl = TextEditingController();
  double? userLat, userLng;
  double lastPrice = 0;
  int myPoints = 0, lastLoyaltyRequired = 5;
  bool loading = true;
  String? lastWashId, lastWashName, lastSrvName, lastCarType, lastLoyaltyText;
  String savedPhone = '', savedPlate = '', savedName = '', savedModel = '';
  List<Map<String, dynamic>> allWashes = [];
  List<Map<String, dynamic>> activeOrders = [];
  final Set<String> _pinnedWashIds = {};
  final Set<String> _associatedWashIds = {};
  final Set<String> _dismissedOrderIds = {};
  final Map<String, Map<String, dynamic>> _washOffers = {};
  RealtimeChannel? _customerOrdersChannel;
  RealtimeChannel? _customerOffersChannel;
  String tr(String k) => L.t(widget.lang, k);

  @override
  void initState() {
    super.initState();
    _loadFast();
  }

  Future<void> _custLogout() async {
    try {
      await SessionHelper.signOutAndClearLocalData();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
      return;
    }
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => RoleScreen(lang: widget.lang)),
      (r) => false,
    );
  }

  @override
  void dispose() {
    searchCtrl.dispose();
    final channel = _customerOrdersChannel;
    if (channel != null) unawaited(db.removeChannel(channel));
    final offersChannel = _customerOffersChannel;
    if (offersChannel != null) unawaited(db.removeChannel(offersChannel));
    super.dispose();
  }

  Future<void> _loadFast() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      savedPhone = prefs.getString('user_phone') ?? '';
      savedPlate = prefs.getString('user_plate') ?? '';
      savedName = prefs.getString('user_name') ?? '';
      savedModel = prefs.getString('user_model') ?? '';
      _pinnedWashIds
        ..clear()
        ..addAll(prefs.getStringList('pinned_wash_ids') ?? const []);
      lastWashId = prefs.getString('last_wash_id');
      lastWashName = prefs.getString('last_wash_name');
      lastSrvName = prefs.getString('last_srv_name');
      lastCarType = prefs.getString('last_car_type') ?? 'sedan';
      lastPrice = prefs.getDouble('last_srv_price') ?? 0;

      final res = await db
          .from('car_washes')
          .select(
            'id, name, address, contact_phone, rating, rating_count, lat, lng, is_open, working_hours, logo_url, loyalty_offer, loyalty_target, services_json, auto_accept_orders, is_busy',
          )
          .eq('subscription_status', 'active')
          .eq('is_approved', true);
      final washesList = List<Map<String, dynamic>>.from(res);
      for (final wash in washesList) {
        if (wash['logo_url'] == null) continue;
        try {
          wash['logo_url'] = await WashgoStorage.signedUrl(
            db,
            wash['logo_url'],
          );
        } catch (_) {
          wash['logo_url'] = null;
        }
      }
      await OfflineSyncService.cacheList('car_washes', washesList);
      lastLoyaltyText = null;
      if (lastWashId != null) {
        final lw = washesList
            .where((w) => w['id'].toString() == lastWashId)
            .toList();
        if (lw.isNotEmpty) {
          lastLoyaltyText = (lw.first['loyalty_offer'] ?? '').toString().trim();
          lastLoyaltyRequired =
              (lw.first['loyalty_target'] as num?)?.toInt() ?? 5;
        }
      }
      if (mounted) {
        setState(() {
          allWashes = washesList;
          loading = false;
        });
      }
      _loadPoints();
      await _loadCustomerActiveOrders();
      await _loadWashOffers();
    } catch (e) {
      final cachedWashes = OfflineSyncService.readCachedList('car_washes');
      final offline =
          OfflineSyncService.isNetworkFailure(e) ||
          await OfflineSyncService.isOffline();
      if (mounted) {
        setState(() {
          allWashes = offline ? cachedWashes ?? [] : [];
          if (offline && lastWashId != null) {
            for (final wash in allWashes) {
              if (wash['id'].toString() == lastWashId) {
                lastLoyaltyText = (wash['loyalty_offer'] ?? '').toString();
                lastLoyaltyRequired =
                    (wash['loyalty_target'] as num?)?.toInt() ?? 5;
                break;
              }
            }
          }
          loading = false;
        });
        if (!offline || cachedWashes == null || cachedWashes.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('$e'), backgroundColor: Colors.red),
          );
        }
      }
    }
    _loadLocation();
  }

  Future<void> _loadCustomerActiveOrders() async {
    if (savedPhone.isEmpty) return;
    try {
      final customer = await db
          .from('users')
          .select('id')
          .eq('phone', savedPhone)
          .maybeSingle();
      if (customer == null) return;
      _customerOrdersChannel ??= db
          .channel('customer-orders-${customer['id']}')
          .onPostgresChanges(
            event: PostgresChangeEvent.update,
            schema: 'public',
            table: 'orders',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'customer_id',
              value: customer['id'].toString(),
            ),
            callback: (payload) {
              final newStatus = payload.newRecord['status'];
              final oldStatus = payload.oldRecord['status'];
              if (newStatus != oldStatus &&
                  ['confirmed', 'washing', 'ready'].contains(newStatus)) {
                unawaited(
                  WashGoAlerts.notify(
                    title: 'WashGo • Sipariş güncellendi',
                    body: switch (newStatus) {
                      'confirmed' => 'Randevunuz onaylandı.',
                      'washing' => 'Aracınız yıkanmaya başladı.',
                      _ => 'Aracınız hazır.',
                    },
                  ).catchError((error) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text('$error'),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }),
                );
              }
              _loadCustomerActiveOrders();
            },
          )
          .subscribe();
      final rows = await db
          .from('orders')
          .select(
            '*, vehicles(plate_number, car_model), car_washes(id, name, address, contact_phone, lat, lng, rating, rating_count, services_json, auto_accept_orders, is_busy)',
          )
          .eq('customer_id', customer['id'])
          .inFilter('status', [
            'pending',
            'confirmed',
            'waiting',
            'washing',
            'ready',
            'completed',
          ])
          .order('created_at', ascending: false);
      final orders = List<Map<String, dynamic>>.from(rows).where((order) {
        final id = order['id'].toString();
        if (_dismissedOrderIds.contains(id)) return false;
        if (order['status'] == 'completed') {
          if (order['is_rated'] == true) return false;
          final completedAt = DateTime.tryParse(
            (order['completed_at'] ?? '').toString(),
          )?.toLocal();
          return completedAt != null &&
              DateTime.now().difference(completedAt) <=
                  const Duration(hours: 6);
        }
        return order['scheduled_time'] != null ||
            ['washing', 'ready'].contains(order['status']);
      }).toList();
      _associatedWashIds
        ..clear()
        ..addAll(orders.map((order) => order['car_wash_id'].toString()));
      if (mounted) setState(() => activeOrders = orders);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _loadWashOffers() async {
    final washIds = {..._associatedWashIds, ..._pinnedWashIds};
    if (washIds.isEmpty) return;
    try {
      final rows = await db
          .from('wash_offers')
          .select('id, car_wash_id, title, body, created_at')
          .inFilter('car_wash_id', washIds.toList())
          .order('created_at', ascending: false)
          .limit(30);
      if (!mounted) return;
      setState(() {
        _washOffers.clear();
        for (final row in rows) {
          final washId = row['car_wash_id'].toString();
          _washOffers.putIfAbsent(washId, () => Map<String, dynamic>.from(row));
        }
      });
      _customerOffersChannel ??= db
          .channel('customer-offers-${savedPhone.hashCode}')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'wash_offers',
            callback: (payload) {
              final offer = payload.newRecord;
              final washId = (offer['car_wash_id'] ?? '').toString();
              if (!{
                ..._associatedWashIds,
                ..._pinnedWashIds,
              }.contains(washId)) {
                return;
              }
              if (mounted) {
                setState(
                  () => _washOffers[washId] = Map<String, dynamic>.from(offer),
                );
              }
              unawaited(
                WashGoAlerts.notify(
                  title: 'WashGo • ${offer['title'] ?? 'Yeni kampanya'}',
                  body: (offer['body'] ?? '').toString(),
                ),
              );
            },
          )
          .subscribe();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _togglePinnedWash(String washId) async {
    final pinned = !_pinnedWashIds.contains(washId);
    setState(() {
      if (pinned) {
        _pinnedWashIds.add(washId);
      } else {
        _pinnedWashIds.remove(washId);
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList('pinned_wash_ids', _pinnedWashIds.toList());
      await _loadWashOffers();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        if (pinned) {
          _pinnedWashIds.remove(washId);
        } else {
          _pinnedWashIds.add(washId);
        }
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('$error'), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _rateHomeOrder(Map<String, dynamic> order, int rating) async {
    try {
      await db.rpc(
        'washgo_submit_order_rating',
        params: {'p_order_id': order['id'], 'p_rating': rating},
      );
      if (!mounted) return;
      setState(() {
        _dismissedOrderIds.add(order['id'].toString());
        activeOrders.removeWhere(
          (item) => item['id'].toString() == order['id'].toString(),
        );
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _loadLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      final position = await Geolocator.getCurrentPosition();
      if (mounted) {
        setState(() {
          userLat = position.latitude;
          userLng = position.longitude;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _loadPoints() async {
    if (savedPhone.isEmpty) return;
    try {
      final u = await db
          .from('users')
          .select('loyalty_points')
          .eq('phone', savedPhone)
          .maybeSingle();
      if (u != null && mounted) {
        setState(() => myPoints = (u['loyalty_points'] ?? 0) as int);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _openQuickBookModal() async {
    if (lastWashId == null) return;
    Map<String, dynamic>? w;
    try {
      w = await db
          .from('car_washes')
          .select('services_json, auto_accept_orders, is_busy')
          .eq('id', lastWashId!)
          .maybeSingle();
    } catch (error) {
      if (!OfflineSyncService.isNetworkFailure(error) &&
          !await OfflineSyncService.isOffline()) {
        rethrow;
      }
      for (final wash in allWashes) {
        if (wash['id'].toString() == lastWashId) {
          w = wash;
          break;
        }
      }
      if (w == null) rethrow;
    }
    if (w == null) throw StateError('Car wash was not found.');
    if (w['is_busy'] == true) {
      final message = widget.lang == 'ar'
          ? 'المغسلة مزدحمة حالياً؛ لا يمكن إنشاء حجز الآن.'
          : widget.lang == 'tr'
          ? 'İşletme şu anda yoğun; yeni rezervasyon alınamıyor.'
          : widget.lang == 'fr'
          ? 'La station est occupée; aucune réservation n’est possible.'
          : 'The car wash is busy and cannot accept a booking now.';
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(message), backgroundColor: Colors.orange),
        );
      }
      return;
    }
    final srvs = w['services_json'] is List
        ? List<Map<String, dynamic>>.from(w['services_json'])
        : <Map<String, dynamic>>[];
    if (srvs.isEmpty) throw StateError('No services are available.');
    final selectedService = srvs.where((e) => e['name'] == lastSrvName);
    final selected = selectedService.isNotEmpty
        ? selectedService.first
        : srvs.first;
    final nameCtrl = TextEditingController(text: savedName);
    final phoneCtrl = TextEditingController(text: savedPhone);
    final plateCtrl = TextEditingController(text: savedPlate);
    final modelCtrl = TextEditingController(text: savedModel);
    final noteCtrl = TextEditingController();
    String selSrv = (selected['name'] ?? '').toString();
    num selPrice =
        num.tryParse(
          ((lastCarType == 'suv'
                      ? selected['price_suv']
                      : selected['price_sedan']) ??
                  0)
              .toString(),
        ) ??
        0;
    String selType = lastCarType ?? 'sedan';
    String? selTime;
    bool sending = false;
    final auto = w['auto_accept_orders'] == true;
    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (bCtx) => StatefulBuilder(
        builder: (sCtx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(
            18,
            18,
            18,
            MediaQuery.of(sCtx).viewInsets.bottom + 18,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '⚡ ${tr('quick_book')}: ${lastWashName ?? ''}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F2C59),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  decoration: InputDecoration(
                    labelText: tr('cust_name'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: phoneCtrl,
                  keyboardType: TextInputType.phone,
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  decoration: InputDecoration(
                    labelText: tr('phone'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: plateCtrl,
                  textCapitalization: TextCapitalization.characters,
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  decoration: InputDecoration(
                    labelText: tr('plate'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                CarBrandModelFields(
                  initialValue: modelCtrl.text,
                  lang: widget.lang,
                  onChanged: (value) => modelCtrl.text = value,
                  onSuggestedType: (value) => setModalState(() {
                    selType = value;
                    final found = srvs
                        .where((e) => e['name'] == selSrv)
                        .toList();
                    if (found.isNotEmpty) {
                      selPrice =
                          num.tryParse(
                            ((selType == 'suv'
                                        ? found.first['price_suv']
                                        : found.first['price_sedan']) ??
                                    0)
                                .toString(),
                          ) ??
                          selPrice;
                    }
                  }),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: noteCtrl,
                  maxLines: 2,
                  scrollPadding: const EdgeInsets.only(bottom: 160),
                  decoration: InputDecoration(
                    labelText: 'Müşteri Notu (İsteğe bağlı)',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'sedan', label: Text(tr('sedan'))),
                    ButtonSegment(value: 'suv', label: Text(tr('suv'))),
                  ],
                  selected: {selType},
                  onSelectionChanged: (s) => setModalState(() {
                    selType = s.first;
                    final found = srvs
                        .where((e) => e['name'] == selSrv)
                        .toList();
                    if (found.isNotEmpty) {
                      selPrice =
                          num.tryParse(
                            ((selType == 'suv'
                                        ? found.first['price_suv']
                                        : found.first['price_sedan']) ??
                                    0)
                                .toString(),
                          ) ??
                          selPrice;
                    }
                  }),
                ),
                const SizedBox(height: 10),
                if (srvs.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: srvs.any((e) => e['name'] == selSrv)
                        ? selSrv
                        : null,
                    decoration: InputDecoration(
                      labelText: tr('srv_name'),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: srvs.map((s) {
                      final p =
                          num.tryParse(
                            ((selType == 'suv'
                                        ? s['price_suv']
                                        : s['price_sedan']) ??
                                    0)
                                .toString(),
                          ) ??
                          0;
                      return DropdownMenuItem<String>(
                        value: s['name'].toString(),
                        child: Text('${s['name']} ($p)'),
                      );
                    }).toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      final found = srvs.firstWhere(
                        (e) => e['name'].toString() == v,
                      );
                      setModalState(() {
                        selSrv = v;
                        selPrice =
                            num.tryParse(
                              ((selType == 'suv'
                                          ? found['price_suv']
                                          : found['price_sedan']) ??
                                      0)
                                  .toString(),
                            ) ??
                            0;
                      });
                    },
                  ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  icon: const Icon(Icons.access_time, color: Color(0xFF0F2C59)),
                  label: Text(
                    selTime ?? tr('pick_time'),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F2C59),
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: () async {
                    final d = await showDatePicker(
                      context: sCtx,
                      initialDate: DateTime.now(),
                      firstDate: DateTime.now(),
                      lastDate: DateTime.now().add(const Duration(days: 30)),
                    );
                    if (d == null || !sCtx.mounted) {
                      return;
                    }
                    final t = await showTimePicker(
                      context: sCtx,
                      initialTime: TimeOfDay.now(),
                    );
                    if (t != null) {
                      setModalState(
                        () => selTime =
                            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${t.format(sCtx)}',
                      );
                    }
                  },
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: sending
                      ? null
                      : () async {
                          if (phoneCtrl.text.trim().isEmpty ||
                              plateCtrl.text.trim().isEmpty) {
                            return;
                          }
                          setModalState(() => sending = true);
                          try {
                            final fullPhone = WaHelper.normalizeFull(
                              phoneCtrl.text,
                            );
                            final prefs = await SharedPreferences.getInstance();
                            await prefs.setString(
                              'user_name',
                              nameCtrl.text.trim(),
                            );
                            await prefs.setString('user_phone', fullPhone);
                            await prefs.setString(
                              'user_plate',
                              plateCtrl.text.trim().toUpperCase(),
                            );
                            await prefs.setString(
                              'user_model',
                              modelCtrl.text.trim(),
                            );
                            await prefs.setString('last_srv_name', selSrv);
                            await prefs.setString('last_car_type', selType);
                            await prefs.setDouble(
                              'last_srv_price',
                              selPrice.toDouble(),
                            );

                            final result = await OfflineSyncService.saveOrder(
                              customer: {
                                'full_name': nameCtrl.text.trim().isEmpty
                                    ? 'Customer'
                                    : nameCtrl.text.trim(),
                                'phone': fullPhone,
                                'preferred_language': widget.lang,
                                'has_app': true,
                              },
                              vehicle: {
                                'plate_number': plateCtrl.text
                                    .trim()
                                    .toUpperCase(),
                                'car_model': modelCtrl.text.trim(),
                              },
                              order: {
                                'car_wash_id': lastWashId,
                                'car_type': selType,
                                'order_type': 'in_shop',
                                'selected_service': selSrv,
                                'scheduled_time': selTime,
                                'customer_note': noteCtrl.text.trim(),
                                'status': auto ? 'confirmed' : 'pending',
                                'total_price': selPrice,
                                'total_cash_amount': selPrice,
                              },
                            );
                            final synced = result.synced;
                            if (bCtx.mounted) Navigator.pop(bCtx);
                            if (mounted) {
                              final message = synced
                                  ? tr('booked')
                                  : widget.lang == 'ar'
                                  ? 'حُفظ الحجز محلياً وسيُزامن عند عودة الاتصال'
                                  : widget.lang == 'tr'
                                  ? 'Rezervasyon çevrimdışı kaydedildi; bağlantı kurulunca eşitlenecek.'
                                  : widget.lang == 'fr'
                                  ? 'Réservation enregistrée hors ligne ; synchronisation dès le retour du réseau.'
                                  : 'Booking saved offline; it will sync when connected.';
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(message),
                                  backgroundColor: synced
                                      ? Colors.green
                                      : Colors.orange,
                                ),
                              );
                              _loadFast();
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text('$e'),
                                  backgroundColor: Colors.red,
                                ),
                              );
                            }
                          }
                          if (bCtx.mounted) {
                            setModalState(() => sending = false);
                          }
                        },
                  child: Text(
                    '${tr('confirm_book')} ($selPrice)',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ).whenComplete(() {
      nameCtrl.dispose();
      phoneCtrl.dispose();
      plateCtrl.dispose();
      modelCtrl.dispose();
      noteCtrl.dispose();
    });
  }

  double _d(double lat, double lng) {
    final latitude = userLat, longitude = userLng;
    if (latitude == null ||
        longitude == null ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return double.infinity;
    }
    return Geolocator.distanceBetween(latitude, longitude, lat, lng) / 1000.0;
  }

  Widget _activeOrdersCard() {
    if (activeOrders.isEmpty) return const SizedBox.shrink();
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFFE6F4FA), Colors.white],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF00A8E8)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 10,
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Aktif Siparişlerim ve Randevularım',
            style: TextStyle(
              color: Color(0xFF0F2C59),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          for (final order in activeOrders)
            Builder(
              builder: (context) {
                final wash = order['car_washes'] is Map
                    ? Map<String, dynamic>.from(order['car_washes'] as Map)
                    : <String, dynamic>{};
                final vehicle = order['vehicles'] is Map
                    ? Map<String, dynamic>.from(order['vehicles'] as Map)
                    : <String, dynamic>{};
                final status = (order['status'] ?? '').toString();
                final completed = status == 'completed';
                final detail = order['scheduled_time'] != null
                    ? '🕒 ${order['scheduled_time']}'
                    : status == 'washing'
                    ? '🧼 Yıkanıyor'
                    : status == 'ready'
                    ? '✅ Hazır'
                    : status == 'pending'
                    ? 'Onay Bekliyor'
                    : 'Bekliyor';
                String timestamp(String? value) {
                  final date = DateTime.tryParse(value ?? '')?.toLocal();
                  if (date == null) return '—';
                  return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
                }

                final payment = order['payment_method'] == 'card'
                    ? 'Kart'
                    : order['payment_method'] == 'credit'
                    ? 'Veresiye'
                    : 'Nakit';
                return Card(
                  margin: const EdgeInsets.only(bottom: 8),
                  color: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: const BorderSide(color: Color(0xFFD8E5F0)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '🏪 ${wash['name'] ?? ''}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F2C59),
                                ),
                              ),
                            ),
                            if (completed)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                tooltip: 'Kapat',
                                onPressed: () => setState(() {
                                  _dismissedOrderIds.add(
                                    order['id'].toString(),
                                  );
                                  activeOrders.removeWhere(
                                    (item) =>
                                        item['id'].toString() ==
                                        order['id'].toString(),
                                  );
                                }),
                                icon: const Icon(Icons.close, size: 18),
                              ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: 'Ara',
                              onPressed:
                                  (wash['contact_phone'] ?? '')
                                      .toString()
                                      .trim()
                                      .isEmpty
                                  ? null
                                  : () => launchUrl(
                                      Uri(
                                        scheme: 'tel',
                                        path: wash['contact_phone'].toString(),
                                      ),
                                    ),
                              icon: const Icon(
                                Icons.call_outlined,
                                color: Colors.green,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          '${vehicle['plate_number'] ?? '—'} • ${vehicle['car_model'] ?? '—'} • ${order['selected_service'] ?? '—'}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          '${order['total_price'] ?? 0} TRY • $payment • $detail',
                          style: const TextStyle(color: Colors.blueGrey),
                        ),
                        Text(
                          'Saatler: Bekliyor ${timestamp(order['waiting_at']?.toString())} · '
                          'Yıkama ${timestamp(order['started_at']?.toString())} · '
                          'Hazır ${timestamp(order['ready_at']?.toString())} · '
                          'Teslim ${timestamp(order['completed_at']?.toString())}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        if (completed) ...[
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              const Text('Değerlendir:'),
                              for (var star = 1; star <= 5; star++)
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(
                                    minWidth: 30,
                                    minHeight: 30,
                                  ),
                                  onPressed: () => _rateHomeOrder(order, star),
                                  icon: Icon(
                                    Icons.star,
                                    size: 20,
                                    color: Colors.amber.shade700,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = searchCtrl.text.trim().toLowerCase();
    final hasLocation = userLat != null && userLng != null;
    var list = allWashes.where((w) {
      if (q.isNotEmpty) {
        return (w['name'] ?? '').toString().toLowerCase().contains(q);
      }
      if (!hasLocation) return true;
      final latitude = w['lat'], longitude = w['lng'];
      return latitude is num &&
          longitude is num &&
          _d(latitude.toDouble(), longitude.toDouble()) <= 25.0;
    }).toList();
    double distanceForWash(Map<String, dynamic> wash) {
      final latitude = wash['lat'], longitude = wash['lng'];
      if (latitude is! num || longitude is! num) return double.infinity;
      return _d(latitude.toDouble(), longitude.toDouble());
    }

    list.sort((a, b) {
      final aPinned = _pinnedWashIds.contains(a['id'].toString());
      final bPinned = _pinnedWashIds.contains(b['id'].toString());
      if (aPinned != bPinned) return aPinned ? -1 : 1;
      return distanceForWash(a).compareTo(distanceForWash(b));
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('nearby')),
        actions: [
          IconButton(
            tooltip: 'Bildirimleri Aç',
            icon: const Icon(Icons.notifications_active_outlined),
            onPressed: () async {
              try {
                await WashGoAlerts.requestPermission();
              } catch (error) {
                if (context.mounted) {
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
          IconButton(icon: const Icon(Icons.logout), onPressed: _custLogout),
        ],
      ),
      body: Column(
        children: [
          OfflineSyncBanner(lang: widget.lang),
          _activeOrdersCard(),
          if (savedPhone.isNotEmpty && lastWashId != null)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFD9E6F2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Text(
                          '⭐ ${tr('loyalty_title')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F2C59),
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFF00A8E8),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          '$myPoints / $lastLoyaltyRequired ${tr('points_lbl')}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (myPoints >= lastLoyaltyRequired)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        tr('loyalty_reward_available'),
                        style: const TextStyle(
                          color: Colors.green,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  if (lastLoyaltyText?.trim().isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        lastLoyaltyText!,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: Colors.blueGrey,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (lastWashId != null && savedPlate.isNotEmpty)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 10, 14, 0),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFE3F2FD), Color(0xFFF0F9FF)],
                ),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFB3E5FC)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.bolt, color: Color(0xFF0F2C59), size: 24),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${tr('quick_book')}: $lastWashName',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F2C59),
                          ),
                        ),
                        Text(
                          '$savedPlate • ${lastSrvName ?? ''}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Colors.blueGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF0F2C59),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                    ),
                    onPressed: () async {
                      try {
                        await _openQuickBookModal();
                      } catch (error) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$error'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
                    child: Text(
                      tr('book'),
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: TextField(
                controller: searchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: tr('search_wash'),
                  prefixIcon: const Icon(
                    Icons.search,
                    color: Color(0xFF00A8E8),
                  ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    vertical: 15,
                    horizontal: 16,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(14, 2, 14, 16),
                    itemCount: list.length,
                    itemBuilder: (ctx, i) {
                      final w = list[i];
                      final cnt = (w['rating_count'] ?? 0) as int;
                      final isOpen = w['is_open'] != false;
                      final rawLat = w['lat'], rawLng = w['lng'];
                      final wLat =
                          rawLat is num &&
                              rawLat.isFinite &&
                              rawLat >= -90 &&
                              rawLat <= 90
                          ? rawLat.toDouble()
                          : null;
                      final wLng =
                          rawLng is num &&
                              rawLng.isFinite &&
                              rawLng >= -180 &&
                              rawLng <= 180
                          ? rawLng.toDouble()
                          : null;
                      final d = hasLocation && wLat != null && wLng != null
                          ? _d(wLat, wLng).toStringAsFixed(1)
                          : null;
                      final hrs = (w['working_hours'] ?? '').toString();
                      final washId = w['id'].toString();
                      final pinned = _pinnedWashIds.contains(washId);
                      final offer = _washOffers[washId];
                      final contactPhone = (w['contact_phone'] ?? '')
                          .toString()
                          .trim();
                      return InkWell(
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) =>
                                WashDetailView(lang: widget.lang, wash: w),
                          ),
                        ).then((_) => _loadFast()),
                        borderRadius: BorderRadius.circular(18),
                        child: Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.04),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: const Color(0xFFE6F4FA),
                                  border: Border.all(
                                    color: const Color(0xFF00A8E8)
                                        .withValues(alpha: 0.3),
                                    width: 1.5,
                                  ),
                                  image: w['logo_url'] != null
                                      ? DecorationImage(
                                          image: NetworkImage(w['logo_url']),
                                          fit: BoxFit.cover,
                                        )
                                      : null,
                                ),
                                child: w['logo_url'] == null
                                    ? const Icon(
                                        Icons.local_car_wash,
                                        color: Color(0xFF0F2C59),
                                        size: 30,
                                      )
                                    : null,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            w['name'] ?? '',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 16,
                                              color: Color(0xFF0F2C59),
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: pinned
                                              ? 'Sabitlemeyi kaldır'
                                              : 'Sabitle',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: () =>
                                              _togglePinnedWash(washId),
                                          icon: Icon(
                                            pinned
                                                ? Icons.push_pin
                                                : Icons.push_pin_outlined,
                                            color: pinned
                                                ? const Color(0xFF293B8F)
                                                : Colors.blueGrey,
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (pinned)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: const Color(0xFFE9ECFF),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: const Text(
                                          '📌 Sabitlendi',
                                          style: TextStyle(
                                            color: Color(0xFF293B8F),
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    const SizedBox(height: 4),
                                    Row(
                                      children: [
                                        const Icon(
                                          Icons.star,
                                          color: Colors.amber,
                                          size: 16,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          cnt > 0
                                              ? '${w['rating']} ($cnt)'
                                              : tr('new_wash'),
                                          style: const TextStyle(
                                            fontSize: 12.5,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.black87,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        const Icon(
                                          Icons.near_me,
                                          color: Color(0xFF00A8E8),
                                          size: 14,
                                        ),
                                        const SizedBox(width: 3),
                                        if (d != null)
                                          Text(
                                            '$d ${tr('km')}',
                                            style: const TextStyle(
                                              fontSize: 12.5,
                                              color: Colors.blueGrey,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 5),
                                    Row(
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                          decoration: BoxDecoration(
                                            color: isOpen
                                                ? Colors.green.withValues(
                                                    alpha: 0.12,
                                                  )
                                                : Colors.red.withValues(
                                                    alpha: 0.12,
                                                  ),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Text(
                                            isOpen ? tr('open') : tr('closed'),
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.bold,
                                              color: isOpen
                                                  ? Colors.green.shade700
                                                  : Colors.red.shade700,
                                            ),
                                          ),
                                        ),
                                        if (hrs.isNotEmpty) ...[
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              hrs,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: Colors.grey,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '📍 ${w['address'] ?? ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: Colors.blueGrey,
                                      ),
                                    ),
                                    if (offer != null)
                                      Container(
                                        width: double.infinity,
                                        margin: const EdgeInsets.only(top: 7),
                                        padding: const EdgeInsets.all(8),
                                        decoration: BoxDecoration(
                                          gradient: const LinearGradient(
                                            colors: [
                                              Color(0xFFFFF3D6),
                                              Color(0xFFFFFAEE),
                                            ],
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFFFD773),
                                          ),
                                        ),
                                        child: Text(
                                          '🎉 ${offer['title'] ?? ''} • ${offer['body'] ?? ''}',
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF7A4B00),
                                            fontWeight: FontWeight.w700,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (wLat != null || contactPhone.isNotEmpty)
                                Column(
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        IconButton(
                                          tooltip: 'Harita',
                                          visualDensity: VisualDensity.compact,
                                          onPressed:
                                              wLat == null || wLng == null
                                              ? null
                                              : () => launchUrl(
                                                  WaHelper.mapsUri(wLat, wLng),
                                                  mode: LaunchMode
                                                      .externalApplication,
                                                ),
                                          icon: const Icon(
                                            Icons.map_outlined,
                                            color: Color(0xFF00A8E8),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Ara',
                                          visualDensity: VisualDensity.compact,
                                          onPressed: contactPhone.isEmpty
                                              ? null
                                              : () => launchUrl(
                                                  Uri(
                                                    scheme: 'tel',
                                                    path: contactPhone,
                                                  ),
                                                ),
                                          icon: const Icon(
                                            Icons.call_outlined,
                                            color: Colors.green,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const Text(
                                      'Harita  •  Ara',
                                      style: const TextStyle(
                                        fontSize: 10,
                                        color: Colors.blueGrey,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
