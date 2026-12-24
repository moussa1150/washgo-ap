import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:image_picker/image_picker.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import 'lang.dart';
import 'owner_settings.dart';
import 'owner_reports.dart';
import 'owner_offers.dart';
import 'owner_complaints.dart';
import 'wa_helper.dart';
import 'offline_sync_service.dart';
import 'order_stage_timeline.dart';

class OwnerView extends StatefulWidget {
  final String lang, washId;
  final bool isStaff;
  const OwnerView({
    super.key,
    required this.lang,
    required this.washId,
    this.isStaff = false,
  });
  @override
  State<OwnerView> createState() => _OwnerViewState();
}

class _OwnerViewState extends State<OwnerView> {
  final db = Supabase.instance.client;
  final pCtrl = TextEditingController(),
      mCtrl = TextEditingController(),
      phCtrl = TextEditingController(),
      nCtrl = TextEditingController(),
      noteCtrl = TextEditingController();
  String pCode = '+90', carType = 'sedan', washName = '';
  bool saving = false, loaded = false;
  String? loadError;
  Timer? _lookupTimer;
  Timer? _elapsedTimer;
  final ValueNotifier<int> _elapsedRevision = ValueNotifier(0);
  int _lookupRevision = 0;
  Map<String, dynamic>? foundCar, selectedSrv;
  List<Map<String, dynamic>> services = [];
  Map<String, dynamic> perms = {
    'reg': true,
    'ord': true,
    'prices': true,
    'rep': true,
    'offers': true,
    'complaints': true,
  };
  String tr(String k) => L.t(widget.lang, k);

