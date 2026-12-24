import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'lang.dart';
import 'offline_sync_service.dart';
import 'wa_helper.dart';

class OwnerReportsTab extends StatefulWidget {
  final String lang, washId;
  const OwnerReportsTab({super.key, required this.lang, required this.washId});
  @override
  State<OwnerReportsTab> createState() => _OwnerReportsTabState();
}

class _OwnerReportsTabState extends State<OwnerReportsTab> {
  final db = Supabase.instance.client;
  final _reportSearchCtrl = TextEditingController();
  String period = 'day';
  String _reportSection = 'washed';
  late Future<Map<String, dynamic>> _financeFuture;
  String tr(String k) => L.t(widget.lang, k);

  @override
  void initState() {
    super.initState();
    _financeFuture = _loadFinance();
  }

  void _reloadFinance() {
    setState(() => _financeFuture = _loadFinance());
  }

  @override
  void dispose() {
    _reportSearchCtrl.dispose();
    super.dispose();
  }

  String _txt(String ar, String tr, String fr, String en) {
    if (widget.lang == 'ar') return ar;
    if (widget.lang == 'tr') return tr;
    if (widget.lang == 'fr') return fr;
    return en;
  }

  DateTime _startDate() {
    final now = DateTime.now();
    if (period == 'day') return DateTime(now.year, now.month, now.day);
    if (period == 'week') return now.subtract(const Duration(days: 7));
    if (period == 'month') return DateTime(now.year, now.month, 1);
    return DateTime(now.year, 1, 1);
  }

  Future<Map<String, dynamic>> _loadFinance() async {
    try {
      final ords = await db
          .from('orders')
          .select(
            '*, vehicles(plate_number, car_model), users!orders_customer_id_fkey(full_name, phone), car_washes(loyalty_target)',
          )
          .eq('car_wash_id', widget.washId)
          .eq('status', 'completed')
          .order('created_at', ascending: false);
      final exps = await db
          .from('shop_expenses')
          .select()
          .eq('car_wash_id', widget.washId)
          .order('created_at', ascending: false);
      final closeDate = _dateKey(DateTime.now());
      final closing = await db
          .from('daily_closings')
          .select(
            'id, close_date, cars_count, total_amount, orders_snapshot, created_at',
          )
          .eq('car_wash_id', widget.washId)
          .eq('close_date', closeDate)
          .maybeSingle();
      final orders = List<Map<String, dynamic>>.from(ords);
      final expenses = List<Map<String, dynamic>>.from(exps);
      await OfflineSyncService.cacheList(
        'reports_${widget.washId}_orders',
        orders,
      );
      await OfflineSyncService.cacheList(
        'reports_${widget.washId}_expenses',
        expenses,
      );
      await OfflineSyncService.cacheList(
        'reports_${widget.washId}_closing',
        closing == null ? [] : [Map<String, dynamic>.from(closing)],
      );
      return {'orders': orders, 'expenses': expenses, 'closing': closing};
    } catch (error) {
      if (!OfflineSyncService.isNetworkFailure(error) &&
          !await OfflineSyncService.isOffline()) {
        rethrow;
      }
      final orders = OfflineSyncService.readCachedList(
        'reports_${widget.washId}_orders',
      );
      final expenses = OfflineSyncService.readCachedList(
        'reports_${widget.washId}_expenses',
      );
      final closings = OfflineSyncService.readCachedList(
        'reports_${widget.washId}_closing',
      );
      if (orders == null || expenses == null) rethrow;
      return {
        'orders': orders,
        'expenses': expenses,
        'closing': closings == null || closings.isEmpty ? null : closings.first,
      };
    }
  }

