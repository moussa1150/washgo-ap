import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lang.dart';
import 'wash_track_tab.dart';
import 'wa_helper.dart';
import 'offline_sync_service.dart';
import 'order_stage_timeline.dart';
import 'car_catalog.dart';
import 'washgo_alerts.dart';

class WashDetailView extends StatefulWidget {
  final String lang;
  final Map<String, dynamic> wash;
  final int initialTab;
  const WashDetailView({
    super.key,
    required this.lang,
    required this.wash,
    this.initialTab = 0,
  });
  @override
  State<WashDetailView> createState() => _WashDetailViewState();
}

class _WashDetailViewState extends State<WashDetailView> {
  final db = Supabase.instance.client;
  final nameCtrl = TextEditingController(),
      phoneCtrl = TextEditingController(),
      plateCtrl = TextEditingController(),
      modelCtrl = TextEditingController(),
      noteCtrl = TextEditingController(),
      addrCtrl = TextEditingController();
  String pCode = '+90',
      carType = 'sedan',
      orderType = 'in_shop',
      savedFullPhone = '',
      savedUpperPlate = '';
  String? selectedTime, selectedSrvName;
  double? pLat, pLng;
  bool loading = false, gpsOk = false;
  Map<String, dynamic>? latestOffer;
  RealtimeChannel? _offersChannel;
  List<Map<String, dynamic>> services = [];
  String tr(String k) => L.t(widget.lang, k);

  @override
  void initState() {
    super.initState();
    final raw = widget.wash['services_json'];
    services = raw is List
        ? raw.map((e) => Map<String, dynamic>.from(e)).toList()
        : [];
    if (services.isNotEmpty) {
      selectedSrvName = services.first['name']?.toString();
    }
    _loadSavedCustomer();
    _loadLatestOffer();
  }

  @override
  void dispose() {
    nameCtrl.dispose();
    phoneCtrl.dispose();
    plateCtrl.dispose();
    modelCtrl.dispose();
    noteCtrl.dispose();
    addrCtrl.dispose();
    final channel = _offersChannel;
    if (channel != null) unawaited(db.removeChannel(channel));
    super.dispose();
  }

  Future<void> _loadLatestOffer() async {
    try {
      final washId = widget.wash['id'].toString();
      final row = await db
          .from('wash_offers')
          .select('id, title, body, created_at')
          .eq('car_wash_id', washId)
          .order('created_at', ascending: false)
          .limit(1)
          .maybeSingle();
      if (mounted && row != null) setState(() => latestOffer = row);
      _offersChannel ??= db
          .channel('wash-detail-offers-$washId')
          .onPostgresChanges(
            event: PostgresChangeEvent.insert,
            schema: 'public',
            table: 'wash_offers',
            filter: PostgresChangeFilter(
              type: PostgresChangeFilterType.eq,
              column: 'car_wash_id',
              value: washId,
            ),
            callback: (payload) {
              if (!mounted) return;
              final offer = Map<String, dynamic>.from(payload.newRecord);
              setState(() => latestOffer = offer);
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

  Future<void> _loadSavedCustomer() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        nameCtrl.text = prefs.getString('user_name') ?? '';
        savedUpperPlate = prefs.getString('user_plate') ?? '';
        plateCtrl.text = savedUpperPlate;
        modelCtrl.text = prefs.getString('user_model') ?? '';
        savedFullPhone = prefs.getString('user_phone') ?? '';
        if (savedFullPhone.startsWith('+90')) {
          pCode = '+90';
          phoneCtrl.text = savedFullPhone.substring(3);
        } else {
          phoneCtrl.text = savedFullPhone;
        }
      });
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
    }
  }

  num _getSrvPrice(Map<String, dynamic>? s) {
    if (s == null) return 0;
    return num.tryParse(
          ((carType == 'suv' ? s['price_suv'] : s['price_sedan']) ?? 0)
              .toString(),
        ) ??
        0;
  }