  void _showDatabaseError(Object error) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('$error'), backgroundColor: Colors.red),
    );
  }

  Future<void> _runDatabaseAction(Future<void> Function() action) async {
    try {
      await action();
    } catch (error) {
      _showDatabaseError(error);
    }
  }

  @override
  void initState() {
    super.initState();
    phCtrl.addListener(_schedulePhoneLookup);
    _elapsedTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _elapsedRevision.value++,
    );
    _loadWash();
  }

  @override
  void dispose() {
    _lookupTimer?.cancel();
    _elapsedTimer?.cancel();
    _elapsedRevision.dispose();
    pCtrl.dispose();
    mCtrl.dispose();
    phCtrl.dispose();
    nCtrl.dispose();
    noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadWash() async {
    if (mounted) {
      setState(() {
        loaded = false;
        loadError = null;
      });
    }
    try {
      final res = await db
          .from('car_washes')
          .select('name, services_json, staff_perms')
          .eq('id', widget.washId)
          .maybeSingle();
      if (res == null) throw StateError('Car wash was not found.');
      final raw = res['services_json'], pRaw = res['staff_perms'];
      if (!mounted) return;
      setState(() {
        washName = (res['name'] ?? '').toString();
        services = raw is List
            ? raw.whereType<Map>().map(Map<String, dynamic>.from).toList()
            : [];
        selectedSrv = services.isEmpty ? null : services.first;
        if (widget.isStaff && pRaw is Map) {
          perms = Map<String, dynamic>.from(pRaw);
        }
        loaded = true;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        loadError = error.toString();
        loaded = true;
      });
    }
  }

  void _schedulePhoneLookup() {
    _lookupTimer?.cancel();
    final revision = ++_lookupRevision;
    final value = phCtrl.text;
    if (value.trim().length < 7) return;
    _lookupTimer = Timer(
      const Duration(milliseconds: 350),
      () => _lookupPhone(value, revision),
    );
  }

  void _schedulePlateLookup(String value) {
    _lookupTimer?.cancel();
    final revision = ++_lookupRevision;
    if (value.trim().length < 4) return;
    _lookupTimer = Timer(
      const Duration(milliseconds: 350),
      () => _lookupPlate(value, revision),
    );
  }

  Future<void> _lookupPlate(String v, int revision) async {
    if (v.trim().length < 4) return;
    try {
      final res = await db
          .from('vehicles')
          .select(
            '*, users(id, full_name, phone, loyalty_points, preferred_language, has_app)',
          )
          .eq('plate_number', v.trim().toUpperCase())
          .maybeSingle();
      if (revision != _lookupRevision) return;
      if (res != null && mounted) {
        setState(() {
          foundCar = res;
          mCtrl.text = res['car_model'] ?? '';
          nCtrl.text = res['users']?['full_name'] ?? '';
          noteCtrl.text = res['permanent_notes'] ?? '';
        });
      } else if (mounted) {
        setState(() => foundCar = null);
      }
    } catch (_) {
      if (revision == _lookupRevision && mounted) {
        setState(() => foundCar = null);
      }
    }
  }

  Future<void> _lookupPhone(String v, int revision) async {
    if (v.trim().length < 7) return;
    try {
      final full = WaHelper.formatFull(pCode, v);
      final res = await db
          .from('vehicles')
          .select('*, users!inner(*)')
          .eq('users.phone', full)
          .limit(1)
          .maybeSingle();
      if (revision != _lookupRevision || !mounted) return;
      setState(() {
        foundCar = res;
        if (res != null) {
          pCtrl.text = (res['plate_number'] ?? '').toString();
          mCtrl.text = (res['car_model'] ?? '').toString();
          nCtrl.text = (res['users']?['full_name'] ?? '').toString();
          noteCtrl.text = (res['permanent_notes'] ?? '').toString();
        }
      });
    } catch (_) {
      if (revision == _lookupRevision && mounted) {
        setState(() => foundCar = null);
      }
    }
  }

  Future<void> _addWalkIn() async {
    if (pCtrl.text.isEmpty || selectedSrv == null) return;
    setState(() => saving = true);
    try {
      String? uid = foundCar?['owner_id'];
      final fullPh = phCtrl.text.trim().isNotEmpty
          ? WaHelper.formatFull(pCode, phCtrl.text)
          : null;
      final noteTxt = noteCtrl.text.trim();
      final price =
          num.tryParse(
            ((carType == 'suv'
                        ? selectedSrv!['price_suv']
                        : selectedSrv!['price_sedan']) ??
                    0)
                .toString(),
          ) ??
          0;
      final Map<String, dynamic>? customer = uid != null || fullPh != null
          ? {
              if (uid != null) 'id': uid,
              if (fullPh != null) 'phone': fullPh,
              'full_name': nCtrl.text.trim().isEmpty
                  ? 'Customer'
                  : nCtrl.text.trim(),
              'preferred_language': widget.lang,
              'has_app': false,
              'registered_by_wash_id': widget.washId,
            }
          : null;
      final result = await OfflineSyncService.saveOrder(
        customer: customer,
        vehicle: {
          'plate_number': pCtrl.text.trim().toUpperCase(),
          'owner_id': uid,
          'car_model': mCtrl.text.trim(),
          'registered_by_wash_id': widget.washId,
          if (noteTxt.isNotEmpty) 'permanent_notes': noteTxt,
        },
        order: {
          'car_wash_id': widget.washId,
          'customer_id': uid,
          'car_type': carType,
          'order_type': 'in_shop',
          'selected_service': selectedSrv!['name'],
          'car_notes': noteTxt,
          'status': 'confirmed',
          'total_price': price,
          'total_cash_amount': price,
        },
      );
      final synced = result.synced;
      if (mounted) {
        final message = synced
            ? tr('booked')
            : widget.lang == 'ar'
            ? 'حُفظ الطلب محلياً وسيُزامن عند عودة الاتصال'
            : widget.lang == 'tr'
            ? 'Sipariş çevrimdışı kaydedildi; bağlantı kurulunca eşitlenecek.'
            : widget.lang == 'fr'
            ? 'Commande enregistrée hors ligne ; synchronisation dès le retour du réseau.'
            : 'Order saved offline; it will sync when connected.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            backgroundColor: synced ? Colors.green : Colors.orange,
          ),
        );
        pCtrl.clear();
        mCtrl.clear();
        phCtrl.clear();
        nCtrl.clear();
        noteCtrl.clear();
        setState(() => foundCar = null);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
    if (mounted) setState(() => saving = false);
  }

  Future<void> _completeWithPayment(Map<String, dynamic> o) async {
    final cashLbl = widget.lang == 'ar'
        ? 'نقداً (كاش)'
        : widget.lang == 'tr'
        ? 'Nakit Ödeme'
        : widget.lang == 'fr'
        ? 'Espèces (Cash)'
        : 'Cash';
    final cardLbl = widget.lang == 'ar'
        ? 'بطاقة / تحويل'
        : widget.lang == 'tr'
        ? 'Kredi Kartı / IBAN'
        : widget.lang == 'fr'
        ? 'Carte / Virement'
        : 'Card / Transfer';
    final titleLbl = widget.lang == 'ar'
        ? 'اختر طريقة الدفع'
        : widget.lang == 'tr'
        ? 'Ödeme Yöntemi Seçin'
        : widget.lang == 'fr'
        ? 'Mode de paiement'
        : 'Payment Method';

    final method = await showDialog<String>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(titleLbl, textAlign: TextAlign.center),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedButton.icon(
              icon: const Icon(Icons.payments),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => Navigator.pop(dCtx, 'cash'),
              label: Text(
                cashLbl,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              icon: const Icon(Icons.credit_card),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0F2C59),
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              onPressed: () => Navigator.pop(dCtx, 'card'),
              label: Text(
                cardLbl,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    if (method == null) return;
    await _runDatabaseAction(() async {
      await db
          .from('orders')
          .update({'status': 'completed', 'payment_method': method})
          .eq('id', o['id']);
      if (mounted) setState(() {});
    });
  }

  Future<void> _deleteOrCancelOrder(Map<String, dynamic> o) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(tr('cancel_ord')),
        content: Text(tr('no_show')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('No'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(dCtx, true),
            child: Text(tr('cancel_ord')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await _runDatabaseAction(() async {
      await db.from('orders').delete().eq('id', o['id']);
      if (mounted) setState(() {});
    });
  }

  Future<void> _uploadPhoto(String orderId, String col) async {
    if (!{'photo_before_url', 'photo_after_url'}.contains(col)) {
      throw ArgumentError.value(col, 'col', 'Unsupported order photo field.');
    }
    try {
      final img = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 55,
      );
      if (img == null) return;
      final extension = img.name.split('.').last.toLowerCase();
      if (!{'jpg', 'jpeg'}.contains(extension) ||
          (img.mimeType != null && img.mimeType != 'image/jpeg')) {
        throw const FormatException('Camera photo must be JPEG.');
      }
      if (await img.length() > 5 * 1024 * 1024) {
        throw const FormatException('Image must be 5 MB or smaller.');
      }
      final fn = '${orderId}_$col.jpg';
      await db.storage
          .from('car_images')
          .uploadBinary(
            fn,
            await img.readAsBytes(),
            fileOptions: const FileOptions(
              upsert: true,
              contentType: 'image/jpeg',
            ),
          );
      await db.from('orders').update({col: fn}).eq('id', orderId);
      if (mounted) {
        setState(() {});
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr('photo_ok'))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _rejectDialog(Map<String, dynamic> o) {
    final rCtrl = TextEditingController();
    final u = o['users'] ?? {}, v = o['vehicles'] ?? {};
    showDialog(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: Text(tr('rej_reason')),
        content: TextField(controller: rCtrl),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () async {
              final reason = rCtrl.text.trim();
              try {
                await db
                    .from('orders')
                    .update({'status': 'rejected', 'reject_reason': reason})
                    .eq('id', o['id']);
              } catch (error) {
                _showDatabaseError(error);
                return;
              }
              if (dCtx.mounted) Navigator.pop(dCtx);
              if (!mounted) return;
              setState(() {});
              final ph = (u['phone'] ?? '').toString().replaceAll(
                RegExp(r'[^0-9]'),
                '',
              );
              if (ph.isNotEmpty) {
                final msg =
                    'WashGo ($washName): ${v['plate_number'] ?? ''} ❌ $reason';
                await WaHelper.sendRawWhatsApp(
                  phone: ph,
                  text: msg,
                  context: context,
                );
              }
            },
            child: Text(tr('reject')),
          ),
        ],
      ),
    );
  }

  Widget _buildRegisterTab() {
    final noteLbl = widget.lang == 'ar'
        ? 'ملاحظات السيارة (تُحفظ تلقائياً للزيارات القادمة)'
        : widget.lang == 'tr'
        ? 'Araç Notu (Sonraki gelişlerde otomatik görünür)'
        : widget.lang == 'fr'
        ? 'Notes véhicule (permanentes)'
        : 'Car Notes (Saved for future visits)';
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 10,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: pCtrl,
                onChanged: _schedulePlateLookup,
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  labelText: tr('plate'),
                  prefixIcon: const Icon(
                    Icons.directions_car,
                    color: Color(0xFF0F2C59),
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              WaHelper.phoneRow(
                code: pCode,
                onCodeChanged: (v) => setState(() => pCode = v),
                ctrl: phCtrl,
                label: tr('phone'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nCtrl,
                decoration: InputDecoration(
                  labelText: tr('cust_name'),
                  prefixIcon: const Icon(Icons.person_outline),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: mCtrl,
                decoration: InputDecoration(
                  labelText: tr('model'),
                  prefixIcon: const Icon(Icons.car_repair),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: InputDecoration(
                  labelText: noteLbl,
                  prefixIcon: const Icon(
                    Icons.sticky_note_2_outlined,
                    color: Colors.orange,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'sedan', label: Text(tr('sedan'))),
                  ButtonSegment(value: 'suv', label: Text(tr('suv'))),
                ],
                selected: {carType},
                onSelectionChanged: (s) => setState(() => carType = s.first),
              ),
              const SizedBox(height: 14),
              if (services.isNotEmpty)
                DropdownButtonFormField<Map<String, dynamic>>(
                  initialValue: selectedSrv,
                  decoration: InputDecoration(
                    labelText: tr('srv_name'),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  items: services
                      .map(
                        (s) => DropdownMenuItem(
                          value: s,
                          child: Text(
                            '${s['name']} (${carType == 'suv' ? s['price_suv'] : s['price_sedan']})',
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => selectedSrv = v),
                ),
              const SizedBox(height: 18),
              ElevatedButton.icon(
                icon: const Icon(Icons.add_circle_outline),
                onPressed: saving ? null : _addWalkIn,
                label: Text(
                  tr('add_car'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildOrderCard(Map<String, dynamic> o) {
    final v = o['vehicles'] ?? {}, u = o['users'] ?? {};
    final plate = (v['plate_number'] ?? o['plate_number'] ?? '')
        .toString()
        .trim();
    final model = (v['car_model'] ?? o['car_model'] ?? '').toString().trim();
    final customerName = (u['full_name'] ?? o['customer_name'] ?? '')
        .toString()
        .trim();
    final customerPhone = (u['phone'] ?? o['customer_phone'] ?? '')
        .toString()
        .trim();
    final st = o['status'] ?? 'pending',
        isHome = o['order_type'] == 'home_delivery';
    final note = (o['car_notes'] ?? v['permanent_notes'] ?? '')
        .toString()
        .trim();
    final stColor = st == 'pending' || st == 'waiting'
        ? Colors.orange
        : st == 'washing'
        ? const Color(0xFF00A8E8)
        : st == 'ready'
        ? Colors.green
        : const Color(0xFF0F2C59);
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F2C59),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  plate.isEmpty ? '—' : plate,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    letterSpacing: 1,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${model.isEmpty ? (widget.lang == 'tr' ? 'Araç' : 'Vehicle') : model} (${o['car_type'] ?? ''})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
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
                  color: stColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  st == 'waiting' ? tr('st_waiting') : st.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: stColor,
                  ),
                ),
              ),
            ],
          ),
          const Divider(height: 18),
          Text(
            '🧼 ${o['selected_service'] ?? ''}  •  💰 ${o['total_price'] ?? 0}',
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          if (note.isNotEmpty)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.amber.shade50,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.amber.shade300),
              ),
              child: Text(
                '📝 $note',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: Colors.orange.shade900,
                ),
              ),
            ),
          if (o['scheduled_time'] != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                '🕒 ${o['scheduled_time']}',
                style: const TextStyle(
                  color: Color(0xFF0077B6),
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '👤 ${customerName.isEmpty ? (widget.lang == 'tr' ? 'Müşteri' : 'Customer') : customerName}  |  📞 ${customerPhone.isEmpty ? '—' : customerPhone}',
              style: const TextStyle(color: Colors.blueGrey, fontSize: 13),
            ),
          ),
          OrderStageTimeline(order: o, lang: widget.lang),
          if (st == 'washing')
            ValueListenableBuilder<int>(
              valueListenable: _elapsedRevision,
              builder: (context, _, _) => _elapsedWashLabel(o),
            ),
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
          if (isHome)
            Row(
              children: [
                Expanded(
                  child: Text(
                    '🏠 ${o['pickup_address'] ?? ''}',
                    style: const TextStyle(
                      color: Colors.deepOrange,
                      fontSize: 13,
                    ),
                  ),
                ),
                if (o['pickup_lat'] != null)
                  IconButton(
                    icon: const Icon(Icons.map, color: Color(0xFF00A8E8)),
                    onPressed: () {
                      launchUrl(
                        WaHelper.mapsUri(
                          (o['pickup_lat'] as num).toDouble(),
                          (o['pickup_lng'] as num).toDouble(),
                        ),
                        mode: LaunchMode.externalApplication,
                      );
                    },
                  ),
              ],
            ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (st == 'waiting')
                ElevatedButton.icon(
                  icon: const Icon(Icons.local_car_wash, size: 18),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00A8E8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _runDatabaseAction(() async {
                    await db
                        .from('orders')
                        .update({'status': 'washing'})
                        .eq('id', o['id']);
                    if (mounted) setState(() {});
                  }),
                  label: Text(tr('start_w')),
                ),
              if (st == 'pending') ...[
                ElevatedButton.icon(
                  icon: const Icon(Icons.check, size: 18),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _runDatabaseAction(() async {
                    await db
                        .from('orders')
                        .update({'status': 'confirmed'})
                        .eq('id', o['id']);
                    if (!mounted) return;
                    setState(() {});
                    final ph = customerPhone.replaceAll(RegExp(r'[^0-9]'), '');
                    if (ph.isNotEmpty) {
                      final msg =
                          'WashGo ($washName): $plate ✅ ${o['scheduled_time'] ?? ''}';
                      await WaHelper.sendRawWhatsApp(
                        phone: ph,
                        text: msg,
                        context: context,
                      );
                    }
                  }),
                  label: Text(tr('accept')),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.close, size: 18),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _rejectDialog(o),
                  label: Text(tr('reject')),
                ),
              ],
              if (st == 'confirmed') ...[
                ElevatedButton.icon(
                  icon: const Icon(Icons.local_car_wash, size: 18),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00A8E8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _runDatabaseAction(() async {
                    await db
                        .from('orders')
                        .update({'status': 'washing'})
                        .eq('id', o['id']);
                    if (mounted) setState(() {});
                  }),
                  label: Text(tr('start_w')),
                ),
                OutlinedButton.icon(
                  icon: const Icon(
                    Icons.delete_outline,
                    color: Colors.red,
                    size: 18,
                  ),
                  style: OutlinedButton.styleFrom(
                    side: const BorderSide(color: Colors.red),
                  ),
                  onPressed: () => _deleteOrCancelOrder(o),
                  label: Text(
                    tr('cancel_ord'),
                    style: const TextStyle(color: Colors.red),
                  ),
                ),
              ],
              if (st == 'washing' || st == 'ready') ...[
                OutlinedButton.icon(
                  icon: Icon(
                    o['photo_before_url'] != null
                        ? Icons.check_circle
                        : Icons.camera_alt,
                    size: 17,
                  ),
                  label: Text(tr('pic_before')),
                  onPressed: () => _uploadPhoto(o['id'], 'photo_before_url'),
                ),
                OutlinedButton.icon(
                  icon: Icon(
                    o['photo_after_url'] != null
                        ? Icons.check_circle
                        : Icons.camera_alt,
                    size: 17,
                  ),
                  label: Text(tr('pic_after')),
                  onPressed: () => _uploadPhoto(o['id'], 'photo_after_url'),
                ),
              ],
              if (st == 'washing')
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.green,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _runDatabaseAction(() async {
                    await db
                        .from('orders')
                        .update({'status': 'ready'})
                        .eq('id', o['id']);
                    if (!mounted) return;
                    setState(() {});
                    final ph = customerPhone.replaceAll(RegExp(r'[^0-9]'), '');
                    if (ph.isNotEmpty) {
                      final msg = 'WashGo ($washName): $plate ✅';
                      await WaHelper.sendRawWhatsApp(
                        phone: ph,
                        text: msg,
                        context: context,
                      );
                    }
                  }),
                  child: Text(tr('ready_w')),
                ),
              if (st == 'ready')
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0F2C59),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => _completeWithPayment(o),
                  child: Text(tr('done_w')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _elapsedWashLabel(Map<String, dynamic> order) {
    final startedAt = DateTime.tryParse(
      (order['started_at'] ??
              order['washing_started_at'] ??
              order['washing_at'] ??
              '')
          .toString(),
    );
    if (startedAt == null) return const SizedBox.shrink();
    final elapsed = DateTime.now().difference(startedAt.toLocal());
    final minutes = elapsed.inMinutes < 0 ? 0 : elapsed.inMinutes;
    final text = widget.lang == 'tr'
        ? 'Yıkama süresi: $minutes dk'
        : widget.lang == 'ar'
        ? 'مدة الغسيل: $minutes دقيقة'
        : widget.lang == 'fr'
        ? 'Durée du lavage : $minutes min'
        : 'Wash duration: $minutes min';
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        '⏱ $text',
        style: const TextStyle(
          color: Color(0xFF0077B6),
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _buildAppointmentsTab() {
    return FutureBuilder(
      future: db
          .from('orders')
          .select(
            '*, vehicles(plate_number, car_model, permanent_notes), users!orders_customer_id_fkey(full_name, phone, preferred_language, has_app)',
          )
          .eq('car_wash_id', widget.washId)
          .not('scheduled_time', 'is', null)
          .inFilter('status', ['pending', 'waiting', 'confirmed'])
          .order('created_at', ascending: false),
      builder: (c, s) {
        if (s.hasError) {
          return Center(child: Text('Could not load appointments: ${s.error}'));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final orders = s.data as List;
        if (orders.isEmpty) {
          return Center(
            child: Text(
              tr('no_orders'),
              style: const TextStyle(color: Colors.blueGrey, fontSize: 16),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: orders.length,
          itemBuilder: (ctx, i) =>
              _buildOrderCard(Map<String, dynamic>.from(orders[i])),
        );
      },
    );
  }

  Widget _buildOrdersTab() {
    return FutureBuilder(
      future: db
          .from('orders')
          .select(
            '*, vehicles(plate_number, car_model, permanent_notes), users!orders_customer_id_fkey(full_name, phone, preferred_language, has_app)',
          )
          .eq('car_wash_id', widget.washId)
          .not('status', 'in', '("completed","rejected")')
          .order('created_at', ascending: false),
      builder: (c, s) {
        if (s.hasError) {
          return Center(child: Text('Could not load orders: ${s.error}'));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final all = s.data as List;
        final orders = all
            .where(
              (o) =>
                  o['scheduled_time'] == null ||
                  o['status'] == 'waiting' ||
                  o['status'] == 'washing' ||
                  o['status'] == 'ready',
            )
            .toList();
        if (orders.isEmpty) {
          return Center(
            child: Text(
              tr('no_orders'),
              style: const TextStyle(color: Colors.blueGrey, fontSize: 16),
            ),
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.all(14),
          itemCount: orders.length,
          itemBuilder: (ctx, i) =>
              _buildOrderCard(Map<String, dynamic>.from(orders[i])),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!loaded) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (loadError != null) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Could not load car wash: $loadError'),
              const SizedBox(height: 12),
              ElevatedButton(onPressed: _loadWash, child: Text(tr('retry'))),
            ],
          ),
        ),
      );
    }
    final tabs = <Tab>[], views = <Widget>[];
    if (perms['reg'] == true) {
      tabs.add(Tab(text: tr('t_reg')));
      views.add(_buildRegisterTab());
    }
    if (perms['ord'] == true) {
      tabs.add(Tab(text: tr('t_apt')));
      views.add(_buildAppointmentsTab());
      tabs.add(Tab(text: tr('t_ord')));
      views.add(_buildOrdersTab());
    }
    if (perms['rep'] == true) {
      tabs.add(Tab(text: tr('t_rep')));
      views.add(OwnerReportsTab(lang: widget.lang, washId: widget.washId));
    }
    if (perms['offers'] == true) {
      tabs.add(Tab(text: tr('t_off')));
      views.add(OwnerOffersTab(lang: widget.lang, washId: widget.washId));
    }
    if (perms['complaints'] == true) {
      tabs.add(Tab(text: tr('t_cmp')));
      views.add(OwnerComplaintsTab(lang: widget.lang, washId: widget.washId));
    }

    return DefaultTabController(
      length: tabs.length,
      child: Scaffold(
        appBar: AppBar(
          title: Text(washName.isEmpty ? tr('owner') : washName),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              onPressed: () => setState(() {}),
            ),
            if (!widget.isStaff)
              IconButton(
                icon: const Icon(Icons.settings),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => OwnerSettingsTab(
                      lang: widget.lang,
                      washId: widget.washId,
                    ),
                  ),
                ),
              ),
          ],
          bottom: TabBar(isScrollable: true, tabs: tabs),
        ),
        body: Column(
          children: [
            OfflineSyncBanner(lang: widget.lang),
            Expanded(child: TabBarView(children: views)),
          ],
        ),
      ),
    );
  }
}