  String _dateKey(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  void _showOrderProfile(
    Map<String, dynamic> order,
    List<Map<String, dynamic>> history,
  ) {
    final vehicle = order['vehicles'] is Map
        ? Map<String, dynamic>.from(order['vehicles'] as Map)
        : <String, dynamic>{};
    final customer = order['users'] is Map
        ? Map<String, dynamic>.from(order['users'] as Map)
        : <String, dynamic>{};
    final plate = (vehicle['plate_number'] ?? '').toString().toUpperCase();
    final phone = (customer['phone'] ?? '').toString();
    final visits =
        history.where((visit) {
          final visitVehicle = visit['vehicles'] is Map
              ? visit['vehicles'] as Map
              : const {};
          final visitCustomer = visit['users'] is Map
              ? visit['users'] as Map
              : const {};
          return (plate.isNotEmpty &&
                  (visitVehicle['plate_number'] ?? '')
                          .toString()
                          .toUpperCase() ==
                      plate) ||
              (phone.isNotEmpty && visitCustomer['phone'] == phone);
        }).toList()..sort(
          (a, b) => (a['created_at'] ?? '').toString().compareTo(
            (b['created_at'] ?? '').toString(),
          ),
        );
    final totalPaid = visits
        .where((visit) => visit['is_paid'] != false)
        .fold<double>(
          0,
          (sum, visit) =>
              sum + (double.tryParse('${visit['total_price'] ?? 0}') ?? 0),
        );
    final debt = visits
        .where((visit) => visit['is_paid'] == false)
        .fold<double>(
          0,
          (sum, visit) =>
              sum + (double.tryParse('${visit['total_price'] ?? 0}') ?? 0),
        );
    final earned = visits
        .where((visit) => visit['loyalty_wash_earned'] == true)
        .length;
    final redeemed = visits
        .where((visit) => visit['loyalty_reward_applied'] == true)
        .length;
    final target =
        (order['car_washes']?['loyalty_target'] as num?)?.toInt() ?? 5;
    final points = (earned - redeemed * target).clamp(0, target);
    showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Plaka ve Müşteri Detaylı Raporu'),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Plaka: $plate • ${vehicle['car_model'] ?? '—'}'),
                Text('Müşteri: ${customer['full_name'] ?? '—'} • $phone'),
                Text(
                  'Toplam ziyaret: ${visits.length} • Ödenen: ${totalPaid.toStringAsFixed(2)} TRY',
                ),
                Text('Ödenmemiş borç: ${debt.toStringAsFixed(2)} TRY'),
                Text('Plaka sadakati: $points / $target'),
                const Divider(),
                for (final visit in visits)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(
                      '${visit['selected_service'] ?? '—'} • ${visit['total_price'] ?? 0} TRY • ${visit['payment_method'] ?? '—'}',
                    ),
                    subtitle: Text(
                      '${visit['created_at'] ?? ''}\n'
                      'Bekleme ${_time(visit['waiting_at'])} · '
                      'Yıkama ${_time(visit['started_at'])} · '
                      'Hazır ${_time(visit['ready_at'])} · '
                      'Teslim ${_time(visit['completed_at'])}',
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Kapat'),
          ),
        ],
      ),
    );
  }

  String _time(Object? raw) {
    final date = DateTime.tryParse((raw ?? '').toString())?.toLocal();
    if (date == null) return '—';
    return '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _collectDebt(Map<String, dynamic> order) async {
    final method = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tahsilat Yöntemi'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'cash'),
            child: const Text('Nakit'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'card'),
            child: const Text('Kart'),
          ),
        ],
      ),
    );
    if (method == null) return;
    try {
      await db
          .from('orders')
          .update({'payment_method': method, 'is_paid': true})
          .eq('id', order['id'])
          .eq('is_paid', false);
      if (mounted) _reloadFinance();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('$error'), backgroundColor: Colors.red),
        );
      }
    }
  }

  Future<void> _closeDayDialog({
    required DateTime dayStart,
    required int count,
    required double cash,
    required double card,
    required double expenses,
    required double netCash,
  }) async {
    final dayEnd = DateTime(dayStart.year, dayStart.month, dayStart.day + 1);
    var saving = false;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(tr('close_day')),
          content: Text(
            '${tr('washed_cnt')}: $count\n'
            '💵 Nakit: ${cash.toStringAsFixed(2)} TRY\n'
            '💳 Kart: ${card.toStringAsFixed(2)} TRY\n'
            '📉 Gider: ${expenses.toStringAsFixed(2)} TRY\n'
            '✅ Net: ${netCash.toStringAsFixed(2)} TRY',
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext),
              child: Text(_txt('إلغاء', 'İptal', 'Annuler', 'Cancel')),
            ),
            ElevatedButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        final raw = await db.rpc(
                          'close_wash_day',
                          params: {
                            'p_wash_id': widget.washId,
                            'p_close_date': _dateKey(dayStart),
                            'p_start': dayStart.toUtc().toIso8601String(),
                            'p_end': dayEnd.toUtc().toIso8601String(),
                          },
                        );
                        final result = Map<String, dynamic>.from(raw as Map);
                        if (!mounted || !dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        final alreadyClosed = result['already_closed'] == true;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              alreadyClosed
                                  ? _txt(
                                      'تم إغلاق هذا اليوم مسبقاً',
                                      'Bugün zaten kapatıldı',
                                      'Cette journée est déjà clôturée',
                                      'This day was already closed',
                                    )
                                  : _txt(
                                      'تم حفظ إغلاق اليوم',
                                      'Gün sonu kaydedildi',
                                      'Clôture enregistrée',
                                      'Daily closing saved',
                                    ),
                            ),
                          ),
                        );
                        if (mounted) _reloadFinance();
                      } catch (error) {
                        if (dialogContext.mounted) {
                          setDialogState(() => saving = false);
                        }
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$error'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
              child: saving
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _txt(
                        'تأكيد الإغلاق',
                        'Günü kapat',
                        'Clôturer',
                        'Close day',
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _shareReport({
    required int count,
    required double gross,
    required double cash,
    required double card,
    required double expenses,
    required double netCash,
  }) async {
    final title = _txt(
      'تقرير WashGo',
      'WashGo Raporu',
      'Rapport WashGo',
      'WashGo Report',
    );
    final message = [
      title,
      '${tr('washed_cnt')}: $count',
      '${_txt('الإيرادات', 'Ciro', 'Recettes', 'Revenue')}: ${gross.toStringAsFixed(2)} TRY',
      '${_txt('كاش', 'Nakit', 'Espèces', 'Cash')}: ${cash.toStringAsFixed(2)} TRY',
      '${_txt('بطاقة', 'Kart', 'Carte', 'Card')}: ${card.toStringAsFixed(2)} TRY',
      '${_txt('مصروف', 'Gider', 'Dépenses', 'Expenses')}: ${expenses.toStringAsFixed(2)} TRY',
      '${_txt('الصافي النقدي', 'Net Nakit', 'Net espèces', 'Net cash')}: ${netCash.toStringAsFixed(2)} TRY',
    ].join('\n');
    await WaHelper.sendRawWhatsApp(text: message, context: context);
  }

  void _addExpenseDialog() {
    final tCtrl = TextEditingController(), aCtrl = TextEditingController();
    var savingExpense = false;
    showDialog(
      context: context,
      builder: (dCtx) => StatefulBuilder(
        builder: (dCtx, setDialogState) => AlertDialog(
          title: Text(
            _txt(
              'إضافة مصروف للمغسلة',
              'Gider Ekle',
              'Ajouter une dépense',
              'Add Shop Expense',
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: tCtrl,
                decoration: InputDecoration(
                  labelText: _txt(
                    'البيان (شامبو، كهرباء...)',
                    'Açıklama (Şampuan, Çay...)',
                    'Description',
                    'Description',
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: aCtrl,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(labelText: tr('price')),
              ),
            ],
          ),
          actions: [
            ElevatedButton(
              onPressed: savingExpense
                  ? null
                  : () async {
                      final amt = double.tryParse(aCtrl.text.trim());
                      if (tCtrl.text.trim().isEmpty ||
                          amt == null ||
                          !amt.isFinite ||
                          amt <= 0) {
                        return;
                      }
                      setDialogState(() => savingExpense = true);
                      try {
                        await db.from('shop_expenses').insert({
                          'car_wash_id': widget.washId,
                          'title': tCtrl.text.trim(),
                          'amount': amt,
                        });
                        if (dCtx.mounted) Navigator.pop(dCtx);
                        if (mounted) _reloadFinance();
                      } catch (error) {
                        if (dCtx.mounted) {
                          setDialogState(() => savingExpense = false);
                        }
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('$error'),
                              backgroundColor: Colors.red,
                            ),
                          );
                        }
                      }
                    },
              child: savingExpense
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('OK'),
            ),
          ],
        ),
      ),
    ).whenComplete(() {
      tCtrl.dispose();
      aCtrl.dispose();
    });
  }

  @override
  Widget build(BuildContext context) {
    final start = _startDate();
    return FutureBuilder<Map<String, dynamic>>(
      future: _financeFuture,
      builder: (c, s) {
        if (s.hasError) {
          return Center(child: Text('Could not load reports: ${s.error}'));
        }
        if (!s.hasData) return const Center(child: CircularProgressIndicator());
        final allOrds = s.data!['orders'] as List<Map<String, dynamic>>;
        final allExps = s.data!['expenses'] as List<Map<String, dynamic>>;
        final closing = s.data!['closing'] as Map<String, dynamic>?;

        final list = allOrds.where((o) {
          if (o['is_paid'] == false) return false;
          final rawDate =
              (o['paid_at'] ?? o['completed_at'] ?? o['created_at'] ?? '')
                  .toString();
          final dt = DateTime.tryParse(rawDate)?.toLocal();
          return dt != null && !dt.isBefore(start);
        }).toList();
        final debts = allOrds
            .where(
              (o) =>
                  o['status'] == 'completed' &&
                  o['payment_method'] == 'credit' &&
                  o['is_paid'] == false,
            )
            .toList();
        final searchQuery = _reportSearchCtrl.text.trim().toLowerCase();
        final searchableOrders = searchQuery.isEmpty
            ? list
            : allOrds.where((order) {
                final vehicle = order['vehicles'] is Map
                    ? order['vehicles'] as Map
                    : const {};
                final customer = order['users'] is Map
                    ? order['users'] as Map
                    : const {};
                return [
                  vehicle['plate_number'],
                  vehicle['car_model'],
                  customer['full_name'],
                  customer['phone'],
                ].any(
                  (value) => (value ?? '').toString().toLowerCase().contains(
                    searchQuery,
                  ),
                );
              }).toList();

        final expList = allExps.where((e) {
          final dt = DateTime.tryParse((e['created_at'] ?? '').toString())
              ?.toLocal();
          return dt != null && !dt.isBefore(start);
        }).toList();

        double cashTotal = 0, cardTotal = 0, expTotal = 0;
        for (final o in list) {
          final p = double.tryParse((o['total_price'] ?? 0).toString()) ?? 0;
          if (o['payment_method'] == 'card') {
            cardTotal += p;
          } else if (o['payment_method'] != 'credit') {
            cashTotal += p;
          }
        }
        for (final e in expList) {
          expTotal += double.tryParse((e['amount'] ?? 0).toString()) ?? 0;
        }
        final gross = cashTotal + cardTotal;
        final netCash = cashTotal - expTotal;

        return ListView(
          padding: const EdgeInsets.all(14),
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IconButton(
                tooltip: _txt('تحديث', 'Yenile', 'Actualiser', 'Refresh'),
                onPressed: _reloadFinance,
                icon: const Icon(Icons.refresh),
              ),
            ),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                  value: 'day',
                  label: Text(tr('f_day'), maxLines: 1, softWrap: false),
                ),
                ButtonSegment(
                  value: 'week',
                  label: Text(tr('f_week'), maxLines: 1, softWrap: false),
                ),
                ButtonSegment(
                  value: 'month',
                  label: Text(tr('f_month'), maxLines: 1, softWrap: false),
                ),
                ButtonSegment(
                  value: 'year',
                  label: Text(tr('f_year'), maxLines: 1, softWrap: false),
                ),
              ],
              selected: {period},
              onSelectionChanged: (v) => setState(() => period = v.first),
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth >= 500
                    ? (constraints.maxWidth - 8) / 2
                    : constraints.maxWidth;
                return Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    SizedBox(
                      width: width,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F2C59),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            Text(
                              '${tr('washed_cnt')}: ${list.length}',
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${gross.toStringAsFixed(2)} TRY',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.green.shade700,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          children: [
                            Text(
                              _txt(
                                'صافي الكاش بالدرج',
                                'Net Kasa (Nakit)',
                                'Net Espèces',
                                'Net Cash',
                              ),
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${netCash.toStringAsFixed(2)} TRY',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Wrap(
                alignment: WrapAlignment.spaceAround,
                runSpacing: 8,
                children: [
                  Text(
                    '💵 ${_txt('كاش', 'Nakit', 'Cash', 'Cash')}: ${cashTotal.toStringAsFixed(2)} TRY',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.green,
                    ),
                  ),
                  Text(
                    '💳 ${_txt('بطاقة', 'Kart', 'Carte', 'Card')}: ${cardTotal.toStringAsFixed(2)} TRY',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F2C59),
                    ),
                  ),
                  Text(
                    '📉 ${_txt('مصروف', 'Gider', 'Dépense', 'Expense')}: ${expTotal.toStringAsFixed(2)} TRY',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      color: Colors.red,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            if (closing != null)
              ListTile(
                dense: true,
                leading: const Icon(Icons.lock_clock, color: Colors.green),
                title: Text(
                  _txt(
                    'تم إغلاق هذا اليوم',
                    'Gün sonu kapatıldı',
                    'Journée clôturée',
                    'Day closed',
                  ),
                ),
                subtitle: Text(
                  '${closing['cars_count']} ${tr('washed_cnt')} · ${closing['total_amount']} TRY',
                ),
              ),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(
                  value: 'washed',
                  label: Text('Yıkanan Araçlar'),
                  icon: Icon(Icons.directions_car),
                ),
                ButtonSegment(
                  value: 'expenses',
                  label: Text('Giderler'),
                  icon: Icon(Icons.receipt_long),
                ),
                ButtonSegment(
                  value: 'debts',
                  label: Text('Veresiye / Borçlar'),
                  icon: Icon(Icons.account_balance_wallet),
                ),
              ],
              selected: {_reportSection},
              onSelectionChanged: (value) =>
                  setState(() => _reportSection = value.first),
            ),
            if (_reportSection == 'washed') ...[
              const SizedBox(height: 10),
              TextField(
                controller: _reportSearchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Plaka, Telefon veya Müşteri Ara...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (_reportSection == 'expenses')
                  OutlinedButton.icon(
                    icon: const Icon(
                      Icons.remove_circle_outline,
                      color: Colors.red,
                    ),
                    onPressed: _addExpenseDialog,
                    label: Text(
                      _txt(
                        'إضافة مصروف',
                        'Gider Ekle',
                        'Ajouter Dépense',
                        'Add Expense',
                      ),
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.share),
                  onPressed: () => _shareReport(
                    count: list.length,
                    gross: gross,
                    cash: cashTotal,
                    card: cardTotal,
                    expenses: expTotal,
                    netCash: netCash,
                  ),
                  label: Text(
                    _txt(
                      'مشاركة التقرير',
                      'Raporu paylaş',
                      'Partager le rapport',
                      'Share report',
                    ),
                  ),
                ),
                if (period == 'day' && closing == null) ...[
                  ElevatedButton.icon(
                    icon: const Icon(Icons.point_of_sale),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green,
                    ),
                    onPressed: () => _closeDayDialog(
                      dayStart: start,
                      count: list.length,
                      cash: cashTotal,
                      card: cardTotal,
                      expenses: expTotal,
                      netCash: netCash,
                    ),
                    label: Text(tr('close_day')),
                  ),
                ],
              ],
            ),
            if (_reportSection == 'expenses' && expList.isNotEmpty) ...[
              const SizedBox(height: 10),
              ...expList.map(
                (e) => Card(
                  color: Colors.red.shade50,
                  margin: const EdgeInsets.only(bottom: 6),
                  child: ListTile(
                    dense: true,
                    leading: const Icon(Icons.receipt_long, color: Colors.red),
                    title: Text(
                      '${e['title']}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    trailing: Text(
                      '-${e['amount']} TRY',
                      style: const TextStyle(
                        color: Colors.red,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              ),
            ],
            if (_reportSection == 'debts' && debts.isNotEmpty) ...[
              const Divider(height: 20),
              const Text(
                'Veresiye / Borçlar',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F2C59),
                ),
              ),
              const SizedBox(height: 8),
              ...debts.map((o) {
                final v = o['vehicles'] ?? {};
                final u = o['users'] ?? {};
                return Card(
                  color: Colors.orange.shade50,
                  margin: const EdgeInsets.only(bottom: 8),
                  child: ListTile(
                    title: Text(
                      '${v['plate_number'] ?? '—'} • ${o['total_price'] ?? 0} TRY',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${u['full_name'] ?? 'Müşteri'} • ${u['phone'] ?? '—'}\n'
                      '${v['car_model'] ?? ''} • ${o['selected_service'] ?? ''}',
                    ),
                    isThreeLine: true,
                    trailing: TextButton(
                      onPressed: () => _collectDebt(o),
                      child: const Text('Tahsil Et'),
                    ),
                  ),
                );
              }),
            ],
            if (_reportSection == 'washed') ...[
              const Divider(height: 20),
              ...searchableOrders.map((o) {
                final v = o['vehicles'] ?? {};
                final u = o['users'] ?? {};
                final isCard = o['payment_method'] == 'card';
                return InkWell(
                  onTap: () => _showOrderProfile(o, allOrds),
                  borderRadius: BorderRadius.circular(12),
                  child: Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Icon(
                                isCard ? Icons.credit_card : Icons.payments,
                                color: isCard
                                    ? const Color(0xFF0F2C59)
                                    : Colors.green,
                                size: 19,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '${v['plate_number'] ?? ''} • ${v['car_model'] ?? ''}',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              Text(
                                '${o['total_price'] ?? 0} TRY',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF0F2C59),
                                ),
                              ),
                            ],
                          ),
                          Text(
                            '${u['full_name'] ?? 'Müşteri'} • ${u['phone'] ?? '—'} • ${o['selected_service'] ?? ''} • ${isCard ? 'Kart' : 'Nakit'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: [
                              Text('Bekliyor ${_time(o['waiting_at'])}'),
                              const Text('  ·  '),
                              Text('Yıkama ${_time(o['started_at'])}'),
                              const Text('  ·  '),
                              Text('Teslim ${_time(o['completed_at'])}'),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ],
          ],
        );
      },
    );
  }
}