  Future<void> _getPickupGps() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw StateError('Location services are disabled.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError('Location permission was not granted.');
      }
      final pos = await Geolocator.getCurrentPosition();
      if (!mounted) return;
      setState(() {
        pLat = pos.latitude;
        pLng = pos.longitude;
        gpsOk = true;
      });
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr('gps_ok'))));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _submitOrder() async {
    if (phoneCtrl.text.trim().isEmpty || plateCtrl.text.trim().isEmpty) return;
    if (orderType == 'home_delivery' &&
        (addrCtrl.text.trim().isEmpty || pLat == null || pLng == null)) {
      final message = widget.lang == 'ar'
          ? 'أدخل عنوان الاستلام وحدد موقعه أولاً.'
          : widget.lang == 'tr'
          ? 'Teslim alma adresini girip konumunu belirleyin.'
          : widget.lang == 'fr'
          ? 'Saisissez l’adresse et indiquez sa position.'
          : 'Enter a pickup address and capture its location.';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), backgroundColor: Colors.orange),
      );
      return;
    }
    if (services.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('srv_name')), backgroundColor: Colors.orange),
      );
      return;
    }
    setState(() => loading = true);
    try {
      final fullPh = WaHelper.formatFull(pCode, phoneCtrl.text);
      final upPlate = plateCtrl.text.trim().toUpperCase();
      final selObj = services
          .where((e) => e['name'].toString() == selectedSrvName)
          .toList();
      final srvObj = selObj.isNotEmpty
          ? selObj.first
          : (services.isNotEmpty ? services.first : null);
      final srvName = srvObj?['name']?.toString() ?? '';
      final srvPrice = _getSrvPrice(srvObj);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('user_name', nameCtrl.text.trim());
      await prefs.setString('user_phone', fullPh);
      await prefs.setString('user_plate', upPlate);
      await prefs.setString('user_model', modelCtrl.text.trim());
      await prefs.setString('last_wash_id', widget.wash['id'].toString());
      await prefs.setString(
        'last_wash_name',
        (widget.wash['name'] ?? '').toString(),
      );
      await prefs.setString('last_srv_name', srvName);
      await prefs.setString('last_car_type', carType);
      await prefs.setDouble('last_srv_price', srvPrice.toDouble());

      final auto = widget.wash['auto_accept_orders'] == true;
      final result = await OfflineSyncService.saveOrder(
        customer: {
          'full_name': nameCtrl.text.trim().isEmpty
              ? 'Customer'
              : nameCtrl.text.trim(),
          'phone': fullPh,
          'preferred_language': widget.lang,
          'has_app': true,
        },
        vehicle: {'plate_number': upPlate, 'car_model': modelCtrl.text.trim()},
        order: {
          'car_wash_id': widget.wash['id'],
          'car_type': carType,
          'order_type': orderType,
          'selected_service': srvName,
          'scheduled_time': selectedTime,
          'pickup_address': addrCtrl.text.trim(),
          'pickup_lat': pLat,
          'pickup_lng': pLng,
          'customer_note': noteCtrl.text.trim(),
          'status': auto ? 'confirmed' : 'pending',
          'total_price': srvPrice,
          'total_cash_amount': srvPrice,
        },
      );
      final synced = result.synced;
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
            backgroundColor: synced ? Colors.green : Colors.orange,
          ),
        );
        setState(() {
          selectedTime = null;
          savedFullPhone = fullPh;
          savedUpperPlate = upPlate;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => loading = false);
  }

  Widget _buildBookTab() {
    final isBusy = widget.wash['is_busy'] == true;
    final loyaltyTxt = (widget.wash['loyalty_offer'] ?? '').toString();
    final inShopLbl = widget.lang == 'ar'
        ? 'في المغسلة'
        : widget.lang == 'tr'
        ? 'Dükkanda Yıkama'
        : widget.lang == 'fr'
        ? 'Sur place'
        : 'In Shop';
    final homeLbl = widget.lang == 'ar'
        ? 'استلام من المنزل'
        : widget.lang == 'tr'
        ? 'Adresten Teslim'
        : widget.lang == 'fr'
        ? 'À domicile'
        : 'Home Pickup';
    final fullNameLbl = widget.lang == 'ar'
        ? 'الاسم الكامل'
        : widget.lang == 'tr'
        ? 'Ad Soyad'
        : widget.lang == 'fr'
        ? 'Nom complet'
        : 'Full Name';
    final busyMsg = widget.lang == 'ar'
        ? 'المغسلة مزدحمة حالياً — الحجز متوقف مؤقتاً'
        : widget.lang == 'tr'
        ? 'Şu anda çok yoğunuz — Randevular geçici olarak durduruldu'
        : widget.lang == 'fr'
        ? 'Station complète — Réservations en pause'
        : 'Currently busy — Bookings temporarily paused';

    final selObj = services
        .where((e) => e['name'].toString() == selectedSrvName)
        .toList();
    final currentPrice = _getSrvPrice(
      selObj.isNotEmpty
          ? selObj.first
          : (services.isNotEmpty ? services.first : null),
    );

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (latestOffer != null)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFFFF3D6), Color(0xFFFFFAEE)],
                ),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFFFD773)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '🎉 ${latestOffer!['title'] ?? ''}',
                    style: const TextStyle(
                      color: Color(0xFF7A4B00),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text((latestOffer!['body'] ?? '').toString()),
                ],
              ),
            ),
          if (loyaltyTxt.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFE6F4FA),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF00A8E8)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.star, color: Color(0xFF0F2C59)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      loyaltyTxt,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F2C59),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (isBusy)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.orange),
              ),
              child: Text(
                '⚠️ $busyMsg',
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  color: Colors.orange.shade900,
                ),
              ),
            ),
          TextField(
            controller: plateCtrl,
            textCapitalization: TextCapitalization.characters,
            scrollPadding: const EdgeInsets.only(bottom: 160),
            decoration: InputDecoration(
              labelText: tr('plate'),
              filled: true,
              fillColor: Colors.white,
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
            onSuggestedType: (value) => setState(() => carType = value),
          ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'sedan',
                icon: const Icon(Icons.directions_car),
                label: Text(tr('sedan')),
              ),
              ButtonSegment(
                value: 'suv',
                icon: const Icon(Icons.airport_shuttle),
                label: Text(tr('suv')),
              ),
            ],
            selected: {carType},
            onSelectionChanged: (s) => setState(() => carType = s.first),
          ),
          const SizedBox(height: 14),
          if (services.isNotEmpty)
            DropdownButtonFormField<String>(
              initialValue:
                  services.any((e) => e['name'].toString() == selectedSrvName)
                  ? selectedSrvName
                  : services.first['name'].toString(),
              decoration: InputDecoration(
                labelText: tr('srv_name'),
                prefixIcon: const Icon(
                  Icons.local_car_wash,
                  color: Color(0xFF0F2C59),
                ),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              items: services.map((s) {
                final p = _getSrvPrice(s);
                return DropdownMenuItem<String>(
                  value: s['name'].toString(),
                  child: Text(
                    '${s['name']}  —  $p',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                );
              }).toList(),
              onChanged: (v) => setState(() => selectedSrvName = v),
            ),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                value: 'in_shop',
                icon: const Icon(Icons.store),
                label: Text(inShopLbl),
              ),
              ButtonSegment(
                value: 'home_delivery',
                icon: const Icon(Icons.home),
                label: Text(homeLbl),
              ),
            ],
            selected: {orderType},
            onSelectionChanged: (s) => setState(() => orderType = s.first),
          ),
          if (orderType == 'home_delivery') ...[
            const SizedBox(height: 10),
            TextField(
              controller: addrCtrl,
              scrollPadding: const EdgeInsets.only(bottom: 160),
              decoration: InputDecoration(
                labelText: tr('wash_adr'),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: Icon(gpsOk ? Icons.check_circle : Icons.my_location),
              label: Text(tr('get_gps')),
              onPressed: _getPickupGps,
            ),
          ],
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.access_time, color: Color(0xFF0F2C59)),
            label: Text(
              selectedTime ?? tr('pick_time'),
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                color: Color(0xFF0F2C59),
              ),
            ),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 13),
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: DateTime.now(),
                firstDate: DateTime.now(),
                lastDate: DateTime.now().add(const Duration(days: 30)),
              );
              if (d == null || !mounted) return;
              final t = await showTimePicker(
                context: context,
                initialTime: TimeOfDay.now(),
              );
              if (t != null && mounted) {
                setState(
                  () => selectedTime =
                      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')} ${t.format(context)}',
                );
              }
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: nameCtrl,
            scrollPadding: const EdgeInsets.only(bottom: 160),
            decoration: InputDecoration(
              labelText: fullNameLbl,
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 10),
          WaHelper.phoneRow(
            code: pCode,
            onCodeChanged: (v) => setState(() => pCode = v),
            ctrl: phoneCtrl,
            label: tr('phone'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: noteCtrl,
            maxLines: 3,
            scrollPadding: const EdgeInsets.only(bottom: 160),
            decoration: InputDecoration(
              labelText: 'Müşteri Notu (İsteğe bağlı)',
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: (loading || isBusy) ? null : _submitOrder,
            child: Text(
              '${tr('book')}  ($currentPrice)',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMyOrdersTab() {
    final fullPh = phoneCtrl.text.trim().isNotEmpty
        ? WaHelper.formatFull(pCode, phoneCtrl.text)
        : savedFullPhone;
    final pl = plateCtrl.text.trim().isNotEmpty
        ? plateCtrl.text.trim().toUpperCase()
        : savedUpperPlate;
    if (fullPh.isEmpty && pl.isEmpty) {
      return Center(
        child: Text(
          tr('search_car'),
          style: const TextStyle(color: Colors.blueGrey),
        ),
      );
    }
    return FutureBuilder(
      future: db
          .from('orders')
          .select(
            '*, vehicles(plate_number, car_model), users!orders_customer_id_fkey(full_name, phone)',
          )
          .eq('car_wash_id', widget.wash['id'])
          .order('created_at', ascending: false),
      builder: (c, s) {
        if (s.hasError) {
          return Center(child: Text('Could not load bookings: ${s.error}'));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final all = s.data as List;
        final list = all
            .where(
              (o) =>
                  (fullPh.isNotEmpty &&
                      (o['users']?['phone'] ?? o['customer_phone']) ==
                          fullPh) ||
                  (pl.isNotEmpty &&
                      (o['vehicles']?['plate_number'] ?? o['plate_number']) ==
                          pl),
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
          padding: const EdgeInsets.all(14),
          itemCount: list.length,
          itemBuilder: (ctx, i) {
            final o = list[i], v = o['vehicles'] ?? {};
            final plate = (v['plate_number'] ?? o['plate_number'] ?? '')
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
                : (widget.lang == 'ar'
                      ? 'بانتظار الموافقة'
                      : widget.lang == 'tr'
                      ? 'Onay Bekliyor'
                      : widget.lang == 'fr'
                      ? 'En attente'
                      : 'Pending');
            final stColor = st == 'rejected'
                ? Colors.red
                : (st == 'confirmed' || st == 'ready' || st == 'completed')
                ? Colors.green
                : Colors.orange;
            return Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            '${plate.isEmpty ? '—' : plate} • ${o['selected_service'] ?? ''}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F2C59),
                            ),
                          ),
                        ),
                        Text(
                          '${o['total_price'] ?? 0}',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Colors.green,
                          ),
                        ),
                      ],
                    ),
                    if (o['scheduled_time'] != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '🕒 ${o['scheduled_time']}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: Color(0xFF0077B6),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '🏪 ${widget.wash['name'] ?? ''}',
                        style: const TextStyle(
                          color: Colors.blueGrey,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      stLabel,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: stColor,
                      ),
                    ),
                    OrderStageTimeline(order: o, lang: widget.lang),
                    if (o['loyalty_reward_applied'] == true)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          tr('loyalty_reward_used'),
                          style: const TextStyle(
                            color: Colors.green,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    if (st == 'rejected' &&
                        (o['reject_reason'] ?? '').toString().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${tr('rej_reason')}: ${o['reject_reason']}',
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12.5,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cnt = (widget.wash['rating_count'] ?? 0) as int;
    final myBookingsLbl = widget.lang == 'ar'
        ? 'حجوزاتي'
        : widget.lang == 'tr'
        ? 'Randevularım'
        : widget.lang == 'fr'
        ? 'Mes Réservations'
        : 'My Bookings';
    final curPhone = phoneCtrl.text.trim().isNotEmpty
        ? WaHelper.formatFull(pCode, phoneCtrl.text)
        : savedFullPhone;
    final curPlate = plateCtrl.text.trim().isNotEmpty
        ? plateCtrl.text.trim().toUpperCase()
        : savedUpperPlate;
    return DefaultTabController(
      length: 3,
      initialIndex: widget.initialTab,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            '${widget.wash['name'] ?? ''} ${cnt > 0 ? '⭐ ${widget.wash['rating']} ($cnt)' : ''}',
          ),
          actions: [
            TextButton.icon(
              onPressed: widget.wash['lat'] is num && widget.wash['lng'] is num
                  ? () => launchUrl(
                      WaHelper.mapsUri(
                        (widget.wash['lat'] as num).toDouble(),
                        (widget.wash['lng'] as num).toDouble(),
                      ),
                      mode: LaunchMode.externalApplication,
                    )
                  : null,
              icon: const Icon(Icons.map_outlined),
              label: const Text('Harita'),
            ),
            TextButton.icon(
              onPressed:
                  (widget.wash['contact_phone'] ?? '')
                      .toString()
                      .trim()
                      .isNotEmpty
                  ? () => launchUrl(
                      Uri(
                        scheme: 'tel',
                        path: widget.wash['contact_phone'].toString(),
                      ),
                    )
                  : null,
              icon: const Icon(Icons.call_outlined),
              label: const Text('Ara'),
            ),
          ],
          bottom: TabBar(
            tabs: [
              Tab(text: tr('book')),
              Tab(text: myBookingsLbl),
              Tab(text: tr('track_tab')),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _buildBookTab(),
            _buildMyOrdersTab(),
            WashTrackTab(
              lang: widget.lang,
              washId: widget.wash['id'].toString(),
              washName: (widget.wash['name'] ?? '').toString(),
              savedPhone: curPhone,
              savedPlate: curPlate,
            ),
          ],
        ),
      ),
    );
  }
}
